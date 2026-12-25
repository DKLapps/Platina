import Foundation
import Testing
@testable import PlatinaCore

@Suite struct OpeningFilterTests {
    private let start = Date(timeIntervalSince1970: 1_798_000_000)

    @Test func aSecondCopyOfTheSameScreenDoesNotCount() {
        var filter = OpeningFilter()
        #expect(filter.counts(.gameOpened(isPS4: false), at: start))
        #expect(!filter.counts(.gameOpened(isPS4: false), at: start.addingTimeInterval(0.05)))
    }

    @Test func theNextOpeningCounts() {
        var filter = OpeningFilter()
        #expect(filter.counts(.gameOpened(isPS4: false), at: start))
        #expect(filter.counts(.gameOpened(isPS4: false), at: start.addingTimeInterval(2)))
    }

    @Test func aTrophyRightAfterItsGameCounts() {
        var filter = OpeningFilter()
        #expect(filter.counts(.gameOpened(isPS4: false), at: start))
        #expect(filter.counts(.trophyOpened, at: start.addingTimeInterval(0.05)))
    }
}
