import Foundation
import DesignSupport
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
        Int((seconds / 3600).rounded(.down)).formatted()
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
/// earned, the game has none or its trophies are still to come.
enum TrophiesLeftText {
    @MainActor
    static func line(_ game: GameRecord) -> String {
        if let left = game.trophiesToPlatinum {
            return String(localized: "path.left.platinum \(left)")
        }
        return String(localized: "path.left \(game.defined.total - game.earned.total)")
    }
}
