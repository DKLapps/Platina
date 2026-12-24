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

    @Test("The person's choice on an ordinary day, under the crown and the holidays")
    func choice() {
        let ordinary = date(2026, 12, 24)
        #expect(PlatiOutfit.at(ordinary, lastPlatinum: nil, choice: .glasses, calendar: calendar) == .glasses)
        #expect(PlatiOutfit.at(ordinary, lastPlatinum: ordinary, choice: .glasses, calendar: calendar) == .crown)
        #expect(PlatiOutfit.at(date(2027, 1, 1), lastPlatinum: nil, choice: .glasses, calendar: calendar) == .partyHat)
    }

    private func earned(
        trophies: Int = 0, platinums: Int = 0, current: Int = 0, best: Int = 0, ultraRare: Bool = false
    ) -> PlatiOutfit.Earned {
        .init(trophies: trophies, platinums: platinums, currentStreak: current, bestStreak: best, hasUltraRare: ultraRare)
    }

    private func open(_ earned: PlatiOutfit.Earned) -> Set<PlatiOutfit> {
        Set(PlatiOutfit.allCases.filter { $0.isOpen(earned) })
    }

    @Test("Three are open from the start, the rest for trophies and platinums")
    func opening() {
        let start: Set<PlatiOutfit> = [.glasses, .headphones, .beanie]
        #expect(open(earned()) == start)
        #expect(open(earned(trophies: 99)) == start)
        #expect(open(earned(trophies: 100)) == start.union([.partyHat]))
        #expect(open(earned(trophies: 3, ultraRare: true)) == start.union([.sunglasses]))
        #expect(open(earned(trophies: 7, best: 7)) == start.union([.sleepMask]))
        #expect(open(earned(trophies: 40, platinums: 1)) == start.union([.crown]))
        #expect(open(earned(trophies: 400, platinums: 5, best: 9, ultraRare: true)) == Set(PlatiOutfit.allCases))
    }

    @Test("How far a closed one is")
    func progress() {
        let earned = earned(trophies: 64, platinums: 2, current: 3, best: 4)
        #expect(PlatiOutfit.partyHat.progress(earned).map { [$0.done, $0.of] } == [64, 100])
        #expect(PlatiOutfit.sleepMask.progress(earned).map { [$0.done, $0.of] } == [3, 7])
        #expect(PlatiOutfit.taqiya.progress(earned).map { [$0.done, $0.of] } == [2, 5])
        #expect(PlatiOutfit.crown.progress(earned) == nil)
        #expect(PlatiOutfit.sunglasses.progress(earned) == nil)
        #expect(PlatiOutfit.glasses.progress(earned) == nil)
    }
}
