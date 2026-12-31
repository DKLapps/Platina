#if canImport(SwiftData)
import Foundation
import SwiftData
import PSNKit
import PlatinaCore
import PlatinaAssistant

/// The app's SwiftData container and every write into it. Writes happen on the main context
/// (docs/decisions/2026-12-03-sync-main-context.md): a sync writes only the values that changed
/// and saves every few games or friends, small enough for the main thread, and `@Query` sees it.
@MainActor
public final class LibraryStore {
    public static let cacheModels: [any PersistentModel.Type] = [
        GameRecord.self, TrophyRecord.self, TrophyGroupRecord.self, ProfileRecord.self, TitleLinkRecord.self,
        GuideRecord.self, WalkthroughRecord.self, ChapterRecord.self, FriendRecord.self, FriendTitleRecord.self,
        PlatinumEstimateRecord.self, PlatinumRatingRecord.self,
    ]
    public static let userModels: [any PersistentModel.Type] = [
        GamePlanRecord.self, PlaySessionRecord.self, NoteRecord.self, ConversationRecord.self,
        WalkthroughProgressRecord.self, WishlistRecord.self,
    ]

    public let container: ModelContainer
    public var context: ModelContext { container.mainContext }
    /// Bumped on every save of the main context: what a cache over the store's rows checks
    /// (the walkthrough's progress of a game) before it reads them again.
    public private(set) var saves = 0
    private var saveObserver: (any NSObjectProtocol)?

    public init(container: ModelContainer) {
        self.container = container
        saveObserver = NotificationCenter.default.addObserver(
            forName: ModelContext.didSave, object: container.mainContext, queue: nil
        ) { [weak self] _ in
            // Posted by the main context's save, on the main thread, at once (no queue).
            MainActor.assumeIsolated { self?.saves &+= 1 }
        }
    }

    /// The container with its two stores. A cache a new version cannot open is started over:
    /// the next sync fills it again. The person's own store is never deleted.
    public static func makeContainer(inMemory: Bool = false) throws -> ModelContainer {
        let schema = Schema(cacheModels + userModels)
        let cache = ModelConfiguration(
            "cache", schema: Schema(cacheModels), isStoredInMemoryOnly: inMemory, cloudKitDatabase: .none
        )
        // The person's own store syncs through iCloud when the app has the iCloud entitlement
        // (`.automatic` takes its first container); in memory, never.
        let user = ModelConfiguration(
            "user", schema: Schema(userModels), isStoredInMemoryOnly: inMemory,
            cloudKitDatabase: inMemory ? .none : .automatic
        )
        do {
            return try ModelContainer(for: schema, configurations: [cache, user])
        } catch where !inMemory {
            let fileManager = FileManager.default
            for suffix in ["", "-shm", "-wal"] {
                try? fileManager.removeItem(at: URL(fileURLWithPath: cache.url.path + suffix))
            }
            do {
                return try ModelContainer(for: schema, configurations: [cache, user])
            } catch {
                // iCloud refused the store (no container on this account yet): the same store,
                // on the device only, rather than nothing.
                let localUser = ModelConfiguration(
                    "user", schema: Schema(userModels), isStoredInMemoryOnly: false, cloudKitDatabase: .none
                )
                return try ModelContainer(for: schema, configurations: [cache, localUser])
            }
        }
    }

    // MARK: Reading

