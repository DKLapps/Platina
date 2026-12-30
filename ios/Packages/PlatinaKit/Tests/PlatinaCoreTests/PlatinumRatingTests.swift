import Foundation
import Testing
@testable import PlatinaCore

/// The players' ratings of platinums (docs/assistant.md §11).
@Suite("Platinum ratings")
struct PlatinumRatingTests {
    private let day: TimeInterval = 24 * 3600
    private let platinum = Date(timeIntervalSince1970: 1_000_000)

    @Test("An average falls on the nearest level")
    func level() {
        #expect(PlatinumDifficulty(average: 3.6) == .hard)
        #expect(PlatinumDifficulty(average: 3.4) == .medium)
        #expect(PlatinumDifficulty(average: 1) == .easy)
        #expect(PlatinumDifficulty(average: 9) == .brutal)
    }

    @Test("The others' average leaves the person's own vote out")
    func others() throws {
        let summary = PlatinumRatingSummary(count: 5, average: 3.6, levels: [0, 1, 0, 4, 0])
        #expect(try #require(summary.average(without: .mild)) == 4)
        #expect(summary.average(without: nil) == 3.6)
        #expect(PlatinumRatingSummary(count: 2).average(without: .hard) == nil)
        #expect(PlatinumRatingSummary(count: 3).votesNeeded == 2)
        #expect(summary.votesNeeded == 0)
    }

    @Test("PlayStation's time counts as the platinum's only if the game was left with it")
    func hours() {
        let played = 38.4 * 3600
        #expect(PlatinumHours.hours(playTime: played, lastPlayed: platinum + 3600, platinumAt: platinum) == 38)
        // Played on for a month: the time says more than the platinum took.
        #expect(PlatinumHours.hours(playTime: played, lastPlayed: platinum + 30 * day, platinumAt: platinum) == nil)
        // PSN has not counted the session of the platinum yet.
        #expect(PlatinumHours.hours(playTime: played, lastPlayed: platinum - 3600, platinumAt: platinum) == nil)
        #expect(PlatinumHours.hours(playTime: 600, lastPlayed: platinum, platinumAt: platinum) == nil)
        #expect(PlatinumHours.hours(playTime: nil, lastPlayed: platinum, platinumAt: platinum) == nil)
        #expect(PlatinumHours.hours(playTime: played, lastPlayed: nil, platinumAt: platinum) == nil)
    }

    @Test("Correcting the hours goes by one, then by five, and back the same way")
    func step() {
        #expect(PlatinumHours.step(from: 38, up: true) == 39)
        #expect(PlatinumHours.step(from: 50, up: true) == 55)
        #expect(PlatinumHours.step(from: 55, up: false) == 50)
        #expect(PlatinumHours.step(from: 50, up: false) == 49)
        #expect(PlatinumHours.step(from: 1, up: false) == 1)
    }

    @Test("Ten at a time, the rarest first, the answered ones left out")
    func deck() {
        let candidates = (0..<14).map {
            PlatinumRatingDeck.Candidate(id: "g\($0)", name: "Game \($0)", rate: $0 == 13 ? nil : Double(20 - $0), earnedAt: platinum)
        }
        let first = PlatinumRatingDeck.next(candidates, answered: [])
        #expect(first.count == 10)
        #expect(first.first?.id == "g12")
        let second = PlatinumRatingDeck.next(candidates, answered: Set(first.map(\.id)))
        // The one whose rarity is not known last.
        #expect(second.map(\.id) == ["g2", "g1", "g0", "g13"])
    }
}
