#if canImport(SwiftData)
import Foundation
import SwiftData
import PSNKit
import PlatinaCore

// Two stores (docs/architecture.md):
// - the cache: what PSN says (games, trophies, the profile). A sync can rebuild it, so a version
//   that cannot open it simply starts it over;
// - the person's own data (plans for games, later notes and sessions). Built for iCloud: every
//   attribute has a default, nothing is unique, no relationships into the cache (games are
//   referred to by id).

// MARK: - Cache

/// Writes a property only when the value differs. A SwiftData model's setter notes a change on
/// every assignment, equal or not: each screen that read the property draws again and the next
/// save writes the record, so a sync that found nothing new redrew the whole library.
protocol AssignsChanges: AnyObject {}

extension AssignsChanges {
    func assign<Value: Equatable>(_ keyPath: ReferenceWritableKeyPath<Self, Value>, _ value: Value) {
        if self[keyPath: keyPath] != value { self[keyPath: keyPath] = value }
    }
}

extension GameRecord: AssignsChanges {}
extension FriendRecord: AssignsChanges {}
extension FriendTitleRecord: AssignsChanges {}
extension TrophyRecord: AssignsChanges {}
extension PlatinumRatingRecord: AssignsChanges {}
extension TrophyGroupRecord: AssignsChanges {}
extension ProfileRecord: AssignsChanges {}

/// A PS5 trophy list: a game.
@Model
public final class GameRecord {
    /// `NPWR28536_00`.
    @Attribute(.unique) public var id: String
    public var name: String
    public var iconURLString: String?
    /// The cover from the game list, when the game has time played.
    public var coverURLString: String?
    /// The store's key art (the PS5 game hub's cover, a background, the poster) and title logo,
    /// from the game list: the top of the game's screen.
    public var artURLString: String?
    public var logoURLString: String?
    /// The game hub's cover in two layers, when the store has both: its backdrop and the hero
    /// character in front of it (a transparent square). The top of the game's screen stands the
    /// character whole under the bars; without them, the key art.
    public var backdropURLString: String?
    public var characterURLString: String?
    public var platform: String
    public var serviceName: String
    public var trophySetVersion: String
    public var hasTrophyGroups: Bool
    public var progress: Int
    /// When PSN last saw a trophy change in it.
    public var lastUpdated: Date

    public var definedBronze: Int
    public var definedSilver: Int
    public var definedGold: Int
    public var definedPlatinum: Int
    public var earnedBronze: Int
    public var earnedSilver: Int
    public var earnedGold: Int
    public var earnedPlatinum: Int

    /// `lastUpdated` and `trophySetVersion` when the trophies were last fetched (nil: never).
    public var detailsLastUpdated: Date?
    public var detailsVersion: String?
    /// The base game's trophies still to earn, the platinum aside, counted when its trophies are
    /// saved (nil: not counted yet): the library's rows say it without reading every trophy.
    public var baseTrophiesLeft: Int?

    public var playSeconds: Double?
    public var firstPlayed: Date?
    public var lastPlayed: Date?
    public var playCount: Int?

    @Relationship(deleteRule: .cascade, inverse: \TrophyRecord.game)
    public var trophies: [TrophyRecord] = []
    @Relationship(deleteRule: .cascade, inverse: \TrophyGroupRecord.game)
    public var groups: [TrophyGroupRecord] = []

    public init(title: TrophyTitle) {
        id = title.npCommunicationId
        name = title.trophyTitleName
        platform = title.trophyTitlePlatform
        serviceName = title.npServiceName
        trophySetVersion = title.trophySetVersion
        hasTrophyGroups = title.hasTrophyGroups
        progress = title.progress
        lastUpdated = title.lastUpdatedDateTime
        definedBronze = 0
        definedSilver = 0
        definedGold = 0
        definedPlatinum = 0
        earnedBronze = 0
        earnedSilver = 0
        earnedGold = 0
        earnedPlatinum = 0
        update(from: title)
    }

