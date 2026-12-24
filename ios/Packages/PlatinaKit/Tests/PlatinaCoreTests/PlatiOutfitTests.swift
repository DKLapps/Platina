import Foundation
import Testing
@testable import PlatinaCore

@Suite("Plati's outfit")
struct PlatiOutfitTests {
    private let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Asia/Almaty")!
        return calendar
    }()

    private func date(_ year: Int, _ month: Int, _ day: Int, _ hour: Int = 12) -> Date {
        calendar.date(from: DateComponents(year: year, month: month, day: day, hour: hour))!
    }

    private func outfit(_ date: Date, platinum: Date? = nil) -> PlatiOutfit? {
        PlatiOutfit.at(date, lastPlatinum: platinum, calendar: calendar)
    }

    @Test("Nothing on an ordinary day")
    func ordinary() {
        #expect(outfit(date(2026, 12, 24)) == nil)
        #expect(outfit(date(2026, 12, 24), platinum: date(2026, 11, 2)) == nil)
    }

    @Test("The crown for a day after a platinum")
    func crown() {
        let platinum = date(2026, 12, 23, 23)
        #expect(outfit(platinum, platinum: platinum) == .crown)
        #expect(outfit(date(2026, 12, 24, 22), platinum: platinum) == .crown)
        #expect(outfit(date(2026, 12, 25, 0), platinum: platinum) == nil)
    }

    @Test("A platinum dated far ahead is not one just earned")
    func aheadOfTheClock() {
        #expect(outfit(date(2026, 12, 24, 12), platinum: date(2026, 12, 24, 12).addingTimeInterval(60)) == .crown)
        #expect(outfit(date(2026, 12, 24), platinum: date(2026, 12, 25)) == nil)
    }

    @Test("The party hat at New Year")
    func newYear() {
        #expect(outfit(date(2026, 12, 30, 23)) == nil)
        #expect(outfit(date(2026, 12, 31, 0)) == .partyHat)
        #expect(outfit(date(2027, 1, 2, 23)) == .partyHat)
        #expect(outfit(date(2027, 1, 3, 0)) == nil)
    }

    @Test("The taqiya for Nauryz")
    func nauryz() {
        #expect(outfit(date(2027, 3, 20, 23)) == nil)
        #expect(outfit(date(2027, 3, 21, 0)) == .taqiya)
        #expect(outfit(date(2027, 3, 23, 23)) == .taqiya)
        #expect(outfit(date(2027, 3, 24, 0)) == nil)
    }

    @Test("The person's platinum comes before the holiday")
    func platinumOnAHoliday() {
        #expect(outfit(date(2027, 1, 1, 18), platinum: date(2027, 1, 1, 15)) == .crown)
    }
}
