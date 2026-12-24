#if canImport(SwiftData)
import Foundation
import Observation
import os
import PSNKit
import PlatinaCore

/// Fills the store from PSN, sparing Sony's limits (docs/architecture.md):
/// - the trophy lists, the level and the profile every sync (three requests);
/// - trophies only for games that changed, newest first, `requestBudget` requests a sync; a big
///   library's first fill takes a few syncs;
/// - the time played, asking each game title's trophy lists once.
/// A sync runs on launch, on return to the app and on pull to refresh; on its own no more often
/// than every `minimumInterval`, unless games are still waiting for their trophies.
@MainActor
@Observable
public final class LibrarySync {
    public enum Status: Equatable, Sendable {
        case idle
        /// `done` of `total` games' trophies fetched in this sync (0 of 0 while reading the list).
        case syncing(done: Int, total: Int)
        case failed(PSNError)
    }

    public private(set) var status: Status = .idle
    /// Games whose trophies wait for the next sync.
    public private(set) var pendingGames = 0
    public private(set) var lastSyncedAt: Date?

    /// Session errors go here, for the app to sign out.
    @ObservationIgnored public var onError: ((PSNError) -> Void)?
    /// Trophies a sync found earned since the store last saw them (not on a first fill): the
    /// background refresh tells the person about them.
    @ObservationIgnored public var onNewTrophies: (([TrophyRecord]) -> Void)?
    /// The journal got what was played with the app closed (`PlayJournal`).
    @ObservationIgnored public var onJournaled: (([PlaySessionRecord]) -> Void)?
    /// After every finished sync: the widgets' snapshot follows.
    @ObservationIgnored public var onSynced: (() -> Void)?

    private static let log = Logger(subsystem: "dakacom.Platina", category: "Sync")

    public var isSyncing: Bool {
        if case .syncing = status { return true }
        return false
    }

    private let client: PSNClient
    private let store: LibraryStore
    private let requestBudget: Int
    private let minimumInterval: TimeInterval
    private let now: () -> Date

    public init(
        client: PSNClient,
        store: LibraryStore,
        requestBudget: Int = SyncPlanner.defaultRequestBudget,
        minimumInterval: TimeInterval = 10 * 60,
        now: @escaping () -> Date = { Date() }
    ) {
        self.client = client
        self.store = store
        self.requestBudget = requestBudget
        self.minimumInterval = minimumInterval
        self.now = now
        lastSyncedAt = try? store.profile()?.lastSyncedAt
    }

    /// Syncs the library.
    /// - Parameters:
    ///   - force: pull to refresh: whatever the time since the last sync.
    ///   - priority: a game on screen fetches its trophies first.
    public func sync(force: Bool = false, priority: String? = nil) async {
        guard !isSyncing else { return }
        if !force, pendingGames == 0, let lastSyncedAt, now().timeIntervalSince(lastSyncedAt) < minimumInterval {
            return
        }
        status = .syncing(done: 0, total: 0)
        do {
            async let summaryRequest = client.trophySummary()
            async let titlesRequest = client.trophyTitles()
            let summary = try await summaryRequest
            let titles = try await titlesRequest.filter(\.isSupported)
            let profile = try? await client.profile(accountId: summary.accountId)
            try store.save(summary: summary, profile: profile, syncedAt: nil)
            try store.save(titles: titles)
            try store.countTrophiesLeft()

            let plan = SyncPlanner.plan(
                titles: titles, stored: try store.detailStates(), requestBudget: requestBudget, priority: priority
            )
            status = .syncing(done: 0, total: plan.items.count)
            var newlyEarned: [TrophyRecord] = []
            for (index, item) in plan.items.enumerated() {
                // Saved every few games, and after the last: each save makes every screen on the
                // store read again, and a first sync fetches dozens of games.
                let saving = (index + 1) % Self.gamesPerSave == 0 || index == plan.items.count - 1
                newlyEarned += try await fetchTrophies(of: item.title, groups: item.fetchesGroups, saving: saving)
                status = .syncing(done: index + 1, total: plan.items.count)
            }
            if !newlyEarned.isEmpty {
                onNewTrophies?(newlyEarned)
            }
            pendingGames = plan.deferred

            try await syncPlayTime()
            try store.tidyJournal()

            let finished = now()
            try store.markSynced(at: finished)
            lastSyncedAt = finished
            status = .idle
            onSynced?()
        } catch {
            // The games fetched since the last save stay: PSN asking to wait mid-sync would
            // otherwise fetch them again next time.
            try? store.commit()
            fail(error)
        }
    }

    /// Forgets the last sync, for a sign-out: the store's cache is gone with it, so the next
    /// sign-in syncs at once instead of waiting out `minimumInterval` with nothing on screen.
    public func reset() {
        status = .idle
        pendingGames = 0
        lastSyncedAt = nil
        presenceCheckedAt = nil
        presenceState = .unknown
    }

    /// The trophies of one game now, when its screen opens and they are missing or behind.
    public func refreshGame(_ gameId: String) async {
        guard let game = try? store.game(gameId), !game.hasCurrentDetails else { return }
        let title = game.title
        let fetchesGroups = title.hasTrophyGroups && game.groups.isEmpty
        do {
            try await fetchTrophies(of: title, groups: fetchesGroups)
        } catch {
            fail(error)
        }
    }