    func update(from title: TrophyTitle) {
        assign(\.name, title.trophyTitleName)
        assign(\.iconURLString, title.trophyTitleIconUrl)
        assign(\.platform, title.trophyTitlePlatform)
        assign(\.serviceName, title.npServiceName)
        assign(\.trophySetVersion, title.trophySetVersion)
        assign(\.hasTrophyGroups, title.hasTrophyGroups)
        assign(\.progress, title.progress)
        assign(\.lastUpdated, title.lastUpdatedDateTime)
        assign(\.definedBronze, title.definedTrophies.bronze)
        assign(\.definedSilver, title.definedTrophies.silver)
        assign(\.definedGold, title.definedTrophies.gold)
        assign(\.definedPlatinum, title.definedTrophies.platinum)
        assign(\.earnedBronze, title.earnedTrophies.bronze)
        assign(\.earnedSilver, title.earnedTrophies.silver)
        assign(\.earnedGold, title.earnedTrophies.gold)
        assign(\.earnedPlatinum, title.earnedTrophies.platinum)
    }

    public var defined: TrophyCounts {
        TrophyCounts(bronze: definedBronze, silver: definedSilver, gold: definedGold, platinum: definedPlatinum)
    }

    public var earned: TrophyCounts {
        TrophyCounts(bronze: earnedBronze, silver: earnedSilver, gold: earnedGold, platinum: earnedPlatinum)
    }

    /// The trophies between the person and the platinum: the base game's, without the platinum
    /// itself and the DLC (the platinum asks for neither). Nil when there is nothing to count to:
    /// no platinum, it is earned, or a game with DLC whose trophies are not here yet. Cheap enough
    /// for every row of the library: the counts of the game itself where it has no DLC, else the
    /// number stored with its trophies (`LibraryStore.countTrophiesLeft` fills it for a store
    /// older than the field; until then the trophies are read here).
    public var trophiesToPlatinum: Int? {
        guard definedPlatinum > 0, earnedPlatinum == 0 else { return nil }
        let left: Int
        if !hasTrophyGroups {
            left = defined.total - earned.total - definedPlatinum
        } else if detailsLastUpdated == nil {
            return nil
        } else {
            left = baseTrophiesLeft ?? trophies.count(where: \.isLeftToPlatinum)
        }
        return left > 0 ? left : nil
    }

    public var iconURL: URL? { PSNImageURL.from(iconURLString) }
    public var coverURL: URL? { PSNImageURL.from(coverURLString) }
    public var artURL: URL? { PSNImageURL.from(artURLString) }
    public var logoURL: URL? { PSNImageURL.from(logoURLString) }
    public var backdropURL: URL? { PSNImageURL.from(backdropURLString) }
    public var characterURL: URL? { PSNImageURL.from(characterURLString) }
    public var isPlatinumEarned: Bool { definedPlatinum > 0 && earnedPlatinum > 0 }
    public var isCompleted: Bool { defined.total > 0 && earned.total >= defined.total }
    /// A PS4 game (one with PS5 and PS4 versions is a PS5 game): no Game Help, "PS4" in its rows.
    public var isPS4: Bool {
        let platforms = platform.uppercased().split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }
        return platforms.contains("PS4") && !platforms.contains("PS5")
    }

    /// The trophies are stored and match what PSN says about the game.
    public var hasCurrentDetails: Bool {
        detailsLastUpdated == lastUpdated && detailsVersion == trophySetVersion
    }

    /// The game as a trophy list again, to ask PSN for its trophies.
    public var title: TrophyTitle {
        TrophyTitle(
            npCommunicationId: id, npServiceName: serviceName, trophySetVersion: trophySetVersion,
            trophyTitleName: name, trophyTitleIconUrl: iconURLString, trophyTitlePlatform: platform,
            hasTrophyGroups: hasTrophyGroups, definedTrophies: defined, earnedTrophies: earned,
            progress: progress, lastUpdatedDateTime: lastUpdated
        )
    }

    public func summary(status: GamePlanStatus, estimate: PlatinumEstimate? = nil) -> GameSummary {
        GameSummary(
            id: id, name: name, progress: progress, defined: defined, earned: earned,
            lastUpdated: lastUpdated, playTime: playSeconds, status: status, estimate: estimate
        )
    }
}

