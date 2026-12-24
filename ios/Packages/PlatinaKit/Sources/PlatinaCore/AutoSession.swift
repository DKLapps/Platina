import Foundation

/// What PSN says runs on the person's console.
public enum ConsoleState: Equatable, Sendable {
    /// A game of the library.
    case game(String)
    /// A game the library does not have.
    case otherGame
    /// Nothing runs, or the console is off.
    case idle
    /// PSN did not answer, or the person hides what they play.
    case unknown

    public var gameId: String? {
        if case .game(let id) = self { return id }
        return nil
    }
}

/// What the app remembers of the running session between two looks at the console.
public struct SessionWatch: Codable, Equatable, Sendable {
    public let sessionId: String
    /// When the console was last seen running the session's game.
    public var lastSeen: Date
    /// When it was first seen not running it.
    public var missedAt: Date?

    public init(sessionId: String, lastSeen: Date, missedAt: Date? = nil) {
        self.sessionId = sessionId
        self.lastSeen = lastSeen
        self.missedAt = missedAt
    }
}

/// When a session starts and ends by itself (docs/domains/screens.md §3.5): the app looks at the
/// console while it is open, and nobody presses anything.
public enum AutoSession {
    /// Two looks this far apart must both miss the game before its session ends.
    public static let missInterval: TimeInterval = 60
    /// The game unseen this long (the app was closed): one miss is enough.
    public static let staleAfter: TimeInterval = 30 * 60
    /// The same game again after this long is another evening, not the same session.
    public static let newSessionAfter: TimeInterval = 6 * 3600
    /// PSN says nothing at all this long: the session cannot still be running.
    public static let abandonedAfter: TimeInterval = 12 * 3600

    public struct Running: Equatable, Sendable {
        public let gameId: String
        public let watch: SessionWatch

        public init(gameId: String, watch: SessionWatch) {
            self.gameId = gameId
            self.watch = watch
        }
    }

    public enum Decision: Equatable, Sendable {
        case nothing
        /// The session's game is still on.
        case seen
        /// The first look that missed it.
        case missed
        case start(gameId: String)
        case end
        /// The running session ends, another starts.
        case replace(gameId: String)
    }

    /// - Parameter stoppedGameId: The game whose session the person ended by hand while it ran: it
    ///   does not start again until the game has been closed.
    public static func decide(
        running: Running?, console: ConsoleState, stoppedGameId: String?, now: Date
    ) -> Decision {
        guard let running else {
            guard let gameId = console.gameId, gameId != stoppedGameId else { return .nothing }
            return .start(gameId: gameId)
        }
        let unseen = now.timeIntervalSince(running.watch.lastSeen)
        switch console {
        case .unknown:
            return unseen >= abandonedAfter ? .end : .nothing
        case .game(let gameId):
            if gameId != running.gameId { return .replace(gameId: gameId) }
            return unseen >= newSessionAfter ? .replace(gameId: gameId) : .seen
        case .idle, .otherGame:
            if unseen >= staleAfter { return .end }
            guard let missedAt = running.watch.missedAt else { return .missed }
            return now.timeIntervalSince(missedAt) >= missInterval ? .end : .nothing
        }
    }

    /// When a session that ended by itself was over: PSN's last play where it fits the time PSN
    /// counted, else the last look that saw the game.
    /// - Parameter played: What PSN's count grew by since the session's start.
    public static func endDate(
        startedAt: Date, lastSeen: Date, lastPlayed: Date?, played: TimeInterval?, now: Date
    ) -> Date {
        var end = max(startedAt, lastSeen)
        if let lastPlayed, lastPlayed > end {
            let counted = startedAt.addingTimeInterval(max(0, played ?? 0))
            // Played again since, with a long break between: PSN's last play is not this session's.
            let fits = lastPlayed <= max(counted, lastSeen).addingTimeInterval(staleAfter)
            end = fits ? lastPlayed : max(end, counted)
        }
        return min(end, max(now, startedAt))
    }
}
