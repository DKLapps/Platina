import Foundation
import Testing
import PSNKit
@testable import PlatinaCore

@Suite("Trophy growth")
struct TrophyGrowthTests {
    private let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        return calendar
    }()
    private let now = PSNDate.parse("2026-12-23T12:00:00Z")!

    private var dates: [Date] {
        ["2026-12-23T10:00:00Z", "2026-12-20T10:00:00Z", "2026-07-01T10:00:00Z", "2025-10-05T10:00:00Z"]
            .map { PSNDate.parse($0)! }
    }

    private func points(_ period: TrophyGrowth.Period, total: Int = 4) -> [TrophyGrowth.Point] {
        TrophyGrowth.points(earnedAt: dates, total: total, period: period, now: now, calendar: calendar)
    }

    @Test("Every period ends now, on the total")
    func ends() {
        for period in TrophyGrowth.Period.allCases {
            #expect(points(period).last == .init(date: now, total: 4))
        }
    }

    @Test("A month starts with what was earned before it")
    func month() {
        let points = points(.month)
        #expect(points.count == 31)
        #expect(points.first?.total == 2)
        #expect(points.map(\.total) == points.map(\.total).sorted())
    }

    @Test("A year and half a year")
    func longer() {
        #expect(points(.halfYear).count == 27)
        #expect(points(.halfYear).first?.total == 1)
        #expect(points(.year).count == 13)
        #expect(points(.year).first?.total == 1)
    }

    @Test("All the time starts before the first trophy")
    func all() {
        #expect(points(.all).first?.total == 0)
        #expect(points(.all).first.map { $0.date < dates.last! } == true)
    }

    @Test("Trophies not synced yet stay under the line")
    func unsynced() {
        #expect(points(.all, total: 10).first?.total == 6)
        #expect(points(.all, total: 10).last?.total == 10)
    }

    @Test("No trophies: two points at zero")
    func none() {
        let points = TrophyGrowth.points(earnedAt: [], total: 0, period: .all, now: now, calendar: calendar)
        #expect(points.map(\.total) == [0, 0])
    }
}
