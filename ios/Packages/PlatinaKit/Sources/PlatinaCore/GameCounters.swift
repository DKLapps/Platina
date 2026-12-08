import Foundation

/// How a game's counters on its screen say time and when it was played: short enough for a column
/// of the strip, so every number keeps its size ("53 h 50 min" and "Yesterday, 23:37" did not fit).
public enum GameCounters {
    /// From this much time a counter shows whole hours ("53 h"): minutes beside them are noise.
    public static let wholeHoursFrom: TimeInterval = 10 * 3600

    /// The whole hours to show (rounded down, as the profile's hours), or nil under
    /// `wholeHoursFrom`, where the time keeps its minutes ("3 h 20 min").
    public static func wholeHours(_ seconds: TimeInterval) -> Int? {
        seconds >= wholeHoursFrom ? Int((seconds / 3600).rounded(.down)) : nil
    }

    /// When a game was last played, as its counter says it.
    public enum LastPlayed: Equatable, Sendable {
        /// Today (or a date ahead of the phone's clock).
        case today
        case yesterday
        /// Earlier this year: the day and the month.
        case thisYear
        /// An earlier year: the year alone.
        case year(Int)
    }

    public static func lastPlayed(_ date: Date, now: Date = .now, calendar: Calendar = .current) -> LastPlayed {
        if date >= now || calendar.isDate(date, inSameDayAs: now) { return .today }
        if let yesterday = calendar.date(byAdding: .day, value: -1, to: now),
           calendar.isDate(date, inSameDayAs: yesterday) {
            return .yesterday
        }
        if calendar.isDate(date, equalTo: now, toGranularity: .year) { return .thisYear }
        return .year(calendar.component(.year, from: date))
    }
}