/// A trophy of a game, with the person's progress on it.
@Model
public final class TrophyRecord {
    // A game's trophies, the earned ones and the latest earned are what the screens and the
    // walkthrough ask for: without an index each of those reads the whole table.
    #Index<TrophyRecord>([\.gameId], [\.isEarned, \.earnedAt])

    /// `NPWR28536_00#12`.
    @Attribute(.unique) public var key: String
    public var gameId: String
    public var trophyId: Int
    public var groupId: String
    public var typeRaw: String
    public var name: String
    public var detail: String
    public var iconURLString: String?
    public var isHidden: Bool
    public var isEarned: Bool
    public var earnedAt: Date?
    public var earnedRate: Double?
    public var rarityRaw: Int?
    public var progressCurrent: Int?
    public var progressTarget: Int?
    public var progressUpdatedAt: Date?
    public var game: GameRecord?

    public init(gameId: String, trophy: Trophy) {
        key = Self.key(gameId: gameId, trophyId: trophy.id)
        self.gameId = gameId
        trophyId = trophy.id
        groupId = trophy.groupId
        typeRaw = trophy.type.rawValue
        name = trophy.name
        detail = trophy.detail
        isHidden = trophy.isHidden
        isEarned = trophy.isEarned
        update(from: trophy)
    }

    public static func key(gameId: String, trophyId: Int) -> String {
        "\(gameId)#\(trophyId)"
    }

    func update(from trophy: Trophy) {
        assign(\.groupId, trophy.groupId)
        assign(\.typeRaw, trophy.type.rawValue)
        assign(\.name, trophy.name)
        assign(\.detail, trophy.detail)
        assign(\.iconURLString, trophy.iconURL?.absoluteString)
        assign(\.isHidden, trophy.isHidden)
        assign(\.isEarned, trophy.isEarned)
        assign(\.earnedAt, trophy.earnedAt)
        assign(\.earnedRate, trophy.earnedRate)
        assign(\.rarityRaw, trophy.rarity?.rawValue)
        assign(\.progressCurrent, trophy.progress?.current)
        assign(\.progressTarget, trophy.progress?.target)
        assign(\.progressUpdatedAt, trophy.progress?.updatedAt)
    }

    public var type: TrophyType { TrophyType(rawValue: typeRaw) ?? .bronze }
    /// A base game's trophy still to earn on the way to the platinum.
    var isLeftToPlatinum: Bool { groupId == "default" && type != .platinum && !isEarned }
    /// The trophy for the statistics and the journal, once earned.
    public func earnedTrophy(gameName: String) -> EarnedTrophy? {
        guard isEarned, let earnedAt else { return nil }
        return EarnedTrophy(
            gameId: gameId, gameName: gameName, trophyId: trophyId, name: name, type: type,
            earnedAt: earnedAt, earnedRate: earnedRate, iconURL: iconURL
        )
    }

    public var rarity: TrophyRarity? { rarityRaw.flatMap(TrophyRarity.init(rawValue:)) }
    public var iconURL: URL? { PSNImageURL.from(iconURLString) }

    public var progress: TrophyProgress? {
        guard let progressTarget else { return nil }
        return TrophyProgress(current: progressCurrent ?? 0, target: progressTarget, updatedAt: progressUpdatedAt)
    }
}

/// The base game or a DLC of a game.
@Model
public final class TrophyGroupRecord {
    /// `NPWR28536_00#001`.
    @Attribute(.unique) public var key: String
    public var gameId: String
    public var groupId: String
    public var name: String
    public var detail: String?
    public var iconURLString: String?
    public var definedTotal: Int
    public var game: GameRecord?

    public init(gameId: String, group: TrophyGroup) {
        key = "\(gameId)#\(group.trophyGroupId)"
        self.gameId = gameId
        groupId = group.trophyGroupId
        name = group.trophyGroupName
        definedTotal = group.definedTrophies.total
        update(from: group)
    }

    func update(from group: TrophyGroup) {
        assign(\.name, group.trophyGroupName)
        assign(\.detail, group.trophyGroupDetail)
        assign(\.iconURLString, group.trophyGroupIconUrl)
        assign(\.definedTotal, group.definedTrophies.total)
    }

    public var isBaseGame: Bool { groupId == "default" }
}

