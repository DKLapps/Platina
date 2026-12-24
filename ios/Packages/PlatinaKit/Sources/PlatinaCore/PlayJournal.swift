import Foundation

/// A game's time played grew between two looks at PSN's game list.
public struct PlayGrowth: Equatable, Sendable {
    public let gameId: String
    /// PSN's count before and now, in seconds.
    public let from: Double
    public let to: Double
    /// The last play before, and now.
    public let since: Date
    public let until: Date

    public init(gameId: String, from: Double, to: Double, since: Date, until: Date) {
        self.gameId = gameId
        self.from = from
        self.to = to
        self.since = since
        self.until = until
    }

    public var seconds: Double { to - from }
}

/// The journal of what was played with the app closed (docs/domains/screens.md §3.5): PSN tells only
/// how much a game's time grew, and that is enough for "1 h 40 min, two trophies". Everything here
/// counts on PSN's own clock of the game, so what one device journaled another does not repeat.
public enum PlayJournal {
    /// Less than this is a menu opened and closed.
    public static let minimum: Double = 5 * 60
    /// PSN's numbers settle within this.
    static let slack: TimeInterval = 10 * 60
    /// The journal's own entries, told by their id from the sessions the app saw.
    static let prefix = "psn-"

    public static func isJournaled(_ sessionId: String) -> Bool { sessionId.hasPrefix(prefix) }

    /// How a game's time grew, nil when it did not, or when the growth cannot be play: a game's list
    /// linked to one more title adds that title's whole past at once.
    public static func growth(
        gameId: String, from: Double?, since: Date?, to: Double, until: Date?
    ) -> PlayGrowth? {
        guard let from, let since, let until, to > from, until > since,
              to - from <= until.timeIntervalSince(since) + slack else { return nil }
        return PlayGrowth(gameId: gameId, from: from, to: to, since: since, until: until)
    }

    /// The longest stretch of the growth that no session of the game has, nil under `minimum`.
    /// - Parameter spans: The sessions' own stretches of PSN's count.
    public static func uncovered(_ growth: PlayGrowth, by spans: [ClosedRange<Double>]) -> ClosedRange<Double>? {
        gaps(in: growth.from...growth.to, spans)
            .filter { $0.upperBound - $0.lowerBound >= minimum }
            .max { ($0.upperBound - $0.lowerBound) < ($1.upperBound - $1.lowerBound) }
    }

    /// The finished session goes on in this growth: PSN counted late, or the person played on after
    /// the app last looked.
    public static func continues(endedAt: Date, endPlaySeconds: Double, growth: PlayGrowth) -> Bool {
        let ahead = growth.from - endPlaySeconds
        guard ahead >= -1, ahead <= slack else { return false }
        return growth.until.timeIntervalSince(endedAt) <= growth.seconds + AutoSession.staleAfter
    }

    /// The growth is the start of what runs now: the game was on before the app looked.
    public static func isStillPlaying(_ growth: PlayGrowth, now: Date) -> Bool {
        now.timeIntervalSince(growth.until) <= 15 * 60 && growth.seconds <= AutoSession.abandonedAfter
    }

    public struct Entry: Equatable, Sendable {
        public let sessionId: String
        public let startedAt: Date
        public let endedAt: Date
    }

    /// The session a stretch of growth was: it ended with PSN's last play and took as long as PSN
    /// counted. Several evenings between two looks read as one, with their real total.
    public static func entry(for growth: PlayGrowth, _ span: ClosedRange<Double>) -> Entry {
        let endedAt = growth.until.addingTimeInterval(span.upperBound - growth.to)
        let startedAt = max(growth.since, endedAt.addingTimeInterval(span.lowerBound - span.upperBound))
        return Entry(
            sessionId: "\(prefix)\(growth.gameId)-\(Int(span.upperBound))", startedAt: min(startedAt, endedAt), endedAt: endedAt
        )
    }

    /// One finished session of a game, as `redundant` sees it.
    public struct Kept: Equatable, Sendable {
        public let sessionId: String
        public let startedAt: Date
        public let span: ClosedRange<Double>
        /// The person wrote a note in it, or Plati a summary: never removed.
        public let hasWords: Bool

        public init(sessionId: String, startedAt: Date, span: ClosedRange<Double>, hasWords: Bool) {
            self.sessionId = sessionId
            self.startedAt = startedAt
            self.span = span
            self.hasWords = hasWords
        }
    }

    /// The journal's entries of one game that the other sessions already tell (their indices):
    /// two devices journal the same evening before iCloud brings them together. Every device comes
    /// to the same answer, whatever the order it got them in.
    public static func redundant(_ sessions: [Kept]) -> [Int] {
        var gone = Set<Int>()
        // The longest first: two evenings told apart say more than the two as one.
        let order = sessions.indices
            .filter { isJournaled(sessions[$0].sessionId) && !sessions[$0].hasWords }
            .sorted { lhs, rhs in
                let (a, b) = (sessions[lhs], sessions[rhs])
                let (lengthA, lengthB) = (a.span.upperBound - a.span.lowerBound, b.span.upperBound - b.span.lowerBound)
                if lengthA != lengthB { return lengthA > lengthB }
                if a.sessionId != b.sessionId { return a.sessionId > b.sessionId }
                return a.startedAt > b.startedAt
            }
        for index in order {
            let span = sessions[index].span
            let others = sessions.indices.filter { $0 != index && !gone.contains($0) }.map { sessions[$0].span }
            let left = gaps(in: span, others).reduce(0) { $0 + $1.upperBound - $1.lowerBound }
            if left < min(minimum, (span.upperBound - span.lowerBound) / 2) { gone.insert(index) }
        }
        return gone.sorted()
    }

    private static func gaps(in range: ClosedRange<Double>, _ spans: [ClosedRange<Double>]) -> [ClosedRange<Double>] {
        var gaps: [ClosedRange<Double>] = []
        var start = range.lowerBound
        for span in spans.sorted(by: { $0.lowerBound < $1.lowerBound }) {
            if span.lowerBound >= range.upperBound { break }
            if span.lowerBound > start { gaps.append(start...span.lowerBound) }
            start = max(start, span.upperBound)
            if start >= range.upperBound { return gaps }
        }
        gaps.append(start...range.upperBound)
        return gaps
    }
}
