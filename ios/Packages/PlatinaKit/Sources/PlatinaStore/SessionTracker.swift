#if canImport(SwiftData)
import Foundation
import Observation
import PSNKit
import PlatinaCore

/// The running session (docs/domains/screens.md §3.5): it starts and ends by itself, by what PSN says
/// runs on the console (`observe`, `AutoSession`); pause, goals, the check for new trophies. The app
/// shows it, mirrors it into the Live Activity (`onChange`) and celebrates (`onEarned`); this class
/// keeps it in the store.
@MainActor
@Observable
public final class SessionTracker {
    public private(set) var current: PlaySessionRecord?
    /// Trophies the last check found, for the celebration.
    public private(set) var lastEarned: [TrophyRecord] = []
    public private(set) var isChecking = false
    public private(set) var lastCheckedAt: Date?

    /// The session changed (started, paused, goals, trophies, ended): the Live Activity follows.
    @ObservationIgnored public var onChange: ((PlaySessionRecord?) -> Void)?
    /// New trophies were found during the session.
    @ObservationIgnored public var onEarned: (([TrophyRecord], PlaySessionRecord) -> Void)?
    /// The person ended the session: its summary shows.
    @ObservationIgnored public var onEnded: ((PlaySessionRecord) -> Void)?
    /// A session started by itself.
    @ObservationIgnored public var onStarted: ((PlaySessionRecord) -> Void)?
    /// A session ended by itself: the game was closed, or another one started. No sheet.
    @ObservationIgnored public var onEndedByItself: ((PlaySessionRecord) -> Void)?

    /// How often the screen checks for new trophies while the app is open.
    public let checkInterval: TimeInterval

    private let store: LibraryStore
    private let sync: LibrarySync
    private let defaults: UserDefaults
    private let now: () -> Date

    /// When the console last ran the running session's game (`SessionWatch`): kept between launches.
    private static let watchKey = "session.watch"
    /// The game whose session was ended by hand while it ran.
    private static let stoppedKey = "session.stoppedGame"
    /// Shorter than this with nothing in it, a session is not kept.
    private static let shortest: TimeInterval = 60

    public init(
        store: LibraryStore, sync: LibrarySync, checkInterval: TimeInterval = 120,
        defaults: UserDefaults = .standard, now: @escaping () -> Date = { Date() }
    ) {
        self.store = store
        self.sync = sync
        self.checkInterval = checkInterval
        self.defaults = defaults
        self.now = now
        current = try? store.runningSession()
    }

    public var isRunning: Bool { current != nil }

    /// Takes the store's running session as the current one: a session put in the store outside
    /// the tracker (the App Store screenshots' demo seeds one).
    public func adoptRunningSession() {
        current = try? store.runningSession()
        lastEarned = []
        onChange?(current)
    }

    // MARK: By itself

    @ObservationIgnored private var isObserving = false

    /// A fresh look at the console: starts the session of the game that runs, ends the one whose game
    /// was closed.
    public func observe(_ console: ConsoleState) async {
        guard !isObserving else { return }
        isObserving = true
        defer { isObserving = false }
        if console == .idle || console == .otherGame || (console.gameId != nil && console.gameId != stoppedGameId) {
            stoppedGameId = nil
        }
        let running = current.map { AutoSession.Running(gameId: $0.gameId, watch: watch(of: $0)) }
        switch AutoSession.decide(running: running, console: console, stoppedGameId: stoppedGameId, now: now()) {
        case .nothing:
            break
        case .seen:
            if let current { savedWatch = SessionWatch(sessionId: current.sessionId, lastSeen: now()) }
        case .missed:
            if let watch = running?.watch {
                savedWatch = SessionWatch(sessionId: watch.sessionId, lastSeen: watch.lastSeen, missedAt: now())
            }
        case .start(let gameId):
            await start(gameId: gameId)
        case .end:
            await endByItself()
        case .replace(let gameId):
            await endByItself()
            await start(gameId: gameId)
        }
    }

    /// Starts a session in a game: the one already running in it goes on, one in another game ends
    /// first.
    func start(gameId: String) async {
        if let current {
            guard current.gameId != gameId else { return }
            await endByItself()
        }
        if let running = try? store.runningSession(), running.gameId == gameId {
            // Another device's, brought by iCloud: one evening, one session.
            savedWatch = SessionWatch(sessionId: running.sessionId, lastSeen: now())
            current = running
            onChange?(running)
            return
        }
        // PSN's count before the session, so the end can tell the difference; what it has just added
        // to the game is this session's own start.
        let already = await sync.refreshPlayTime(startingGameId: gameId)
        let date = now()
        let startedAt = already.map { max($0.since, date.addingTimeInterval(-$0.seconds)) } ?? date
        guard let session = try? store.startSession(gameId: gameId, at: startedAt, startPlaySeconds: already?.from) else { return }
        savedWatch = SessionWatch(sessionId: session.sessionId, lastSeen: date)
        current = session
        lastEarned = []
        onStarted?(session)
        onChange?(session)
    }