/// The signed-in person: level, totals, when the library was last synced.
@Model
public final class ProfileRecord {
    @Attribute(.unique) public var accountId: String
    public var onlineId: String?
    public var avatarURLString: String?
    public var level: Int
    /// Percent towards the next level.
    public var levelProgress: Int
    /// 1–10: the colour of the level's badge.
    public var tier: Int
    public var earnedBronze: Int
    public var earnedSilver: Int
    public var earnedGold: Int
    public var earnedPlatinum: Int
    public var lastSyncedAt: Date?
    /// When the account's ratings came from the server (`RatingsService.restore`); here, so that a cache
    /// started over asks for them again.
    public var ratingsRestoredAt: Date?

    public init(summary: TrophySummary) {
        accountId = summary.accountId
        level = summary.level
        levelProgress = summary.progress
        tier = summary.tier
        earnedBronze = summary.earnedTrophies.bronze
        earnedSilver = summary.earnedTrophies.silver
        earnedGold = summary.earnedTrophies.gold
        earnedPlatinum = summary.earnedTrophies.platinum
    }

    func update(summary: TrophySummary, profile: PSNProfile?) {
        assign(\.level, summary.level)
        assign(\.levelProgress, summary.progress)
        assign(\.tier, summary.tier)
        assign(\.earnedBronze, summary.earnedTrophies.bronze)
        assign(\.earnedSilver, summary.earnedTrophies.silver)
        assign(\.earnedGold, summary.earnedTrophies.gold)
        assign(\.earnedPlatinum, summary.earnedTrophies.platinum)
        if let profile {
            assign(\.onlineId, profile.onlineId)
            assign(\.avatarURLString, profile.avatarURL?.absoluteString)
        }
    }

    /// Every platform's trophies, not only PS5's.
    public var earned: TrophyCounts {
        TrophyCounts(bronze: earnedBronze, silver: earnedSilver, gold: earnedGold, platinum: earnedPlatinum)
    }

    public var avatarURL: URL? { PSNImageURL.from(avatarURLString) }
}

/// Which trophy lists a game title (`PPSA…_00`) has. Asked once per title: it never changes.
@Model
public final class TitleLinkRecord {
    @Attribute(.unique) public var titleId: String
    public var listIds: [String]
    public var checkedAt: Date

    public init(titleId: String, listIds: [String], checkedAt: Date) {
        self.titleId = titleId
        self.listIds = listIds
        self.checkedAt = checkedAt
    }
}

/// Stratege's estimate of a game's platinum (docs/assistant.md §10): asked once in a while, a
/// miss kept too so the server is not asked again soon.
@Model
public final class PlatinumEstimateRecord {
    @Attribute(.unique) public var gameId: String
    /// Stratege has a page of the game's list.
    public var found: Bool
    public var difficulty: Double?
    public var hoursMin: Double?
    public var hoursMax: Double?
    public var averageHours: Double?
    /// The game's page on Stratege.
    public var urlString: String?
    public var checkedAt: Date

    public init(gameId: String, found: Bool, estimate: PlatinumEstimate?, urlString: String?, checkedAt: Date) {
        self.gameId = gameId
        self.found = found
        difficulty = estimate?.difficulty
        hoursMin = estimate?.hoursMin
        hoursMax = estimate?.hoursMax
        averageHours = estimate?.averageHours
        self.urlString = urlString
        self.checkedAt = checkedAt
    }

    /// Nil for a miss or a page without numbers.
    public var estimate: PlatinumEstimate? {
        guard found else { return nil }
        let value = PlatinumEstimate(difficulty: difficulty, hoursMin: hoursMin, hoursMax: hoursMax, averageHours: averageHours)
        return value.isEmpty ? nil : value
    }
}

/// A platinum's difficulty (docs/assistant.md §11): the person's own vote, until the server has it
/// and after, and what the other players say. Cache: a sent vote comes back from the server.
@Model
public final class PlatinumRatingRecord {
    @Attribute(.unique) public var gameId: String

