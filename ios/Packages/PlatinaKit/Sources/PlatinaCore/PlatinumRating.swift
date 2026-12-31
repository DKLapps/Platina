import Foundation

/// How hard a platinum was for someone who has it, 1 to 5.
public enum PlatinumDifficulty: Int, CaseIterable, Sendable, Identifiable {
    case easy = 1, mild, medium, hard, brutal

    public var id: Int { rawValue }

    /// The level an average falls on: 3.6 is hard.
    public init(average: Double) {
        self = Self(rawValue: min(max(Int(average.rounded()), 1), 5)) ?? .medium
    }
}

/// What the players who have the platinum say of it (docs/assistant.md §11).
public struct PlatinumRatingSummary: Equatable, Sendable {
    public struct Hours: Equatable, Sendable {
        public let median: Double
        /// The middle half of the players: from a quarter to three quarters.
        public let low: Double
        public let high: Double

        public init(median: Double, low: Double, high: Double) {
            self.median = median
            self.low = low
            self.high = high
        }
    }

    /// Votes a game needs before its average shows: the server's number.
    public static let minVotes = 5

    public let count: Int
    /// Nil while there are few votes.
    public let average: Double?
    /// Votes for each level, 1 to 5; empty while there are few.
    public let levels: [Int]
    public let hours: Hours?

    public init(count: Int, average: Double? = nil, levels: [Int] = [], hours: Hours? = nil) {
        self.count = count
        self.average = average
        self.levels = levels
        self.hours = hours
    }

    /// Votes missing for an average.
    public var votesNeeded: Int { max(0, Self.minVotes - count) }

    /// The others' average, the person's own vote taken out.
    public func average(without own: PlatinumDifficulty?) -> Double? {
        guard let average else { return nil }
        guard let own, count > 1 else { return average }
        return min(max((average * Double(count) - Double(own.rawValue)) / Double(count - 1), 1), 5)
    }
}

/// The hours a platinum took.
public enum PlatinumHours {
    public static let range: ClosedRange<Double> = 1...5000

    /// The game's time on PlayStation as the hours to its platinum; nil where it says
    /// something else. PSN counts all the time in a game, so a game played on after the platinum
    /// does not count, nor one PSN has not counted the platinum's own session of yet, nor a time under
    /// an hour (a list earned with a save from elsewhere).
    public static func hours(playTime: TimeInterval?, lastPlayed: Date?, platinumAt: Date?) -> Double? {
        guard let playTime, let lastPlayed, let platinumAt,
              (0...24 * 3600).contains(lastPlayed.timeIntervalSince(platinumAt)) else { return nil }
        // Whole hours, as the shelf and the game's page count them.
        let hours = (playTime / 3600).rounded(.down)
        return range.contains(hours) ? hours : nil
    }

    /// One step of the correction: an hour under fifty, five above.
    public static func step(from hours: Double, up: Bool) -> Double {
        let step: Double = up ? (hours < 50 ? 1 : 5) : (hours <= 50 ? 1 : 5)
        return min(max(hours + (up ? step : -step), range.lowerBound), range.upperBound)
    }
}

/// The old platinums rated in a row: ten at a time, the rarest first.
public enum PlatinumRatingDeck {
    public static let size = 10

    public struct Candidate: Equatable, Sendable, Identifiable {
        public let id: String
        public let name: String
        /// Share of the game's players who have the platinum, %.
        public let rate: Double?
        public let earnedAt: Date

        public init(id: String, name: String, rate: Double?, earnedAt: Date) {
            self.id = id
            self.name = name
            self.rate = rate
            self.earnedAt = earnedAt
        }
    }

    /// The next ones to rate, without those already answered.
    public static func next(_ candidates: [Candidate], answered: Set<String>, limit: Int = size) -> [Candidate] {
        Array(
            candidates
                .filter { !answered.contains($0.id) }
                .sorted { lhs, rhs in
                    let left = lhs.rate ?? 100, right = rhs.rate ?? 100
                    if left != right { return left < right }
                    return lhs.earnedAt > rhs.earnedAt
                }
                .prefix(limit)
        )
    }
}