    /// The last look for trophies and at the time played, then the journal, with the time the game was
    /// really closed at.
    private func endByItself() async {
        guard let session = current else { return }
        let lastSeen = watch(of: session).lastSeen
        await check()
        await sync.refreshPlayTime()
        let game = try? store.game(session.gameId)
        let played = game?.playSeconds.flatMap { count in session.startPlaySeconds.map { count - $0 } }
        let end = AutoSession.endDate(
            startedAt: session.startedAt, lastSeen: lastSeen, lastPlayed: game?.lastPlayed, played: played, now: now()
        )
        try? store.endSession(session, at: end)
        try? store.attachEarned(to: session)
        savedWatch = nil
        current = nil
        lastEarned = []
        let isEmpty = session.playedSeconds < Self.shortest && session.earnedTrophyIds.isEmpty && session.note.isEmpty
        if isEmpty {
            // Seen once and gone: PSN's count tells it later, if there was any play.
            try? store.deleteSession(session)
            onChange?(nil)
        } else {
            onChange?(nil)
            onEndedByItself?(session)
        }
    }

    private func watch(of session: PlaySessionRecord) -> SessionWatch {
        if let savedWatch, savedWatch.sessionId == session.sessionId { return savedWatch }
        // Another device's, or an earlier version's: seen when it started.
        return SessionWatch(sessionId: session.sessionId, lastSeen: session.startedAt)
    }

    private var savedWatch: SessionWatch? {
        get { defaults.data(forKey: Self.watchKey).flatMap { try? JSONDecoder().decode(SessionWatch.self, from: $0) } }
        set { defaults.set(newValue.flatMap { try? JSONEncoder().encode($0) }, forKey: Self.watchKey) }
    }

    private var stoppedGameId: String? {
        get { defaults.string(forKey: Self.stoppedKey) }
        set { defaults.set(newValue, forKey: Self.stoppedKey) }
    }

    // MARK: By hand

    public func pause() {
        guard let current else { return }
        try? store.pause(current, at: now())
        onChange?(current)
    }

    public func resume() {
        guard let current else { return }
        try? store.resume(current, at: now())
        onChange?(current)
    }

    /// Looks for new trophies of the session's game. Quiet while one check runs.
    @discardableResult
    public func check() async -> [TrophyRecord] {
        guard let session = current, !isChecking else { return [] }
        isChecking = true
        defer {
            isChecking = false
            lastCheckedAt = now()
        }
        guard let earned = try? await sync.checkGame(session.gameId), !earned.isEmpty else { return [] }
        try? store.recordEarned(earned.map(\.trophyId), in: session)
        lastEarned = earned
        onEarned?(earned, session)
        onChange?(session)
        return earned
    }

    /// Whether a check is due: the app's timer asks it while the screen is on.
    public var isCheckDue: Bool {
        guard current != nil, !isChecking else { return false }
        guard let lastCheckedAt else { return true }
        return now().timeIntervalSince(lastCheckedAt) >= checkInterval
    }

    public func setGoals(_ trophyIds: [Int]) {
        guard let current else { return }
        try? store.setGoals(trophyIds, for: current)
        onChange?(current)
    }

    public func toggleGoal(_ trophyId: Int) {
        guard let current else { return }
        try? store.toggleGoal(trophyId, in: current)
        onChange?(current)
    }

    public func setNote(_ text: String) {
        guard let current else { return }
        try? store.setNote(text, for: current)
    }

    /// The person ends the session: a last look for trophies and at the time played, then the journal.
    /// The game may still run: its session does not start again until it has been closed.
    public func end() async {
        guard let session = current else { return }
        await check()
        await sync.refreshPlayTime()
        try? store.endSession(session, at: now())
        try? store.attachEarned(to: session)
        stoppedGameId = session.gameId
        savedWatch = nil
        current = nil
        lastEarned = []
        onChange?(nil)
        onEnded?(session)
    }

    /// The goals of the running session as trophies, in the order they were set.
    public func goalTrophies() -> [TrophyRecord] {
        guard let current, let game = try? store.game(current.gameId) else { return [] }
        let byId = Dictionary(game.trophies.map { ($0.trophyId, $0) }, uniquingKeysWith: { first, _ in first })
        return current.goalTrophyIds.compactMap { byId[$0] }
    }
}
#endif