    /// The person's vote, 1 to 5; nil: none, or taken back.
    public var difficultyRaw: Int?
    public var hours: Double?
    /// When the vote was given, changed or taken back.
    public var changedAt: Date?
    /// The server has the vote as it is here.
    public var isSent: Bool = true
    /// "I don't remember": the set of old platinums does not ask again.
    public var isSkipped: Bool = false

    /// The players' numbers, as of `checkedAt` (nil: never asked).
    public var count: Int = 0
    public var average: Double?
    public var levels: [Int] = []
    public var hoursMedian: Double?
    public var hoursLow: Double?
    public var hoursHigh: Double?
    public var checkedAt: Date?

    public init(gameId: String) {
        self.gameId = gameId
    }

    public var difficulty: PlatinumDifficulty? { difficultyRaw.flatMap(PlatinumDifficulty.init(rawValue:)) }

    /// Nil until the server was asked.
    public var summary: PlatinumRatingSummary? {
        guard checkedAt != nil else { return nil }
        var hours: PlatinumRatingSummary.Hours?
        if let hoursMedian, let hoursLow, let hoursHigh {
            hours = .init(median: hoursMedian, low: hoursLow, high: hoursHigh)
        }
        return PlatinumRatingSummary(count: count, average: average, levels: levels, hours: hours)
    }

    func update(_ summary: PlatinumRatingSummary, at date: Date) {
        assign(\.count, summary.count)
        assign(\.average, summary.average)
        assign(\.levels, summary.levels)
        assign(\.hoursMedian, summary.hours?.median)
        assign(\.hoursLow, summary.hours?.low)
        assign(\.hoursHigh, summary.hours?.high)
        checkedAt = date
    }
}

/// A PSN friend of the person, for comparing progress in shared games (cache: FriendsSync
/// rebuilds it).
@Model
public final class FriendRecord {
    @Attribute(.unique) public var accountId: String
    public var onlineId: String
    public var avatarURLString: String?
    /// The friend hides their trophies from others: nothing to compare.
    public var isHidden: Bool
    /// When the profile was read (online id and avatar change rarely: weekly).
    public var profileUpdatedAt: Date?
    /// When the trophy lists were read.
    public var titlesUpdatedAt: Date?

    public init(accountId: String) {
        self.accountId = accountId
        onlineId = ""
        isHidden = false
    }

    public var avatarURL: URL? { PSNImageURL.from(avatarURLString) }
}

/// One trophy list of a friend: progress only (the owner's decision, 2026-11-25).
@Model
public final class FriendTitleRecord {
    #Index<FriendTitleRecord>([\.friendId], [\.gameId])

    /// `accountId#NPWR…`.
    @Attribute(.unique) public var key: String
    public var friendId: String
    public var gameId: String
    public var progress: Int
    public var earnedTotal: Int
    public var hasPlatinum: Bool
    public var lastUpdated: Date

    public init(friendId: String, title: TrophyTitle) {
        key = "\(friendId)#\(title.npCommunicationId)"
        self.friendId = friendId
        gameId = title.npCommunicationId
        progress = title.progress
        earnedTotal = title.earnedTrophies.total
        hasPlatinum = title.isPlatinumEarned
        lastUpdated = title.lastUpdatedDateTime
    }

    /// What the list says now; a value that did not change is not written (`assign`).
    func update(from title: TrophyTitle) {
        assign(\.progress, title.progress)
        assign(\.earnedTotal, title.earnedTrophies.total)
        assign(\.hasPlatinum, title.isPlatinumEarned)
        assign(\.lastUpdated, title.lastUpdatedDateTime)
    }
}

/// A game's guide as the server built it (docs/assistant.md §4), kept for offline reading.
@Model
public final class GuideRecord {
    /// `NPWR28536_00:ru`.
    @Attribute(.unique) public var key: String
    public var gameId: String
    public var language: String
    public var json: Data
    public var fetchedAt: Date

    public init(gameId: String, language: String, json: Data, fetchedAt: Date) {
        key = "\(gameId):\(language)"
        self.gameId = gameId
        self.language = language
        self.json = json
        self.fetchedAt = fetchedAt
    }
}

/// A game's walkthrough plan as the server built it (docs/assistant.md §8): `NPWR…:ru`.
@Model
public final class WalkthroughRecord {
    @Attribute(.unique) public var key: String
    public var gameId: String
    public var language: String
    public var json: Data
    public var fetchedAt: Date

