import Foundation
import Testing
@testable import PlatinaCore

private let hour: TimeInterval = 3600

@Suite("Platinum pace")
struct PlatinumPaceTests {
    @Test("No time, no pace")
    func noTime() {
        #expect(PlatinumPace.make(playTime: nil, guideMin: 40, guideMax: 50) == nil)
        #expect(PlatinumPace.make(playTime: 0, guideMin: 40, guideMax: 50) == nil)
    }

    @Test("Time without a guide has no verdict")
    func noGuide() {
        let pace = PlatinumPace.make(playTime: 38 * hour, guideMin: nil, guideMax: nil)
        #expect(pace?.estimate == nil)
        #expect(pace?.verdict == nil)
    }

    @Test("Against a range")
    func range() {
        #expect(PlatinumPace.make(playTime: 30 * hour, guideMin: 40, guideMax: 50)?.verdict == .faster)
        #expect(PlatinumPace.make(playTime: 37 * hour, guideMin: 40, guideMax: 50)?.verdict == .onPace)
        #expect(PlatinumPace.make(playTime: 45 * hour, guideMin: 40, guideMax: 50)?.verdict == .onPace)
        #expect(PlatinumPace.make(playTime: 54 * hour, guideMin: 40, guideMax: 50)?.verdict == .onPace)
        #expect(PlatinumPace.make(playTime: 56 * hour, guideMin: 40, guideMax: 50)?.verdict == .slower)
    }

    @Test("One end of the range, or Stratege's average")
    func single() {
        #expect(PlatinumPace.make(playTime: hour, guideMin: 20, guideMax: nil)?.estimate == .init(low: 20, high: 20))
        #expect(PlatinumPace.make(playTime: hour, guideMin: nil, guideMax: 15)?.estimate == .init(low: 15, high: 15))
        let average = PlatinumPace.make(playTime: 80 * hour, guideMin: nil, guideMax: nil, averageHours: 60.4)
        #expect(average?.estimate == .init(low: 60, high: 60))
        #expect(average?.verdict == .slower)
    }

    @Test("The guide's range wins over the average, rounded and in order")
    func rounding() {
        let pace = PlatinumPace.make(playTime: hour, guideMin: 50.4, guideMax: 39.6, averageHours: 10)
        #expect(pace?.estimate == .init(low: 40, high: 50))
        #expect(PlatinumPace.make(playTime: hour, guideMin: 0.3, guideMax: nil)?.estimate == .init(low: 1, high: 1))
    }
}
