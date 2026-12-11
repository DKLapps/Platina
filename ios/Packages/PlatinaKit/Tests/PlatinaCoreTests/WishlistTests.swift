import Foundation
import Testing
@testable import PlatinaCore

@Suite("Want the platinum")
struct WishlistTests {
    private func item(_ id: String, added: TimeInterval, difficulty: Double? = nil, hoursMin: Double? = nil, average: Double? = nil) -> WishlistItem {
        WishlistItem(
            id: id,
            name: id,
            addedAt: Date(timeIntervalSince1970: added),
            estimate: PlatinumEstimate(difficulty: difficulty, hoursMin: hoursMin, hoursMax: nil, averageHours: average)
        )
    }

    @Test("Latest added first")
    func added() {
        let items = [item("a", added: 1), item("b", added: 3), item("c", added: 2)]
        #expect(items.sorted(by: .added).map(\.id) == ["b", "c", "a"])
    }

    @Test("Fastest: the guide's hours, else the players' average; unknown last")
    func fastest() {
        let items = [
            item("long", added: 1, hoursMin: 40),
            item("unknown", added: 5),
            item("short", added: 2, average: 8),
            item("mid", added: 3, hoursMin: 15, average: 4),
        ]
        #expect(items.sorted(by: .fastest).map(\.id) == ["short", "mid", "long", "unknown"])
    }

    @Test("Easiest: difficulty, ties by the latest added")
    func easiest() {
        let items = [
            item("hard", added: 1, difficulty: 8),
            item("easyOld", added: 1, difficulty: 2),
            item("easyNew", added: 4, difficulty: 2),
            item("unknown", added: 9),
        ]
        #expect(items.sorted(by: .easiest).map(\.id) == ["easyNew", "easyOld", "hard", "unknown"])
    }

    @Test("Hours as text")
    func hoursText() {
        #expect(PlatinumEstimate(difficulty: nil, hoursMin: 10, hoursMax: 15, averageHours: nil).hoursText == "10–15")
        #expect(PlatinumEstimate(difficulty: nil, hoursMin: 10, hoursMax: nil, averageHours: nil).hoursText == "10+")
        #expect(PlatinumEstimate(difficulty: nil, hoursMin: nil, hoursMax: 15, averageHours: nil).hoursText == "≤15")
        #expect(PlatinumEstimate(difficulty: nil, hoursMin: nil, hoursMax: nil, averageHours: 13.6).hoursText == "≈14")
        #expect(PlatinumEstimate(difficulty: nil, hoursMin: nil, hoursMax: nil, averageHours: nil).hoursText == nil)
        #expect(PlatinumEstimate(difficulty: nil, hoursMin: nil, hoursMax: nil, averageHours: nil).isEmpty)
    }
}
