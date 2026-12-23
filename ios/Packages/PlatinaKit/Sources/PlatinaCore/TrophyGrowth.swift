import Foundation

/// How the trophies added up over a period: the profile's line (docs/domains/screens.md §3.7).
public enum TrophyGrowth {
    public enum Period: String, CaseIterable, Hashable, Sendable {
        case month, halfYear, year, all
    }

    /// The trophies a person had at a moment.
    public struct Point: Sendable, Hashable {
        public let date: Date
        public let total: Int
    }

    /// The period's points, oldest first, the last one now: a day apart in a month, a week in half
    /// a year, a month in a year and in all the time (from before the first trophy).
    ///
    /// - Parameter total: the trophies earned by now, as PSN counts them. The line goes back from
    ///   it, so it ends on the number the profile shows even while some trophies are not synced.
    public static func points(
        earnedAt dates: [Date],
        total: Int,
        period: Period,
        now: Date = Date(),
        calendar: Calendar = .current
    ) -> [Point] {
        let moments = moments(period: period, first: dates.min(), now: now, calendar: calendar)
        let sorted = dates.sorted(by: >)
        var later = 0
        var points: [Point] = []
        // Back from now: each moment has the trophies of the one after it, less those earned between.
        for moment in moments {
            while later < sorted.count, sorted[later] > moment { later += 1 }
            points.append(Point(date: moment, total: max(0, total - later)))
        }
        return points.reversed()
    }

    /// The moments of the points, now first.
    private static func moments(period: Period, first: Date?, now: Date, calendar: Calendar) -> [Date] {
        func back(_ unit: Calendar.Component, _ count: Int) -> Date? {
            calendar.date(byAdding: unit, value: -count, to: now)
        }
        switch period {
        case .month: return (0...30).compactMap { back(.day, $0) }
        case .halfYear: return (0...26).compactMap { back(.day, $0 * 7) }
        case .year: return (0...12).compactMap { back(.month, $0) }
        case .all:
            var moments = [now]
            // PSN's trophies began in 2008: the limit only guards against a broken date.
            for month in 1...600 {
                guard let moment = back(.month, month) else { break }
                moments.append(moment)
                if moment < (first ?? now) { break }
            }
            return moments
        }
    }
}
