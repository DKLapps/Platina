import Foundation
import Testing
import PSNKit
@testable import PlatinaCore

@Suite("Journal days")
struct JournalDaysTests {
    private let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        return calendar
    }()

    private func date(_ text: String) -> Date { PSNDate.parse("\(text):00Z")! }

    private func session(
        _ id: String, _ gameId: String = "A", from: String, to: String, trophies: [Int] = [], note: String = ""
    ) -> JournalDays.Session {
        let (start, end) = (date(from), date(to))
        return .init(
            id: id, gameId: gameId, gameName: "Game \(gameId)", startedAt: start, endedAt: end,
            seconds: end.timeIntervalSince(start), trophyIds: trophies, note: note
        )
    }

    private func trophy(_ id: Int, _ gameId: String = "A", at: String, _ type: TrophyType = .bronze) -> EarnedTrophy {
        EarnedTrophy(
            gameId: gameId, gameName: "Game \(gameId)", trophyId: id, name: "T\(id)", type: type,
            earnedAt: date(at), earnedRate: nil, iconURL: nil
        )
    }

    private func days(_ sessions: [JournalDays.Session], _ trophies: [EarnedTrophy] = []) -> [JournalDay] {
        JournalDays.make(sessions: sessions, trophies: trophies, calendar: calendar)
    }

    @Test("Two sessions of a day are one line, with the last note")
    func merges() {
        let days = days([
            session("2", from: "2026-12-28T20:00", to: "2026-12-28T21:00", note: "At the port"),
            session("1", from: "2026-12-28T10:00", to: "2026-12-28T10:30", note: "Start"),
        ])
        #expect(days.count == 1)
        #expect(days.first?.sessions.map(\.id) == ["1", "2"])
        #expect(days.first?.seconds == 5400)
        #expect(days.first?.note == "At the port")
    }

    @Test("Two games of a day are two lines, the last played first")
    func games() {
        let days = days([
            session("1", "A", from: "2026-12-28T10:00", to: "2026-12-28T11:00"),
            session("2", "B", from: "2026-12-28T12:00", to: "2026-12-28T13:00"),
        ])
        #expect(days.map(\.gameId) == ["B", "A"])
    }

    @Test("A trophy past midnight stays with its session")
    func midnight() {
        let days = days(
            [session("1", from: "2026-12-28T22:00", to: "2026-12-29T01:00", trophies: [7])],
            [trophy(7, at: "2026-12-29T00:30"), trophy(8, at: "2026-12-29T19:00")]
        )
        #expect(days.map(\.day) == [date("2026-12-29T00:00"), date("2026-12-28T00:00")])
        #expect(days.map { $0.trophies.map(\.trophyId) } == [[8], [7]])
    }

    @Test("A trophy from before the session's day keeps its own")
    func earlier() {
        let days = days(
            [session("psn-1", from: "2026-12-25T13:00", to: "2026-12-25T23:00", trophies: [1, 2])],
            [trophy(1, at: "2026-12-21T20:00"), trophy(2, at: "2026-12-25T22:00")]
        )
        #expect(days.map(\.day) == [date("2026-12-25T00:00"), date("2026-12-21T00:00")])
        #expect(days.map { $0.trophies.map(\.trophyId) } == [[2], [1]])
    }

    @Test("A day with trophies only has no time and no note")
    func trophiesOnly() {
        let day = days([], [trophy(2, at: "2025-03-01T12:00", .gold), trophy(1, at: "2025-03-01T10:00")]).first
        #expect(day?.trophies.map(\.trophyId) == [1, 2])
        #expect(day?.cups() == [.gold, .bronze])
        #expect(day?.seconds == 0)
        #expect(day?.note == nil)
    }

    @Test("Months follow the days")
    func months() {
        let months = JournalDays.months(
            days([], [
                trophy(1, at: "2026-12-03T10:00"), trophy(2, at: "2026-12-01T10:00"), trophy(3, at: "2026-10-05T10:00"),
            ]),
            calendar: calendar
        )
        #expect(months.map(\.id) == [date("2026-12-01T00:00"), date("2026-10-01T00:00")])
        #expect(months.map(\.days.count) == [2, 1])
    }

    @Test("Platinums by year, the latest first")
    func platinumYears() {
        let years = PlatinumYear.make([
            trophy(1, "A", at: "2026-10-16T10:00", .platinum), trophy(1, "B", at: "2026-09-05T10:00", .platinum),
            trophy(1, "C", at: "2025-08-12T10:00", .platinum),
        ], calendar: calendar)
        #expect(years.map(\.id) == [2026, 2025])
        #expect(years.first?.platinums.map(\.gameId) == ["A", "B"])
    }
}
