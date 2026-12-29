import Foundation
import DesignSupport
import DesignComponents
import PSNKit
import PlatinaCore
import PlatinaStore

// The words for the core's values: shelves, orders, plans, durations.

extension GameShelf {
    var title: String {
        switch self {
        case .all: String(localized: "shelf.all")
        case .inProgress: String(localized: "shelf.inProgress")
        case .platinum: String(localized: "shelf.platinum")
        case .completed: String(localized: "shelf.completed")
        case .notStarted: String(localized: "shelf.notStarted")
        case .shelved: String(localized: "shelf.shelved")
        }
    }
}

extension GameSort {
    var title: String {
        switch self {
        case .recent: String(localized: "sort.recent")
        case .progress: String(localized: "sort.progress")
        case .name: String(localized: "sort.name")
        case .playTime: String(localized: "sort.playTime")
        case .quickest: String(localized: "sort.quickest")
        }
    }
}

extension GamePlanStatus {
    var title: String {
        switch self {
        case .none: String(localized: "plan.none")
        case .chasing: String(localized: "plan.chasing")
        case .later: String(localized: "plan.later")
        case .skip: String(localized: "plan.skip")
        }
    }

    var systemImage: String {
        switch self {
        case .none: "circle.dashed"
        case .chasing: "scope"
        case .later: "pause.circle"
        case .skip: "xmark.circle"
        }
    }
}

enum PlayTimeText {
    /// "38 h, 12 min".
    static func duration(_ seconds: TimeInterval) -> String {
        Formatting.elapsedTime(seconds)
    }

    /// Whole hours, for a counter.
    static func hours(_ seconds: TimeInterval) -> String {
        wholeHours(seconds).formatted()
    }

    static func wholeHours(_ seconds: TimeInterval) -> Int {
        Int((seconds / 3600).rounded(.down))
    }

    /// A game's time on its counter: "53 h" from ten hours, "3 h 20 min" under them.
    static func counter(_ seconds: TimeInterval) -> String {
        guard let hours = GameCounters.wholeHours(seconds) else { return duration(seconds) }
        return String(localized: "game.stat.hours \(hours)")
    }
}

enum PlatinumPaceText {
    /// "38 h, faster than the guide (40-50 h)"; "38 h" without a guide.
    static func line(_ pace: PlatinumPace) -> String {
        let time = PlayTimeText.counter(pace.playTime)
        guard let estimate = pace.estimate, let verdict = pace.verdict else { return time }
        let guide = estimate.isSingle
            ? String(localized: "game.stat.hours \(estimate.low)")
            : String(localized: "profile.platinums.estimate \(estimate.low) \(estimate.high)")
        return switch verdict {
        case .faster: String(localized: "profile.platinums.faster \(time) \(guide)")
        case .onPace: String(localized: "profile.platinums.onPace \(time) \(guide)")
        case .slower: String(localized: "profile.platinums.slower \(time) \(guide)")
        }
    }
}

enum DayText {
    /// "Monday, 28 December"; the year too where it is not this one.
    static func title(_ day: Date) -> String {
        let format = Date.FormatStyle.dateTime.weekday(.wide).day().month(.wide)
        return capitalized(day.formatted(isThisYear(day) ? format : format.year()))
    }

    /// "19 December"; the year too where it is not this one.
    static func short(_ day: Date) -> String {
        let format = Date.FormatStyle.dateTime.day().month(.wide)
        return day.formatted(isThisYear(day) ? format : format.year())
    }

    /// "December 2026".
    static func month(_ month: Date) -> String {
        capitalized(month.formatted(.dateTime.month(.wide).year()))
    }

    private static func isThisYear(_ day: Date) -> Bool {
        Calendar.current.isDate(day, equalTo: .now, toGranularity: .year)
    }

    /// Russian writes days and months small, and a title begins with a capital.
    private static func capitalized(_ text: String) -> String {
        text.prefix(1).uppercased() + text.dropFirst()
    }
}

enum LastPlayedText {
    /// When a game was last played, on its counter: "Today", "Yesterday", "27 June", "2024".
    static func counter(_ date: Date) -> String {
        switch GameCounters.lastPlayed(date) {
        case .today: String(localized: "game.lastPlayed.today")
        case .yesterday: String(localized: "game.lastPlayed.yesterday")
        case .thisYear: date.formatted(.dateTime.day().month(.wide))
        case .year(let year): String(year)
        }
    }
}

/// What is left in a game, in words: the way to the platinum, or the trophies left once it is
/// earned, the game has none or its trophies are still to come. Reads no trophies of the game, so
/// every row of the library can say it (`GameRecord.trophiesToPlatinum`).
enum TrophiesLeftText {
    @MainActor
    static func line(_ game: GameRecord) -> String {
        if let left = game.trophiesToPlatinum {
            return String(localized: "path.left.platinum \(left)")
        }
        return String(localized: "path.left \(game.defined.total - game.earned.total)")
    }

    /// The same for a game's row, where a finished game says what it ended with.
    @MainActor
    static func row(_ game: GameRecord) -> MetaItem {
        if game.isPlatinumEarned {
            return .label(String(localized: "shelf.platinum"), systemImage: TrophyType.platinum.systemImage)
        }
        return .text(game.isCompleted ? PercentText.whole(100) : line(game))
    }
}

/// The word under a counter, by its number: "3 платины", "141 трофей", "204 часа". The number itself
/// stands over it (`StatsStrip`).
enum CounterLabel {
    static func platinums(_ count: Int) -> String { String(localized: "count.platinums \(count)") }
    static func trophies(_ count: Int) -> String { String(localized: "count.trophies \(count)") }
    static func hours(_ count: Int) -> String { String(localized: "count.hours \(count)") }
    static func hoursInGames(_ count: Int) -> String { String(localized: "count.hoursInGames \(count)") }
    static func trophyDaysAYear(_ count: Int) -> String { String(localized: "count.trophyDaysAYear \(count)") }
    static func completed(_ count: Int) -> String { String(localized: "count.completed \(count)") }
    static func friends(_ count: Int) -> String { String(localized: "count.friends \(count)") }
    static func games(_ count: Int) -> String { String(localized: "count.games \(count)") }
    static func launches(_ count: Int) -> String { String(localized: "count.launches \(count)") }
    static func playthroughs(_ count: Int) -> String { String(localized: "count.playthroughs \(count)") }
    static func missable(_ count: Int) -> String { String(localized: "count.missable \(count)") }
    static func chapters(_ count: Int) -> String { String(localized: "count.chapters \(count)") }
    static func trophyDays(_ count: Int) -> String { String(localized: "count.trophyDays \(count)") }
    static func daysInARow(_ count: Int) -> String { String(localized: "count.daysInARow \(count)") }
}
