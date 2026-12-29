import Foundation
import Testing
import PSNKit
@testable import PlatinaCore

private let utc: Calendar = {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: "UTC")!
    return calendar
}()

private func date(_ string: String) -> Date {
    PSNDate.parse(string)!
}

private func trophy(_ id: Int, _ game: String, _ type: TrophyType, _ at: String, rate: Double? = nil) -> EarnedTrophy {
    EarnedTrophy(gameId: game, gameName: game, trophyId: id, name: "T\(id)", type: type, earnedAt: date(at), earnedRate: rate, iconURL: nil)
}

@Suite("Year in review")
struct YearInReviewTests {
    private let games = [
        YearReviewGame(id: "A", name: "Astro Bot", playTime: 20 * 3600, firstPlayed: date("2026-03-01T10:00:00Z")),
        YearReviewGame(id: "B", name: "Bloodborne", playTime: 90 * 3600, firstPlayed: date("2024-05-01T10:00:00Z")),
        YearReviewGame(id: "C", name: "Celeste", playTime: 5 * 3600, firstPlayed: date("2026-07-01T10:00:00Z")),
        YearReviewGame(id: "D", name: "Dredge", playTime: 300 * 3600, firstPlayed: date("2023-01-01T10:00:00Z")),
    ]

    private let trophies = [
        trophy(1, "A", .bronze, "2026-03-02T10:00:00Z", rate: 60),
        trophy(2, "A", .gold, "2026-03-03T10:00:00Z", rate: 4.5),
        trophy(3, "A", .platinum, "2026-03-04T10:00:00Z", rate: 9),
        trophy(4, "B", .silver, "2026-08-10T10:00:00Z", rate: 2.1),
        trophy(5, "B", .platinum, "2026-08-20T10:00:00Z", rate: 3),
        trophy(6, "C", .bronze, "2026-08-21T10:00:00Z"),
        trophy(7, "D", .bronze, "2025-12-31T23:00:00Z", rate: 0.5),
    ]

    @Test("Counts only the year's trophies")
    func totals() {
        let review = YearInReviewCalculator.compute(year: 2026, games: games, trophies: trophies, now: date("2026-12-11T12:00:00Z"), calendar: utc)
        #expect(review.year == 2026)
        #expect(review.isInProgress)
        #expect(review.earned == TrophyCounts(bronze: 2, silver: 1, gold: 1, platinum: 2))
        #expect(review.platinums.map(\.trophyId) == [3, 5])
        #expect(review.gameCount == 3)
        #expect(review.rarest?.trophyId == 4)
        #expect(review.activeDays == 6)
        #expect(review.bestStreak == 3)
    }

    @Test("Months, the best month first on a tie")
    func months() {
        let review = YearInReviewCalculator.compute(year: 2026, games: games, trophies: trophies, now: date("2026-12-11T12:00:00Z"), calendar: utc)
        #expect(review.months.count == 12)
        #expect(review.months.first?.month == date("2026-01-01T00:00:00Z"))
        #expect(review.months.last?.isCurrent == true)
        #expect(review.bestMonth?.month == date("2026-03-01T00:00:00Z"))
        #expect(review.bestMonth?.count == 3)
    }

    @Test("Hours of new games and the longest game of the year")
    func time() {
        let review = YearInReviewCalculator.compute(year: 2026, games: games, trophies: trophies, now: date("2026-12-11T12:00:00Z"), calendar: utc)
        #expect(review.newGameCount == 2)
        #expect(review.newGameHours == 25 * 3600)
        // Dredge has more time, but no trophy this year.
        #expect(review.longestGame?.id == "B")
        #expect(review.longestGame?.playTime == TimeInterval(90 * 3600))
    }

    @Test("A past year is over; an empty year is empty")
    func pastAndEmpty() {
        let past = YearInReviewCalculator.compute(year: 2025, games: games, trophies: trophies, now: date("2026-12-11T12:00:00Z"), calendar: utc)
        #expect(!past.isInProgress)
        #expect(past.earned.total == 1)
        #expect(past.months.allSatisfy { !$0.isCurrent })

        let empty = YearInReviewCalculator.compute(year: 2020, games: games, trophies: trophies, now: date("2026-12-11T12:00:00Z"), calendar: utc)
        #expect(empty.isEmpty)
        #expect(empty.bestMonth == nil)
        #expect(empty.rarest == nil)
        #expect(empty.longestGame == nil)
    }

    @Test("Years on offer and the one to open")
    func years() {
        #expect(YearInReviewCalculator.years(trophies: trophies, now: date("2027-02-01T12:00:00Z"), calendar: utc) == [2027, 2026, 2025])
        #expect(YearInReviewCalculator.defaultYear(now: date("2027-01-10T12:00:00Z"), calendar: utc) == 2026)
        #expect(YearInReviewCalculator.defaultYear(now: date("2027-01-16T12:00:00Z"), calendar: utc) == 2027)
        #expect(YearInReviewCalculator.defaultYear(now: date("2026-12-31T12:00:00Z"), calendar: utc) == 2026)
    }

    @Test("The season: December and the first half of January")
    func season() {
        #expect(YearInReviewCalculator.isSeason(now: date("2026-12-01T12:00:00Z"), calendar: utc))
        #expect(YearInReviewCalculator.isSeason(now: date("2027-01-10T12:00:00Z"), calendar: utc))
        #expect(!YearInReviewCalculator.isSeason(now: date("2027-01-16T12:00:00Z"), calendar: utc))
        #expect(!YearInReviewCalculator.isSeason(now: date("2026-11-30T12:00:00Z"), calendar: utc))
    }
}