    public func game(_ id: String) throws -> GameRecord? {
        var descriptor = FetchDescriptor<GameRecord>(predicate: #Predicate { $0.id == id })
        descriptor.fetchLimit = 1
        return try context.fetch(descriptor).first
    }

    public func games() throws -> [GameRecord] {
        try context.fetch(FetchDescriptor<GameRecord>())
    }

    public func profile() throws -> ProfileRecord? {
        try context.fetch(FetchDescriptor<ProfileRecord>()).first
    }

    /// What the store remembers about each game's last trophy fetch.
    public func detailStates() throws -> [String: DetailState] {
        // Which games have groups, in one fetch: asking each game for its groups loaded them
        // game by game at the start of every sync.
        let withGroups = Set(try context.fetch(FetchDescriptor<TrophyGroupRecord>()).map(\.gameId))
        var states: [String: DetailState] = [:]
        for game in try games() where game.detailsLastUpdated != nil {
            states[game.id] = DetailState(
                lastUpdated: game.detailsLastUpdated,
                trophySetVersion: game.detailsVersion,
                hasGroups: withGroups.contains(game.id)
            )
        }
        return states
    }

    public func knownTitleIds() throws -> Set<String> {
        Set(try context.fetch(FetchDescriptor<TitleLinkRecord>()).map(\.titleId))
    }

    public func titleLinks() throws -> [String: [String]] {
        Dictionary(
            try context.fetch(FetchDescriptor<TitleLinkRecord>()).map { ($0.titleId, $0.listIds) },
            uniquingKeysWith: { first, _ in first }
        )
    }

    /// Stratege's estimates by game, misses included.
    public func estimateRecords() throws -> [String: PlatinumEstimateRecord] {
        Dictionary(
            try context.fetch(FetchDescriptor<PlatinumEstimateRecord>()).map { ($0.gameId, $0) },
            uniquingKeysWith: { first, _ in first }
        )
    }

    /// The estimates there are, by game: what the library's order and Plati read.
    public func estimates() throws -> [String: PlatinumEstimate] {
        try estimateRecords().compactMapValues(\.estimate)
    }

    public func saveEstimate(gameId: String, found: Bool, estimate: PlatinumEstimate?, url: String?, at date: Date = .now) throws {
        let id = gameId
        if let existing = try context.fetch(FetchDescriptor<PlatinumEstimateRecord>(predicate: #Predicate { $0.gameId == id })).first {
            context.delete(existing)
        }
        context.insert(PlatinumEstimateRecord(gameId: gameId, found: found, estimate: estimate, urlString: url, checkedAt: date))
        try context.save()
    }

    // MARK: Ratings of platinums

    public func rating(_ gameId: String) throws -> PlatinumRatingRecord? {
        var descriptor = FetchDescriptor<PlatinumRatingRecord>(predicate: #Predicate { $0.gameId == gameId })
        descriptor.fetchLimit = 1
        return try context.fetch(descriptor).first
    }

    public func ratings() throws -> [PlatinumRatingRecord] {
        try context.fetch(FetchDescriptor<PlatinumRatingRecord>())
    }

    private func ratingToWrite(_ gameId: String) throws -> PlatinumRatingRecord {
        if let existing = try rating(gameId) { return existing }
        let record = PlatinumRatingRecord(gameId: gameId)
        context.insert(record)
        return record
    }

    /// The person's vote, or nil to take it back: waits here until the server has it.
    public func setRating(_ difficulty: PlatinumDifficulty?, hours: Double?, for gameId: String, at date: Date = .now) throws {
        let record = try ratingToWrite(gameId)
        guard record.difficulty != difficulty || record.hours != hours else { return }
        record.difficultyRaw = difficulty?.rawValue
        record.hours = difficulty == nil ? nil : hours
        record.changedAt = date
        record.isSent = false
        record.isSkipped = false
        try commit()
    }

    /// "I don't remember".
    public func skipRating(for gameId: String) throws {
        try ratingToWrite(gameId).isSkipped = true
        try commit()
    }

    /// The server took these votes, unless they have changed since.
    func ratingsSent(_ sent: [(gameId: String, changedAt: Date?)]) throws {
        for (gameId, changedAt) in sent {
            guard let record = try rating(gameId), record.changedAt == changedAt else { continue }
            record.isSent = true
        }
        try commit()
    }

    public func saveRatings(_ summaries: [String: PlatinumRatingSummary], at date: Date = .now) throws {
        for (gameId, summary) in summaries { try ratingToWrite(gameId).update(summary, at: date) }
        try commit()
    }

    /// The person's votes from the server, on a new phone: what was changed here stays.
    func restoreRatings(_ votes: [(gameId: String, difficulty: PlatinumDifficulty, hours: Double?)]) throws {
        for vote in votes {
            let record = try ratingToWrite(vote.gameId)
            guard record.changedAt == nil else { continue }
            record.difficultyRaw = vote.difficulty.rawValue
            record.hours = vote.hours
        }
        try commit()
    }

    /// The other list of the same game (PS4 and PS5) shows the vote it shares with this one.
    func mirrorRating(of gameId: String, to twins: [String]) throws {
        guard let source = try rating(gameId) else { return }
        for id in twins {
            guard let twin = try rating(id), twin.difficultyRaw != nil else { continue }
            twin.difficultyRaw = source.difficultyRaw
            twin.hours = source.hours
            twin.isSent = true
        }
        try commit()
    }

    /// Every vote of the person's is gone from the server: from here too.
    func forgetOwnRatings() throws {
        for record in try ratings() {
            record.difficultyRaw = nil
            record.hours = nil
            record.changedAt = nil
            record.isSent = true
            // The numbers counted the vote: asked again.
            record.checkedAt = nil
        }
        try commit()
    }

    public func plans() throws -> [String: GamePlanStatus] {
        Dictionary(
            try context.fetch(FetchDescriptor<GamePlanRecord>()).map { ($0.gameId, $0.status) },
            uniquingKeysWith: { first, _ in first }
        )
    }

    // MARK: Writing what PSN says

    /// Saves what changed, if anything did. A save with nothing in it still makes every `@Query`
    /// on screen read again.
    public func commit() throws {
        if context.hasChanges { try context.save() }
    }

    public func save(summary: TrophySummary, profile: PSNProfile?, syncedAt: Date?) throws {
        let record: ProfileRecord
        if let existing = try self.profile() {
            if existing.accountId != summary.accountId {
                // Another account: nothing of the old one stays.
                try eraseCache()
                record = ProfileRecord(summary: summary)
                context.insert(record)
            } else {
                record = existing
            }
        } else {
            record = ProfileRecord(summary: summary)
            context.insert(record)
        }
        record.update(summary: summary, profile: profile)
        if let syncedAt { record.lastSyncedAt = syncedAt }
        try commit()
    }

    public func markSynced(at date: Date) throws {
        try profile()?.lastSyncedAt = date
        try context.save()
    }

    /// The person's PS5 trophy lists: new ones added, known ones updated, hidden ones removed.
    public func save(titles: [TrophyTitle]) throws {
        let existing = Dictionary(try games().map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let ids = Set(titles.map(\.id))
        for title in titles {
            if let game = existing[title.id] {
                game.update(from: title)
            } else {
                context.insert(GameRecord(title: title))
            }
        }
        for (id, game) in existing where !ids.contains(id) {
            // The cascade rule does it too; done by hand so nothing is left over whatever the
            // SwiftData version.
            for trophy in game.trophies { context.delete(trophy) }
            for group in game.groups { context.delete(group) }
            context.delete(game)
        }
        try commit()
    }

    /// A game's trophies (and its groups, when fetched) as PSN has them now. Returns the trophies
    /// earned since the store last saw them: only trophies it already knew unearned, so a first
    /// fill reports nothing. `saving: false` leaves the save to a later `commit()`: a sync of many
    /// games saves every few of them, as each save makes every screen on the store read again.
    @discardableResult
    public func save(trophies: [Trophy], groups: [TrophyGroup]?, for title: TrophyTitle, saving: Bool = true) throws -> [TrophyRecord] {
        let game: GameRecord
        if let existing = try self.game(title.id) {
            game = existing
        } else {
            game = GameRecord(title: title)
            context.insert(game)
        }
        game.update(from: title)

        let stored = Dictionary(game.trophies.map { ($0.trophyId, $0) }, uniquingKeysWith: { first, _ in first })
        var seen = Set<Int>()
        var newlyEarned: [TrophyRecord] = []
        for trophy in trophies {
            seen.insert(trophy.id)
            if let record = stored[trophy.id] {
                if trophy.isEarned, !record.isEarned {
                    newlyEarned.append(record)
                }
                record.update(from: trophy)
            } else {
                let record = TrophyRecord(gameId: game.id, trophy: trophy)
                context.insert(record)
                record.game = game
            }
        }
        for (id, record) in stored where !seen.contains(id) {
            context.delete(record)
        }
        game.assign(\.baseTrophiesLeft, trophies.count { $0.groupId == "default" && $0.type != .platinum && !$0.isEarned })

        if let groups {
            let storedGroups = Dictionary(game.groups.map { ($0.groupId, $0) }, uniquingKeysWith: { first, _ in first })
            var seenGroups = Set<String>()
            for group in groups {
                seenGroups.insert(group.trophyGroupId)
                if let record = storedGroups[group.trophyGroupId] {
                    record.update(from: group)
                } else {
                    let record = TrophyGroupRecord(gameId: game.id, group: group)
                    context.insert(record)
                    record.game = game
                }
            }
            for (id, record) in storedGroups where !seenGroups.contains(id) {
                context.delete(record)
            }
        }

        game.assign(\.detailsLastUpdated, title.lastUpdatedDateTime)
        game.assign(\.detailsVersion, title.trophySetVersion)
        if saving { try commit() }
        return newlyEarned
    }

    /// Counts the base game's trophies left for the games stored before `baseTrophiesLeft` was: once
    /// a game, by count alone, nothing loaded. Games without DLC and with the platinum need none.
    public func countTrophiesLeft() throws {
        for game in try games() where game.baseTrophiesLeft == nil && game.detailsLastUpdated != nil
            && game.hasTrophyGroups && game.definedPlatinum > 0 && game.earnedPlatinum == 0 {
            let id = game.id
            let unearned = try context.fetchCount(FetchDescriptor<TrophyRecord>(
                predicate: #Predicate { $0.gameId == id && $0.groupId == "default" && $0.isEarned == false }
            ))
            // The platinum is the base game's own and one of the unearned.
            game.baseTrophiesLeft = max(0, unearned - game.definedPlatinum)
        }
        try commit()
    }

    /// The trophy lists of the titles just asked about; a title with none is remembered too, so
    /// it is not asked again.
    public func save(links: [TitleTrophyLink], asked: [String], at date: Date) throws {
        let known = try knownTitleIds()
        let answered = Dictionary(links.map { ($0.npTitleId, $0.trophyTitles.map(\.npCommunicationId)) }, uniquingKeysWith: { first, _ in first })
        for titleId in asked where !known.contains(titleId) {
            context.insert(TitleLinkRecord(titleId: titleId, listIds: answered[titleId] ?? [], checkedAt: date))
        }
        try commit()
    }

    /// The time played, as PSN has it now. Returns the games whose time grew since the store last saw
    /// it: what the journal is written from.
    @discardableResult
    public func save(playTime: [String: PlayTime]) throws -> [PlayGrowth] {
        var grown: [PlayGrowth] = []
        for game in try games() {
            guard let time = playTime[game.id] else { continue }
            if let growth = PlayJournal.growth(
                gameId: game.id, from: game.playSeconds, since: game.lastPlayed, to: time.seconds, until: time.lastPlayed
            ) {
                grown.append(growth)
            }
            game.assign(\.playSeconds, time.seconds)
            game.assign(\.firstPlayed, time.firstPlayed)
            game.assign(\.lastPlayed, time.lastPlayed)
            game.assign(\.playCount, time.playCount)
            game.assign(\.coverURLString, time.imageURL?.absoluteString)
            game.assign(\.artURLString, time.artURL?.absoluteString)
            game.assign(\.logoURLString, time.logoURL?.absoluteString)
            game.assign(\.backdropURLString, time.heroLayers?.backdrop.absoluteString)
            game.assign(\.characterURLString, time.heroLayers?.character.absoluteString)
        }
        try commit()
        return grown
    }

    /// Everything PSN gave: on sign-out, or when another account signs in. The person's own data
    /// stays.
    public func eraseCache() throws {
        // Object by object, not `delete(model:)`: a batch delete goes straight to the store, and
        // the main context kept handing out the objects it already had.
        for trophy in try context.fetch(FetchDescriptor<TrophyRecord>()) { context.delete(trophy) }
        for group in try context.fetch(FetchDescriptor<TrophyGroupRecord>()) { context.delete(group) }
        for game in try games() { context.delete(game) }
        for profile in try context.fetch(FetchDescriptor<ProfileRecord>()) { context.delete(profile) }
        for link in try context.fetch(FetchDescriptor<TitleLinkRecord>()) { context.delete(link) }
        for guide in try context.fetch(FetchDescriptor<GuideRecord>()) { context.delete(guide) }
        for plan in try context.fetch(FetchDescriptor<WalkthroughRecord>()) { context.delete(plan) }
        for chapter in try context.fetch(FetchDescriptor<ChapterRecord>()) { context.delete(chapter) }
        for friend in try context.fetch(FetchDescriptor<FriendRecord>()) { context.delete(friend) }
        for title in try context.fetch(FetchDescriptor<FriendTitleRecord>()) { context.delete(title) }
        for estimate in try context.fetch(FetchDescriptor<PlatinumEstimateRecord>()) { context.delete(estimate) }
        for rating in try context.fetch(FetchDescriptor<PlatinumRatingRecord>()) { context.delete(rating) }
        try context.save()
    }

    // MARK: Friends

    public func friends() throws -> [FriendRecord] {
        try context.fetch(FetchDescriptor<FriendRecord>(sortBy: [SortDescriptor(\.onlineId)]))
    }

    public func friend(_ accountId: String) throws -> FriendRecord? {
        var descriptor = FetchDescriptor<FriendRecord>(predicate: #Predicate { $0.accountId == accountId })
        descriptor.fetchLimit = 1
        return try context.fetch(descriptor).first
    }

    /// The friends list as PSN has it now: new friends added, former ones forgotten with their lists.
    public func keepFriends(_ accountIds: [String]) throws {
        let wanted = Set(accountIds)
        let stored = try friends()
        for friend in stored where !wanted.contains(friend.accountId) {
            context.delete(friend)
        }
        for title in try context.fetch(FetchDescriptor<FriendTitleRecord>()) where !wanted.contains(title.friendId) {
            context.delete(title)
        }
        let known = Set(stored.map(\.accountId))
        for id in accountIds where !known.contains(id) {
            context.insert(FriendRecord(accountId: id))
        }
        try commit()
    }

    /// `saving: false` leaves the save to a later `commit()`, as a refresh of many friends does.
    public func saveFriendProfile(_ profile: PSNProfile, accountId: String, at date: Date, saving: Bool = true) throws {
        guard let friend = try friend(accountId) else { return }
        friend.assign(\.onlineId, profile.onlineId)
        friend.assign(\.avatarURLString, profile.avatarURL?.absoluteString)
        friend.profileUpdatedAt = date
        if saving { try commit() }
    }

    /// A friend's trophy lists as PSN has them now; nil: the friend hides them. Kept rows are
    /// updated in place, not deleted and inserted again: a refresh of a friend with hundreds of
    /// lists rewrote them all while the friends screen was reading them.
    public func saveFriendTitles(_ titles: [TrophyTitle]?, accountId: String, at date: Date, saving: Bool = true) throws {
        guard let friend = try friend(accountId) else { return }
        let descriptor = FetchDescriptor<FriendTitleRecord>(predicate: #Predicate { $0.friendId == accountId })
        let stored = Dictionary(try context.fetch(descriptor).map { ($0.gameId, $0) }, uniquingKeysWith: { first, _ in first })
        var seen = Set<String>()
        for title in titles ?? [] where title.isSupported {
            guard seen.insert(title.npCommunicationId).inserted else { continue }
            if let record = stored[title.npCommunicationId] {
                record.update(from: title)
            } else {
                context.insert(FriendTitleRecord(friendId: accountId, title: title))
            }
        }
        for (gameId, record) in stored where !seen.contains(gameId) {
            context.delete(record)
        }
        friend.assign(\.isHidden, titles == nil)
        friend.titlesUpdatedAt = date
        if saving { try commit() }
    }

    /// A friend's progress by game (trophy list id → percent).
    public func friendProgress(_ accountId: String) throws -> [String: Int] {
        let descriptor = FetchDescriptor<FriendTitleRecord>(predicate: #Predicate { $0.friendId == accountId })
        return Dictionary(try context.fetch(descriptor).map { ($0.gameId, $0.progress) }, uniquingKeysWith: { first, _ in first })
    }

    /// The person's own progress by game (trophy list id → percent).
    public func myProgress() throws -> [String: Int] {
        Dictionary(try games().map { ($0.id, $0.progress) }, uniquingKeysWith: { first, _ in first })
    }

    // MARK: The person's own data

    public func setPlan(_ status: GamePlanStatus, for gameId: String, at date: Date = Date()) throws {
        let descriptor = FetchDescriptor<GamePlanRecord>(predicate: #Predicate { $0.gameId == gameId })
        let existing = try context.fetch(descriptor)
        if let plan = existing.first {
            plan.statusRaw = status.rawValue
            plan.updatedAt = date
            for duplicate in existing.dropFirst() {
                context.delete(duplicate)
            }
        } else {
            context.insert(GamePlanRecord(gameId: gameId, status: status, updatedAt: date))
        }
        try context.save()
    }

    /// A game's progress and the person's side of its trophies, fetched without the trophies'
    /// names: what a session's check brings. Returns the trophies earned since the last look.
    @discardableResult
    public func save(progress: TitleProgress, earnings: [TrophyEarning], for gameId: String) throws -> [TrophyRecord] {
        guard let game = try game(gameId) else { return [] }
        let byId = Dictionary(game.trophies.map { ($0.trophyId, $0) }, uniquingKeysWith: { first, _ in first })
        var newlyEarned: [TrophyRecord] = []
        for earning in earnings {
            guard let record = byId[earning.trophyId] else { continue }
            if earning.earned, !record.isEarned {
                newlyEarned.append(record)
            }
            record.isEarned = earning.earned
            record.earnedAt = earning.earnedDateTime
            record.earnedRate = earning.earnedRate ?? record.earnedRate
            record.rarityRaw = earning.trophyRare?.rawValue ?? record.rarityRaw
            if record.progressTarget != nil {
                record.progressCurrent = earning.progressCurrent ?? record.progressCurrent
                record.progressUpdatedAt = earning.progressedDateTime ?? record.progressUpdatedAt
            }
        }
        game.progress = progress.progress
        game.earnedBronze = progress.earnedTrophies.bronze
        game.earnedSilver = progress.earnedTrophies.silver
        game.earnedGold = progress.earnedTrophies.gold
        game.earnedPlatinum = progress.earnedTrophies.platinum
        game.lastUpdated = progress.lastUpdatedDateTime
        game.assign(\.baseTrophiesLeft, byId.values.count(where: \.isLeftToPlatinum))
        // The trophies match PSN again: the next sync has nothing to fetch for this game.
        game.detailsLastUpdated = progress.lastUpdatedDateTime
        try context.save()
        return newlyEarned.sorted { ($0.earnedAt ?? .distantPast) < ($1.earnedAt ?? .distantPast) }
    }

    // MARK: Sessions

    public func runningSession() throws -> PlaySessionRecord? {
        var descriptor = FetchDescriptor<PlaySessionRecord>(
            predicate: #Predicate { $0.endedAt == nil },
            sortBy: [SortDescriptor(\.startedAt, order: .reverse)]
        )
        descriptor.fetchLimit = 1
        return try context.fetch(descriptor).first
    }

    public func session(_ sessionId: String) throws -> PlaySessionRecord? {
        var descriptor = FetchDescriptor<PlaySessionRecord>(predicate: #Predicate { $0.sessionId == sessionId })
        descriptor.fetchLimit = 1
        return try context.fetch(descriptor).first
    }

    /// The finished sessions of a game (of every game for nil), the latest first.
    public func sessions(gameId: String? = nil, limit: Int? = nil) throws -> [PlaySessionRecord] {
        var descriptor: FetchDescriptor<PlaySessionRecord>
        if let gameId {
            descriptor = FetchDescriptor(
                predicate: #Predicate { $0.gameId == gameId && $0.endedAt != nil },
                sortBy: [SortDescriptor(\.startedAt, order: .reverse)]
            )
        } else {
            descriptor = FetchDescriptor(
                predicate: #Predicate { $0.endedAt != nil },
                sortBy: [SortDescriptor(\.startedAt, order: .reverse)]
            )
        }
        if let limit { descriptor.fetchLimit = limit }
        return try context.fetch(descriptor)
    }

    /// Starts a session in a game; a session still running in another game ends first.
    /// - Parameter startPlaySeconds: PSN's count at the start, where the game was on before the app
    ///   looked; else the count it has now.
    public func startSession(gameId: String, at date: Date, startPlaySeconds: Double? = nil) throws -> PlaySessionRecord {
        if let running = try runningSession() {
            finish(running, at: date)
        }
        let game = try game(gameId)
        let session = PlaySessionRecord(
            sessionId: UUID().uuidString,
            gameId: gameId,
            gameName: game?.name ?? "",
            startedAt: date,
            startProgress: game?.progress ?? 0,
            startPlaySeconds: startPlaySeconds ?? game?.playSeconds
        )
        // The goals the last session of this game did not reach carry over.
        if let previous = try sessions(gameId: gameId, limit: 1).first {
            session.goalTrophyIds = previous.goalTrophyIds.filter { id in
                !(game?.trophies.first { $0.trophyId == id }?.isEarned ?? true) && !previous.isGoalDone(id)
            }
        }
        context.insert(session)
        try context.save()
        return session
    }

    public func endSession(_ session: PlaySessionRecord, at date: Date) throws {
        finish(session, at: date)
        try context.save()
    }

    private func finish(_ session: PlaySessionRecord, at date: Date) {
        if let pausedAt = session.pausedAt {
            session.pausedSeconds += max(0, date.timeIntervalSince(pausedAt))
            session.pausedAt = nil
        }
        session.endedAt = date
        let game = try? self.game(session.gameId)
        session.endProgress = game?.progress
        session.endPlaySeconds = game?.playSeconds
    }

    public func deleteSession(_ session: PlaySessionRecord) throws {
        context.delete(session)
        try context.save()
    }

    // MARK: The journal of what was played with the app closed

    /// Writes the time that grew into the journal: into the session it goes on from, or as a finished
    /// session of its own; what a session already has is left alone (`PlayJournal`). Returns the
    /// sessions written or made longer.
    @discardableResult
    public func journal(_ growths: [PlayGrowth]) throws -> [PlaySessionRecord] {
        var written: [PlaySessionRecord] = []
        for growth in growths {
            guard let game = try game(growth.gameId) else { continue }
            let finished = try sessions(gameId: growth.gameId, limit: 60)
            let running = try runningSession().flatMap { $0.gameId == growth.gameId ? $0 : nil }
            if running == nil,
               let last = finished.max(by: { ($0.endedAt ?? .distantPast) < ($1.endedAt ?? .distantPast) }),
               let endedAt = last.endedAt, let endPlaySeconds = last.endPlaySeconds,
               PlayJournal.continues(endedAt: endedAt, endPlaySeconds: endPlaySeconds, growth: growth) {
                last.endPlaySeconds = growth.to
                last.endedAt = max(endedAt, growth.until)
                last.endProgress = game.progress
                attachEarned(to: last, from: last.startedAt)
                written.append(last)
                continue
            }
            let spans = finished.compactMap(\.playSpan) + (running.map { [($0.startPlaySeconds ?? 0)...Double.infinity] } ?? [])
            guard let span = PlayJournal.uncovered(growth, by: spans) else { continue }
            let entry = PlayJournal.entry(for: growth, span)
            // Already here from another device.
            guard try session(entry.sessionId) == nil else { continue }
            let session = PlaySessionRecord(
                sessionId: entry.sessionId,
                gameId: game.id,
                gameName: game.name,
                // Under a second of chance: two devices that journal one evening keep the same one
                // of the two (`PlayJournal.redundant`).
                startedAt: entry.startedAt.addingTimeInterval(-Double.random(in: 0..<1)),
                startProgress: game.progress,
                startPlaySeconds: span.lowerBound
            )
            session.endedAt = entry.endedAt
            session.endPlaySeconds = span.upperBound
            session.endProgress = game.progress
            context.insert(session)
            attachEarned(to: session, from: growth.since)
            session.startProgress = max(0, game.progress - progressShare(of: session.earnedTrophyIds, in: game))
            written.append(session)
        }
        if !written.isEmpty { try context.save() }
        return written
    }

    /// Removes the journal's entries that the game's other sessions already tell: another device's
    /// arrive with iCloud.
    public func tidyJournal() throws {
        let finished = try context.fetch(FetchDescriptor<PlaySessionRecord>(predicate: #Predicate { $0.endedAt != nil }))
        var isChanged = false
        for (_, sessions) in Dictionary(grouping: finished, by: \.gameId) where sessions.contains(where: { PlayJournal.isJournaled($0.sessionId) }) {
            let known = sessions.filter { $0.playSpan != nil }
            let kept = known.map { session in
                PlayJournal.Kept(
                    sessionId: session.sessionId, startedAt: session.startedAt, span: session.playSpan ?? 0...0,
                    hasWords: !session.note.isEmpty || session.summary != nil
                )
            }
            for index in PlayJournal.redundant(kept) {
                context.delete(known[index])
                isChanged = true
            }
        }
        if isChanged { try context.save() }
    }

    /// The trophies earned while the session ran join it: the sync may have seen them first.
    public func attachEarned(to session: PlaySessionRecord) throws {
        attachEarned(to: session, from: session.startedAt.addingTimeInterval(-60))
        if context.hasChanges { try context.save() }
    }

    private func attachEarned(to session: PlaySessionRecord, from start: Date) {
        guard let endedAt = session.endedAt, let game = try? game(session.gameId) else { return }
        // PSN dates a trophy and the last play apart by a little.
        let window = start...max(start, endedAt.addingTimeInterval(5 * 60))
        let earned = game.trophies
            .filter { trophy in trophy.isEarned && (trophy.earnedAt.map(window.contains) ?? false) }
            .sorted { ($0.earnedAt ?? .distantPast) < ($1.earnedAt ?? .distantPast) }
            .map(\.trophyId)
        let missing = earned.filter { !session.earnedTrophyIds.contains($0) }
        if !missing.isEmpty { session.earnedTrophyIds += missing }
    }

    /// What share of the game's progress the trophies are, in percent, by PSN's points.
    private func progressShare(of trophyIds: [Int], in game: GameRecord) -> Int {
        func points(_ trophies: [TrophyRecord]) -> Double {
            trophies.reduce(0) { total, trophy in
                switch trophy.type {
                case .bronze: total + 15
                case .silver: total + 30
                case .gold: total + 90
                case .platinum: total
                }
            }
        }
        let all = points(game.trophies)
        guard all > 0 else { return 0 }
        let ids = Set(trophyIds)
        return Int((points(game.trophies.filter { ids.contains($0.trophyId) }) / all * 100).rounded())
    }

    public func pause(_ session: PlaySessionRecord, at date: Date) throws {
        guard session.pausedAt == nil, session.isRunning else { return }
        session.pausedAt = date
        try context.save()
    }

    public func resume(_ session: PlaySessionRecord, at date: Date) throws {
        guard let pausedAt = session.pausedAt else { return }
        session.pausedSeconds += max(0, date.timeIntervalSince(pausedAt))
        session.pausedAt = nil
        try context.save()
    }

    public func setGoals(_ trophyIds: [Int], for session: PlaySessionRecord) throws {
        var seen = Set<Int>()
        session.goalTrophyIds = trophyIds.filter { seen.insert($0).inserted }
        session.checkedGoalTrophyIds.removeAll { !session.goalTrophyIds.contains($0) }
        try context.save()
    }

    public func toggleGoal(_ trophyId: Int, in session: PlaySessionRecord) throws {
        if let index = session.checkedGoalTrophyIds.firstIndex(of: trophyId) {
            session.checkedGoalTrophyIds.remove(at: index)
        } else {
            session.checkedGoalTrophyIds.append(trophyId)
        }
        try context.save()
    }

    public func recordEarned(_ trophyIds: [Int], in session: PlaySessionRecord) throws {
        for id in trophyIds where !session.earnedTrophyIds.contains(id) {
            session.earnedTrophyIds.append(id)
        }
        try context.save()
    }

    public func setNote(_ text: String, for session: PlaySessionRecord) throws {
        session.note = text
        try context.save()
    }

    public func setSummary(_ summary: String, nextSteps: String?, for session: PlaySessionRecord) throws {
        session.summary = summary
        session.nextSteps = nextSteps
        try context.save()
    }

    // MARK: Walkthrough progress

    /// What the person marked in a game's walkthrough. iCloud may bring two records of one game
    /// (two devices before they met): their marks are taken together.
    public func walkthroughMarks(gameId: String) throws -> WalkthroughMarks {
        let records = try context.fetch(FetchDescriptor<WalkthroughProgressRecord>(predicate: #Predicate { $0.gameId == gameId }))
        var marks = WalkthroughMarks()
        for record in records.sorted(by: { $0.updatedAt < $1.updatedAt }) {
            marks.checkedSteps.formUnion(record.checkedSteps)
            marks.doneChapters.formUnion(record.doneChapters)
            if !record.currentChapter.isEmpty { marks.currentChapter = record.currentChapter }
        }
        return marks
    }

    /// Changes a game's walkthrough marks; duplicates from iCloud become one record.
    public func updateWalkthroughMarks(gameId: String, at date: Date = Date(), _ change: (inout WalkthroughMarks) -> Void) throws {
        var marks = try walkthroughMarks(gameId: gameId)
        change(&marks)
        let records = try context.fetch(FetchDescriptor<WalkthroughProgressRecord>(predicate: #Predicate { $0.gameId == gameId }))
        let record: WalkthroughProgressRecord
        if let first = records.first {
            record = first
            for duplicate in records.dropFirst() { context.delete(duplicate) }
        } else {
            record = WalkthroughProgressRecord(gameId: gameId, updatedAt: date)
            context.insert(record)
        }
        record.checkedSteps = marks.checkedSteps.sorted()
        record.doneChapters = marks.doneChapters.sorted()
        record.currentChapter = marks.currentChapter ?? ""
        record.updatedAt = date
        try context.save()
    }

    /// The ids of a game's earned trophies.
    public func earnedTrophyIds(gameId: String) throws -> Set<Int> {
        let descriptor = FetchDescriptor<TrophyRecord>(predicate: #Predicate { $0.gameId == gameId && $0.isEarned == true })
        return Set(try context.fetch(descriptor).map(\.trophyId))
    }

    /// A game's unearned trophies that count towards a target ("31 of 40").
    public func trophyCounters(gameId: String) throws -> [TrophyCounter] {
        let descriptor = FetchDescriptor<TrophyRecord>(
            predicate: #Predicate { $0.gameId == gameId && $0.isEarned == false && $0.progressTarget != nil }
        )
        return try context.fetch(descriptor).compactMap { trophy in
            trophy.progress.map {
                TrophyCounter(trophyId: trophy.trophyId, text: "\(trophy.name) \(trophy.detail)", current: $0.current, target: $0.target)
            }
        }
    }

    // MARK: Notes

    public func note(gameId: String, trophyId: Int?) throws -> NoteRecord? {
        let trophy = trophyId ?? -1
        var descriptor = FetchDescriptor<NoteRecord>(predicate: #Predicate { $0.gameId == gameId && $0.trophyId == trophy })
        descriptor.fetchLimit = 1
        return try context.fetch(descriptor).first
    }

    /// Writes a note; an empty text removes it.
    public func setNote(_ text: String, gameId: String, trophyId: Int?, at date: Date = Date()) throws {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if let existing = try note(gameId: gameId, trophyId: trophyId) {
            if trimmed.isEmpty {
                context.delete(existing)
            } else {
                existing.text = trimmed
                existing.updatedAt = date
            }
        } else if !trimmed.isEmpty {
            context.insert(NoteRecord(gameId: gameId, trophyId: trophyId, text: trimmed, updatedAt: date))
        }
        try context.save()
    }

    // MARK: Want the platinum

    public func wish(_ conceptId: String) throws -> WishlistRecord? {
        var descriptor = FetchDescriptor<WishlistRecord>(predicate: #Predicate { $0.conceptId == conceptId })
        descriptor.fetchLimit = 1
        return try context.fetch(descriptor).first
    }

    /// Puts a store game on the list, with the platinum's numbers when they are known already.
    public func addWish(_ game: CatalogGame, lookup: CatalogLookup?, at date: Date = Date()) throws {
        if let existing = try wish(game.id) {
            if let lookup { apply(lookup, to: existing, at: date) }
            try context.save()
            return
        }
        let record = WishlistRecord(conceptId: game.id, name: game.name, gameData: (try? JSONEncoder().encode(game)) ?? Data(), addedAt: date)
        if let lookup { apply(lookup, to: record, at: date) }
        context.insert(record)
        try context.save()
    }

    /// The platinum's numbers of a game on the list, as its card read them again.
    public func updateWish(_ conceptId: String, lookup: CatalogLookup, at date: Date = Date()) throws {
        guard let record = try wish(conceptId) else { return }
        let estimate = PlatinumEstimate(
            difficulty: lookup.summary?.difficulty, hoursMin: lookup.summary?.hoursMin,
            hoursMax: lookup.summary?.hoursMax, averageHours: lookup.averagePlatinumHours
        )
        // Nothing new: no write, no iCloud upload.
        guard record.npCommunicationId != lookup.npCommunicationId || record.estimate != estimate
            || record.platinumPercent != lookup.platinumPercent else { return }
        apply(lookup, to: record, at: date)
        try context.save()
    }

    /// Takes games off the list (every copy of each, should iCloud have brought two).
    public func removeWishes(_ conceptIds: Set<String>) throws {
        guard !conceptIds.isEmpty else { return }
        for record in try context.fetch(FetchDescriptor<WishlistRecord>()) where conceptIds.contains(record.conceptId) {
            context.delete(record)
        }
        try context.save()
    }

    private func apply(_ lookup: CatalogLookup, to record: WishlistRecord, at date: Date) {
        record.npCommunicationId = lookup.npCommunicationId
        record.difficulty = lookup.summary?.difficulty
        record.hoursMin = lookup.summary?.hoursMin
        record.hoursMax = lookup.summary?.hoursMax
        record.averageHours = lookup.averagePlatinumHours
        record.platinumPercent = lookup.platinumPercent
        record.updatedAt = date
    }

    // MARK: Statistics

    /// The trophy earned last, read alone: the widgets show only that one.
    public func latestEarnedTrophy() throws -> TrophyRecord? {
        var descriptor = FetchDescriptor<TrophyRecord>(
            predicate: #Predicate { $0.isEarned == true },
            sortBy: [SortDescriptor(\.earnedAt, order: .reverse)]
        )
        descriptor.fetchLimit = 1
        return try context.fetch(descriptor).first
    }

    /// Whether the person has a trophy PSN calls ultra rare.
    public func hasUltraRareTrophy() throws -> Bool {
        let ultraRare = TrophyRarity.ultraRare.rawValue
        var descriptor = FetchDescriptor<TrophyRecord>(predicate: #Predicate { $0.isEarned == true && $0.rarityRaw == ultraRare })
        descriptor.fetchLimit = 1
        return try !context.fetch(descriptor).isEmpty
    }

    /// The journal's days, the latest first: every game's, or one's. Sessions that only flashed by
    /// (`isWorthShowing`) are left out.
    /// - Parameter earned: the earned trophies, where the caller has them already.
    public func journal(gameId: String? = nil, earned: [EarnedTrophy]? = nil) throws -> [JournalDay] {
        let trophies = try earned ?? earnedTrophies(gameId: gameId)
        return JournalDays.make(
            sessions: try sessions(gameId: gameId).filter(\.isWorthShowing).map(\.journalSession),
            trophies: trophies
        )
    }

    /// Every earned trophy of the stored games, or of one.
    public func earnedTrophies(gameId: String? = nil) throws -> [EarnedTrophy] {
        let descriptor: FetchDescriptor<TrophyRecord>
        if let gameId {
            descriptor = FetchDescriptor(predicate: #Predicate { $0.isEarned == true && $0.gameId == gameId })
        } else {
            descriptor = FetchDescriptor(predicate: #Predicate { $0.isEarned == true })
        }
        let names = Dictionary(try games().map { ($0.id, $0.name) }, uniquingKeysWith: { first, _ in first })
        return try context.fetch(descriptor).compactMap { $0.earnedTrophy(gameName: names[$0.gameId] ?? "") }
    }
}
#endif
