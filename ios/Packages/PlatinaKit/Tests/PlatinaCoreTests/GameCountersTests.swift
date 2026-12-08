import Foundation
import Testing
@testable import PlatinaCore

private let utc: Calendar = {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: "UTC")!
    return calendar
}()

private func date(_ string: String) -> Date {
    ISO8601DateFormatter().date(from: string)!
}

@Suite("Game counters")
struct GameCountersTests {
    @Test("Whole hours from ten hours, rounded down", arguments: [
        (10 * 3600.0, 10),
        (53 * 3600.0 + 50 * 60, 53),
        (1_284 * 3600.0 + 59 * 60, 1_284),
    ])
    func wholeHours(seconds: TimeInterval, hours: Int) {
        #expect(GameCounters.wholeHours(seconds) == hours)
    }

    @Test("Under ten hours the time keeps its minutes", arguments: [0, 59 * 60.0, 3 * 3600.0 + 20 * 60, 10 * 3600.0 - 1])
    func keepsMinutes(seconds: TimeInterval) {
        #expect(GameCounters.wholeHours(seconds) == nil)
    }

    private let now = date("2026-12-08T15:00:00Z")

    @Test("Today, yesterday, this year, an earlier year")
    func lastPlayed() {
        #expect(GameCounters.lastPlayed(date("2026-12-08T00:10:00Z"), now: now, calendar: utc) == .today)
        #expect(GameCounters.lastPlayed(date("2026-12-07T23:37:00Z"), now: now, calendar: utc) == .yesterday)
        #expect(GameCounters.lastPlayed(date("2026-12-06T23:59:00Z"), now: now, calendar: utc) == .thisYear)
        #expect(GameCounters.lastPlayed(date("2026-01-01T00:00:00Z"), now: now, calendar: utc) == .thisYear)
        #expect(GameCounters.lastPlayed(date("2025-06-27T20:00:00Z"), now: now, calendar: utc) == .year(2025))
    }

    @Test("A date ahead of the clock reads as today")
    func ahead() {
        #expect(GameCounters.lastPlayed(date("2026-12-09T01:00:00Z"), now: now, calendar: utc) == .today)
    }

    @Test("Yesterday across a new year")
    func newYear() {
        let morning = date("2027-01-01T09:00:00Z")
        #expect(GameCounters.lastPlayed(date("2026-12-31T22:00:00Z"), now: morning, calendar: utc) == .yesterday)
        #expect(GameCounters.lastPlayed(date("2026-12-30T22:00:00Z"), now: morning, calendar: utc) == .year(2026))
    }
}