    public init(gameId: String, language: String, json: Data, fetchedAt: Date) {
        key = "\(gameId):\(language)"
        self.gameId = gameId
        self.language = language
        self.json = json
        self.fetchedAt = fetchedAt
    }
}

/// A chapter's steps as the server built them: `NPWR…:ru:c3`.
@Model
public final class ChapterRecord {
    @Attribute(.unique) public var key: String
    public var gameId: String
    public var language: String
    public var chapterId: String
    public var json: Data
    public var fetchedAt: Date

    public init(gameId: String, language: String, chapterId: String, json: Data, fetchedAt: Date) {
        key = "\(gameId):\(language):\(chapterId)"
        self.gameId = gameId
        self.language = language
        self.chapterId = chapterId
        self.json = json
        self.fetchedAt = fetchedAt
    }
}

// MARK: - The person's own data

/// What the person plans for a game.
@Model
public final class GamePlanRecord {
    public var gameId: String = ""
    public var statusRaw: String = GamePlanStatus.none.rawValue
    public var updatedAt: Date = Date.distantPast

    public init(gameId: String, status: GamePlanStatus, updatedAt: Date) {
        self.gameId = gameId
        statusRaw = status.rawValue
        self.updatedAt = updatedAt
    }

    public var status: GamePlanStatus { GamePlanStatus(rawValue: statusRaw) ?? .none }
}

/// A play session: a step on the way to a game's platinum (docs/domains/screens.md §3.5).
@Model
public final class PlaySessionRecord {
    public var sessionId: String = ""
    public var gameId: String = ""
    /// The game's name then: the history reads even if the game leaves PSN's list.
    public var gameName: String = ""
    public var startedAt: Date = Date.distantPast
    public var endedAt: Date?
    /// While paused: when the pause began.
    public var pausedAt: Date?
    /// The pauses before the current one, in seconds.
    public var pausedSeconds: Double = 0
    /// The trophies the session aims at.
    public var goalTrophyIds: [Int] = []
    /// Goals ticked by hand (an earned goal is done anyway).
    public var checkedGoalTrophyIds: [Int] = []
    /// Trophies earned while it ran.
    public var earnedTrophyIds: [Int] = []
    public var startProgress: Int = 0
    public var endProgress: Int?
    /// PSN's time played in the game at the start and at the end: the session's real time.
    public var startPlaySeconds: Double?
    public var endPlaySeconds: Double?
    /// "Where I stopped".
    public var note: String = ""
    /// Plati's summary and what to do next (stage 3).
    public var summary: String?
    public var nextSteps: String?

    public init(sessionId: String, gameId: String, gameName: String, startedAt: Date, startProgress: Int, startPlaySeconds: Double?) {
        self.sessionId = sessionId
        self.gameId = gameId
        self.gameName = gameName
        self.startedAt = startedAt
        self.startProgress = startProgress
        self.startPlaySeconds = startPlaySeconds
    }

    public var isRunning: Bool { endedAt == nil }
    public var isPaused: Bool { pausedAt != nil }

    /// Time played by the session's clock, pauses left out.
    public func elapsed(at date: Date) -> TimeInterval {
        let end = endedAt ?? pausedAt ?? date
        return max(0, end.timeIntervalSince(startedAt) - pausedSeconds)
    }

    /// The moment a clock that skips the pauses would have started: what `Text(timerInterval:)`
    /// and `RelativeTime(.clock)` count from.
    public var clockStart: Date { startedAt.addingTimeInterval(pausedSeconds) }

    /// PSN's own count of the time, once the session is over and PSN has both ends.
    public var psnSeconds: Double? {
        guard let start = startPlaySeconds, let end = endPlaySeconds, end >= start else { return nil }
        return end - start
    }

    /// The stretch of PSN's count a finished session covers, nil where PSN had not both ends.
    public var playSpan: ClosedRange<Double>? {
        guard let start = startPlaySeconds, let end = endPlaySeconds, end >= start else { return nil }
        return start...end
    }