    /// Asks PSN whether a game changed and brings the change: one request when nothing did, two
    /// when trophies were earned (a session asks this every couple of minutes). A patch that
    /// added trophies fetches them all. Returns the trophies earned since the last look.
    public func checkGame(_ gameId: String) async throws -> [TrophyRecord] {
        guard let game = try store.game(gameId) else { return [] }
        let title = game.title
        do {
            let progress = try await client.progress(for: title)
            if progress.trophySetVersion != game.trophySetVersion || game.trophies.isEmpty {
                let before = Set(game.trophies.filter(\.isEarned).map(\.trophyId))
                let updated = TrophyTitle(
                    npCommunicationId: title.npCommunicationId, npServiceName: title.npServiceName,
                    trophySetVersion: progress.trophySetVersion, trophyTitleName: title.trophyTitleName,
                    trophyTitleIconUrl: title.trophyTitleIconUrl, trophyTitlePlatform: title.trophyTitlePlatform,
                    hasTrophyGroups: title.hasTrophyGroups, definedTrophies: title.definedTrophies,
                    earnedTrophies: progress.earnedTrophies, progress: progress.progress,
                    lastUpdatedDateTime: progress.lastUpdatedDateTime
                )
                try await fetchTrophies(of: updated, groups: title.hasTrophyGroups)
                return (try store.game(gameId)?.trophies ?? []).filter { $0.isEarned && !before.contains($0.trophyId) }
            }
            guard progress.lastUpdatedDateTime != game.lastUpdated || progress.earnedTrophies != game.earned else {
                return []
            }
            let earnings = try await client.earnings(for: title)
            return try store.save(progress: progress, earnings: earnings, for: gameId)
        } catch {
            fail(error)
            throw error
        }
    }

    /// The time played, now: at the start and the end of a session.
    /// - Parameter startingGameId: The game a session is about to start in. Time PSN has just added to
    ///   it is the start of that session, seen late: it comes back instead of going into the journal.
    @discardableResult
    public func refreshPlayTime(startingGameId: String? = nil) async -> PlayGrowth? {
        do {
            return try await syncPlayTime(startingGameId: startingGameId)
        } catch {
            fail(error)
            return nil
        }
    }

    @ObservationIgnored private var presenceCheckedAt: Date?
    @ObservationIgnored private var presenceState = ConsoleState.unknown

    /// What runs on the console now. PSN is asked at most every three minutes; in between the last
    /// answer comes back, not `isFresh`.
    public func console(force: Bool = false) async -> (state: ConsoleState, isFresh: Bool) {
        if !force, let checked = presenceCheckedAt, now().timeIntervalSince(checked) < Self.presenceInterval {
            return (presenceState, false)
        }
        presenceCheckedAt = now()
        guard let presence = try? await client.presence() else {
            // No network, or the person hides what they play: that says nothing about the game.
            presenceState = .unknown
            return (.unknown, true)
        }
        guard let running = presence.runningGame else {
            presenceState = .idle
            return (.idle, true)
        }
        var links = (try? store.titleLinks()) ?? [:]
        if links[running.npTitleId] == nil {
            if let answer = try? await client.trophyLinks(forTitleIds: [running.npTitleId]) {
                try? store.save(links: answer, asked: [running.npTitleId], at: now())
                links = (try? store.titleLinks()) ?? links
            } else {
                // Which game it is is not known: it may be the session's.
                presenceState = .unknown
                return (.unknown, true)
            }
        }
        let gameId = links[running.npTitleId]?.first { (try? store.game($0)) != nil }
        presenceState = gameId.map(ConsoleState.game) ?? .otherGame
        return (presenceState, true)
    }

    static let presenceInterval: TimeInterval = 180

    /// How many games' trophies a sync fetches between two saves.
    static let gamesPerSave = 5

    @discardableResult
    private func fetchTrophies(of title: TrophyTitle, groups fetchesGroups: Bool, saving: Bool = true) async throws -> [TrophyRecord] {
        async let trophiesRequest = client.trophies(for: title)
        var groups: [TrophyGroup]?
        if fetchesGroups {
            groups = try await client.trophyGroups(for: title)
        }
        let trophies = try await trophiesRequest
        return try store.save(trophies: trophies, groups: groups, for: title, saving: saving)
    }

    /// The time played. Only a session or rate-limit error stops the sync: without the game
    /// list the library is still whole.
    @discardableResult
    private func syncPlayTime(startingGameId: String? = nil) async throws -> PlayGrowth? {
        do {
            // PS5 and PS4 titles alike (the game list asks for both): a PS4 game's time, cover and
            // art come only through its title's link to the trophy list.
            let played = try await client.playedGames()
            let unlinked = PlayTimeLinker.unlinkedTitleIds(played: played, known: try store.knownTitleIds(), limit: 25)
            if !unlinked.isEmpty {
                let links = try await client.trophyLinks(forTitleIds: unlinked)
                try store.save(links: links, asked: unlinked, at: now())
            }
            var grown = try store.save(playTime: PlayTimeLinker.playTime(played: played, links: try store.titleLinks()))
            var starting: PlayGrowth?
            if let index = grown.firstIndex(where: { $0.gameId == startingGameId && PlayJournal.isStillPlaying($0, now: now()) }) {
                starting = grown.remove(at: index)
            }
            let journaled = try store.journal(grown)
            if !journaled.isEmpty { onJournaled?(journaled) }
            return starting
        } catch let error as PSNError {
            switch error {
            case .sessionExpired, .notSignedIn, .rateLimited: throw error
            default: return nil
            }
        }
    }

    private func fail(_ error: any Error) {
        // A view that started the sync went away: nothing failed, the next sync picks it up.
        if error is CancellationError {
            if isSyncing { status = .idle }
            return
        }
        Self.log.error("Sync failed: \(String(describing: error), privacy: .public)")
        let psnError = (error as? PSNError) ?? .decoding(String(describing: error))
        status = .failed(psnError)
        onError?(psnError)
    }
}
#endif
