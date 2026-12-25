import Foundation
import Testing
@testable import PlatinaCore

@Suite struct OpeningFilterTests {
    /// Which of these openings, each some seconds after the start, count.
    private func counted(_ openings: [(ProductEvent, TimeInterval)]) -> [Bool] {
        let start = Date(timeIntervalSince1970: 1_798_000_000)
        var filter = OpeningFilter()
        var result: [Bool] = []
        for (event, delay) in openings {
            result.append(filter.counts(event, at: start.addingTimeInterval(delay)))
        }
        return result
    }

    @Test func aSecondCopyOfTheSameScreenDoesNotCount() {
        #expect(counted([(.gameOpened(isPS4: false), 0), (.gameOpened(isPS4: false), 0.05)]) == [true, false])
    }

    @Test func theNextOpeningCounts() {
        #expect(counted([(.gameOpened(isPS4: false), 0), (.gameOpened(isPS4: false), 2)]) == [true, true])
    }

    @Test func aTrophyRightAfterItsGameCounts() {
        #expect(counted([(.gameOpened(isPS4: false), 0), (.trophyOpened, 0.05)]) == [true, true])
    }
}