    /// How long a finished session was: PSN's count where it has one, else the clock.
    public var playedSeconds: Double {
        if let psnSeconds, psnSeconds > 0 { return psnSeconds }
        return elapsed(at: endedAt ?? startedAt)
    }

    /// Whether the journal shows it: a minute of play, a trophy or a note. Versions before 1.3 kept
    /// sessions of a few seconds; they stay in the store and off the screens.
    public var isWorthShowing: Bool {
        playedSeconds >= 60 || !earnedTrophyIds.isEmpty || !note.isEmpty
    }

    /// The finished session as the journal counts it.
    public var journalSession: JournalDays.Session {
        JournalDays.Session(
            id: sessionId, gameId: gameId, gameName: gameName, startedAt: startedAt, endedAt: endedAt ?? startedAt,
            seconds: playedSeconds, trophyIds: earnedTrophyIds, note: note
        )
    }

    public func isGoalDone(_ trophyId: Int) -> Bool {
        earnedTrophyIds.contains(trophyId) || checkedGoalTrophyIds.contains(trophyId)
    }
}

/// A conversation with Plati: the general one (`gameId` "") or a game's. The wire history goes
/// back to the server as it is; the display history is what the chat shows.
@Model
public final class ConversationRecord {
    public var gameId: String = ""
    public var messagesData: Data = Data()
    public var displayData: Data = Data()
    public var updatedAt: Date = Date.distantPast

    public init(gameId: String, updatedAt: Date) {
        self.gameId = gameId
        self.updatedAt = updatedAt
    }
}

/// Where the person is in a game's walkthrough, beyond what their trophies say: the steps they
/// ticked (`c2/s5`), the chapters they marked done, the chapter they said they are on ("" when
/// worked out from the rest). One per game; the language of the walkthrough doesn't matter.
@Model
public final class WalkthroughProgressRecord {
    public var gameId: String = ""
    public var checkedSteps: [String] = []
    public var doneChapters: [String] = []
    public var currentChapter: String = ""
    public var updatedAt: Date = Date.distantPast

    public init(gameId: String, updatedAt: Date) {
        self.gameId = gameId
        self.updatedAt = updatedAt
    }
}

/// A store game on the person's "Want the platinum" list (docs/domains/screens.md §3.2): the game
/// as the store gave it (JSON of `CatalogGame`, to open its card again) and what Stratege said the
/// platinum takes, kept for the list's order. One per store concept.
@Model
public final class WishlistRecord {
    /// The store's concept id (`CatalogGame.id`).
    public var conceptId: String = ""
    public var name: String = ""
    /// `CatalogGame` as JSON.
    public var gameData: Data = Data()
    /// The trophy list, once Stratege found it ("" before): the person's own game when they
    /// start playing it.
    public var npCommunicationId: String = ""
    public var difficulty: Double?
    public var hoursMin: Double?
    public var hoursMax: Double?
    public var averageHours: Double?
    public var platinumPercent: Double?
    public var addedAt: Date = Date.distantPast
    public var updatedAt: Date = Date.distantPast

    public init(conceptId: String, name: String, gameData: Data, addedAt: Date) {
        self.conceptId = conceptId
        self.name = name
        self.gameData = gameData
        self.addedAt = addedAt
        updatedAt = addedAt
    }

    public var game: CatalogGame? { try? JSONDecoder().decode(CatalogGame.self, from: gameData) }

    public var estimate: PlatinumEstimate {
        PlatinumEstimate(difficulty: difficulty, hoursMin: hoursMin, hoursMax: hoursMax, averageHours: averageHours)
    }

    public var item: WishlistItem {
        WishlistItem(id: conceptId, name: name, addedAt: addedAt, estimate: estimate)
    }
}

/// The person's note on a game or one of its trophies (`trophyId` -1 for the game).
@Model
public final class NoteRecord {
    public var gameId: String = ""
    public var trophyId: Int = -1
    public var text: String = ""
    public var updatedAt: Date = Date.distantPast

    public init(gameId: String, trophyId: Int?, text: String, updatedAt: Date) {
        self.gameId = gameId
        self.trophyId = trophyId ?? -1
        self.text = text
        self.updatedAt = updatedAt
    }
}
#endif
