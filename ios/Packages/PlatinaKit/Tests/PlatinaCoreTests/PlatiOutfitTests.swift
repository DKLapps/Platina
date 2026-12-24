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

    private func outfit(_ date: Date, platinum: Date? = nil) -> [PlatiOutfit] {
        PlatiOutfit.at(date, lastPlatinum: platinum, calendar: calendar)
    }

    @Test("Nothing on an ordinary day")
    func ordinary() {
        #expect(outfit(date(2026, 12, 24)) == [])
        #expect(outfit(date(2026, 12, 24), platinum: date(2026, 11, 2)) == [])
    }

    @Test("The crown for a day after a platinum")
    func crown() {
        let platinum = date(2026, 12, 23, 23)
        #expect(outfit(platinum, platinum: platinum) == [.crown])
        #expect(outfit(date(2026, 12, 24, 22), platinum: platinum) == [.crown])
        #expect(outfit(date(2026, 12, 25, 0), platinum: platinum) == [])
    }

    @Test("A platinum dated far ahead is not one just earned")
    func aheadOfTheClock() {
        #expect(outfit(date(2026, 12, 24, 12), platinum: date(2026, 12, 24, 12).addingTimeInterval(60)) == [.crown])
        #expect(outfit(date(2026, 12, 24), platinum: date(2026, 12, 25)) == [])
    }

    @Test("The party hat at New Year")
    func newYear() {
        #expect(outfit(date(2026, 12, 30, 23)) == [])
        #expect(outfit(date(2026, 12, 31, 0)) == [.partyHat])
        #expect(outfit(date(2027, 1, 2, 23)) == [.partyHat])
        #expect(outfit(date(2027, 1, 3, 0)) == [])
    }

    @Test("The taqiya for Nauryz")
    func nauryz() {
        #expect(outfit(date(2027, 3, 20, 23)) == [])
        #expect(outfit(date(2027, 3, 21, 0)) == [.taqiya])
        #expect(outfit(date(2027, 3, 23, 23)) == [.taqiya])
        #expect(outfit(date(2027, 3, 24, 0)) == [])
    }

    @Test("The person's platinum comes before the holiday")
    func platinumOnAHoliday() {
        #expect(outfit(date(2027, 1, 1, 18), platinum: date(2027, 1, 1, 15)) == [.crown])
    }

    @Test("The person's choice on an ordinary day; the crown and the holidays take the head only")
    func choice() {
        let ordinary = date(2026, 12, 24)
        func at(_ date: Date, platinum: Date? = nil, _ choice: [PlatiOutfit]) -> Set<PlatiOutfit> {
            Set(PlatiOutfit.at(date, lastPlatinum: platinum, choice: choice, calendar: calendar))
        }
        #expect(at(ordinary, [.beanie, .glasses]) == [.beanie, .glasses])
        #expect(at(ordinary, platinum: ordinary, [.beanie, .glasses]) == [.crown, .glasses])
        #expect(at(date(2027, 1, 1), [.beanie, .scarf]) == [.partyHat, .scarf])
        #expect(at(date(2027, 3, 21), [.scarf]) == [.taqiya, .scarf])
    }

    @Test("The stored choice: one thing for each place, one alone from before 1.4")
    func stored() {
        #expect(PlatiOutfit.decode("") == [])
        #expect(PlatiOutfit.decode("glasses") == [.glasses])
        #expect(PlatiOutfit.decode("glasses,scarf,jetpack") == [.glasses, .scarf])
        #expect(PlatiOutfit.decode("scarf,bowTie") == [.bowTie])
        #expect(PlatiOutfit.decode(PlatiOutfit.encode([.cape, .piggyBank])) == [.cape, .piggyBank])
        #expect(PlatiOutfit.putting(nil, on: .neck, of: [.scarf, .glasses]) == [.glasses])
    }

    @Test("Every place has something to wear, every thing one place")
    func places() {
        let places = PlatiOutfit.Place.allCases.map { PlatiOutfit.things(in: $0) }
        #expect(places.allSatisfy { !$0.isEmpty })
        #expect(places.flatMap { $0 }.count == PlatiOutfit.allCases.count)
    }

    private func earned(
        trophies: Int = 0, platinums: Int = 0, current: Int = 0, best: Int = 0, ultraRare: Bool = false,
        gold: Bool = false, completed: Int = 0
    ) -> PlatiOutfit.Earned {
        .init(trophies: trophies, platinums: platinums, currentStreak: current, bestStreak: best, hasUltraRare: ultraRare,
              hasGold: gold, completed: completed)
    }

    private func open(_ earned: PlatiOutfit.Earned) -> Set<PlatiOutfit> {
        Set(PlatiOutfit.allCases.filter { $0.isOpen(earned) })
    }

    @Test("Four are open from the start, the rest for trophies and platinums")
    func opening() {
        let start: Set<PlatiOutfit> = [.glasses, .headphones, .beanie, .scarf]
        #expect(open(earned()) == start)
        #expect(open(earned(trophies: 99)) == start)
        #expect(open(earned(trophies: 100)) == start.union([.partyHat]))
        #expect(open(earned(trophies: 3, ultraRare: true)) == start.union([.sunglasses]))
        #expect(open(earned(trophies: 7, best: 7)) == start.union([.sleepMask]))
        #expect(open(earned(trophies: 40, platinums: 1)) == start.union([.crown]))
        #expect(open(earned(trophies: 5, gold: true)) == start.union([.bowTie]))
        #expect(open(earned(completed: 1)) == start.union([.topHat]))
        #expect(open(earned(completed: 5)) == start.union([.topHat, .scholarCap]))
        #expect(open(earned(trophies: 500)) == start.union([.partyHat, .piggyBank]))
        #expect(open(earned(best: 30)) == start.union([.sleepMask, .starGlasses]))
        #expect(open(earned(platinums: 10)) == start.union([.crown, .taqiya, .cape]))
        let all = earned(trophies: 900, platinums: 12, best: 31, ultraRare: true, gold: true, completed: 6)
        #expect(open(all) == Set(PlatiOutfit.allCases))
    }

    @Test("How far a closed one is")
    func progress() {
        let earned = earned(trophies: 64, platinums: 2, current: 3, best: 4)
        #expect(PlatiOutfit.partyHat.progress(earned).map { [$0.done, $0.of] } == [64, 100])
        #expect(PlatiOutfit.sleepMask.progress(earned).map { [$0.done, $0.of] } == [3, 7])
        #expect(PlatiOutfit.taqiya.progress(earned).map { [$0.done, $0.of] } == [2, 5])
        #expect(PlatiOutfit.cape.progress(earned).map { [$0.done, $0.of] } == [2, 10])
        #expect(PlatiOutfit.scholarCap.progress(earned).map { [$0.done, $0.of] } == [0, 5])
        #expect(PlatiOutfit.crown.progress(earned) == nil)
        #expect(PlatiOutfit.topHat.progress(earned) == nil)
        #expect(PlatiOutfit.sunglasses.progress(earned) == nil)
        #expect(PlatiOutfit.glasses.progress(earned) == nil)
    }
}
