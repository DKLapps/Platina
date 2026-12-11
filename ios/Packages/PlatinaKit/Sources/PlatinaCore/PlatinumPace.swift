import Foundation

/// How long a platinum took against what its guide promised (docs/domains/screens.md §3.7):
/// "38 h, faster than the guide (40-50 h)" on the profile's platinum shelf.
///
/// The time is the game's whole time on PSN, so play after the platinum counts too.
public struct PlatinumPace: Sendable, Equatable {
    public enum Verdict: Sendable, Equatable {
        case faster
        case onPace
        case slower
    }

    /// The guide's estimate in whole hours: a range, or one number when the guide gives one.
    public struct Estimate: Sendable, Equatable {
        public let low: Int
        public let high: Int

        public var isSingle: Bool { low == high }

        public init(low: Int, high: Int) {
            self.low = min(low, high)
            self.high = max(low, high)
        }
    }

    public let playTime: TimeInterval
    public let estimate: Estimate?

    /// A tenth of the estimate either side still counts as on pace: the guides round their hours.
    public static let tolerance = 0.1

    public var verdict: Verdict? {
        guard let estimate else { return nil }
        let hours = playTime / 3600
        if hours < Double(estimate.low) * (1 - Self.tolerance) { return .faster }
        if hours > Double(estimate.high) * (1 + Self.tolerance) { return .slower }
        return .onPace
    }

    /// The pace of a platinum, or nil without the game's time. The estimate is the guide's range
    /// (`hoursMin`-`hoursMax`, either alone if the other is missing), else Stratege's average.
    public static func make(
        playTime: TimeInterval?,
        guideMin: Double?,
        guideMax: Double?,
        averageHours: Double? = nil
    ) -> PlatinumPace? {
        guard let playTime, playTime > 0 else { return nil }
        return PlatinumPace(playTime: playTime, estimate: estimate(min: guideMin, max: guideMax, average: averageHours))
    }

    static func estimate(min: Double?, max: Double?, average: Double?) -> Estimate? {
        func hours(_ value: Double?) -> Int? {
            guard let value, value > 0 else { return nil }
            return Swift.max(1, Int(value.rounded()))
        }
        switch (hours(min), hours(max)) {
        case let (low?, high?): return Estimate(low: low, high: high)
        case let (low?, nil): return Estimate(low: low, high: low)
        case let (nil, high?): return Estimate(low: high, high: high)
        case (nil, nil): return hours(average).map { Estimate(low: $0, high: $0) }
        }
    }
}
