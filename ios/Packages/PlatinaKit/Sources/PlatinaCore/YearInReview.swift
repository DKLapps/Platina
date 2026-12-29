import Foundation
import PSNKit

/// A game as the year in review needs it: its time and when it was first played.
public struct YearReviewGame: Sendable, Hashable {
    public let id: String
    public let name: String
    /// All the time in the game on PSN, every year together.
    public let playTime: TimeInterval?
    public let firstPlayed: Date?
    public let iconURL: URL?

    public init(id: String, name: String, playTime: TimeInterval?, firstPlayed: Date?, iconURL: URL? = nil) {
        self.id = id
        self.name = name
        self.playTime = playTime
        self.firstPlayed = firstPlayed
        self.iconURL = iconURL
    }
}

/// One year of trophies (docs/domains/screens.md §3.7, "Итоги года"): what was earned, the
/// platinums, the rarest trophy, the best month, the longest game, the hours in new games.
///
/// PSN counts time per game, not per year. So the hours are those of the games first played in
/// the year (all of their time is the year's, give or take what follows in January), and the
/// longest game is the year's game with the most time in all.
public struct YearInReview: Sendable, Equatable {
    public struct LongestGame: Sendable, Equatable, Identifiable {
        public let id: String
        public let name: String
        public let playTime: TimeInterval
        public let iconURL: URL?
    }

    public let year: Int
    /// The year is not over yet.
    public let isInProgress: Bool
    public let earned: TrophyCounts
    /// The year's platinums, the first earned first.
    public let platinums: [EarnedTrophy]
    /// Games with a trophy earned in the year.
    public let gameCount: Int
    /// Games first played in the year, and their time.
    public let newGameCount: Int
    public let newGameHours: TimeInterval
    public let rarest: EarnedTrophy?
    /// The year's twelve months, January first (the months still to come count zero).
    public let months: [MonthCount]
    /// The month with the most trophies (the earlier one on a tie); `nil` in a year with none.
    public let bestMonth: MonthCount?
    public let longestGame: LongestGame?
    /// Days with at least one trophy, and the most of them in a row.
    public let activeDays: Int
    public let bestStreak: Int

    /// Nothing earned that year.
    public var isEmpty: Bool { earned.total == 0 }
}

public enum YearInReviewCalculator {
    /// The years with a trophy, the latest first. The current year is always there.
    public static func years(trophies: [EarnedTrophy], now: Date = Date(), calendar: Calendar = .current) -> [Int] {
        var years = Set(trophies.map { calendar.component(.year, from: $0.earnedAt) })
        years.insert(calendar.component(.year, from: now))
        return years.sorted(by: >)
    }

    /// The year to open with: the last one until the middle of January, when the new one has
    /// little to show, then the current one.
    public static func defaultYear(now: Date = Date(), calendar: Calendar = .current) -> Int {
        let year = calendar.component(.year, from: now)
        let month = calendar.component(.month, from: now)
        let day = calendar.component(.day, from: now)
        return month == 1 && day <= 15 ? year - 1 : year
    }

    /// The weeks the year in review is news: December and until the middle of January. The profile
    /// shows it then; the rest of the year it is among the statistics.
    public static func isSeason(now: Date = Date(), calendar: Calendar = .current) -> Bool {
        calendar.component(.month, from: now) == 12
            || defaultYear(now: now, calendar: calendar) < calendar.component(.year, from: now)
    }

    public static func compute(
        year: Int,
        games: [YearReviewGame],
        trophies: [EarnedTrophy],
        now: Date = Date(),
        calendar: Calendar = .current
    ) -> YearInReview {
        let inYear = trophies.filter { calendar.component(.year, from: $0.earnedAt) == year }

        var earned = TrophyCounts()
        var monthCounts: [Int: Int] = [:]
        var days = Set<Date>()
        for trophy in inYear {
            switch trophy.type {
            case .bronze: earned.bronze += 1
            case .silver: earned.silver += 1
            case .gold: earned.gold += 1
            case .platinum: earned.platinum += 1
            }
            monthCounts[calendar.component(.month, from: trophy.earnedAt), default: 0] += 1
            days.insert(calendar.startOfDay(for: trophy.earnedAt))
        }

        let currentYear = calendar.component(.year, from: now)
        let currentMonth = calendar.component(.month, from: now)
        let months: [MonthCount] = (1...12).compactMap { month in
            guard let start = calendar.date(from: DateComponents(year: year, month: month, day: 1)) else { return nil }
            return MonthCount(month: start, count: monthCounts[month] ?? 0, isCurrent: year == currentYear && month == currentMonth)
        }
        let bestMonth = months.reduce(nil as MonthCount?) { best, month in
            month.count > (best?.count ?? 0) ? month : best
        }

        let yearGameIds = Set(inYear.map(\.gameId))
        let byId = Dictionary(games.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let longest = yearGameIds
            .compactMap { byId[$0] }
            .filter { ($0.playTime ?? 0) > 0 }
            .max { ($0.playTime ?? 0, $1.name) < ($1.playTime ?? 0, $0.name) }
        let newGames = games.filter { game in
            game.firstPlayed.map { calendar.component(.year, from: $0) == year } ?? false
        }

        return YearInReview(
            year: year,
            isInProgress: year >= currentYear,
            earned: earned,
            platinums: inYear.filter { $0.type == .platinum }.sorted { $0.earnedAt < $1.earnedAt },
            gameCount: yearGameIds.count,
            newGameCount: newGames.count,
            newGameHours: newGames.reduce(0) { $0 + ($1.playTime ?? 0) },
            rarest: inYear
                .filter { $0.earnedRate != nil }
                .min { ($0.earnedRate ?? 100, $0.earnedAt) < ($1.earnedRate ?? 100, $1.earnedAt) },
            months: months,
            bestMonth: bestMonth,
            longestGame: longest.map {
                YearInReview.LongestGame(id: $0.id, name: $0.name, playTime: $0.playTime ?? 0, iconURL: $0.iconURL)
            },
            activeDays: days.count,
            bestStreak: StatsCalculator.streaks(days: days, now: now, calendar: calendar).best
        )
    }
}
