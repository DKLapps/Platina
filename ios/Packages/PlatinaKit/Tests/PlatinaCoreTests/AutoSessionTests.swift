import Foundation
import Testing
@testable import PlatinaCore

private let start = Date(timeIntervalSince1970: 1_800_000_000)
private func at(_ minutes: Double) -> Date { start.addingTimeInterval(minutes * 60) }

@Suite("A session starts and ends by itself")
struct AutoSessionTests {
    private func decide(
        _ console: ConsoleState, seen: Double? = nil, missed: Double? = nil, stopped: String? = nil, now: Double
    ) -> AutoSession.Decision {
        let running = seen.map {
            AutoSession.Running(gameId: "A", watch: SessionWatch(sessionId: "s", lastSeen: at($0), missedAt: missed.map(at)))
        }
        return AutoSession.decide(running: running, console: console, stoppedGameId: stopped, now: at(now))
    }

    @Test("A library game on the console starts one; nothing else does")
    func starts() {
        #expect(decide(.game("A"), now: 0) == .start(gameId: "A"))
        #expect(decide(.otherGame, now: 0) == .nothing)
        #expect(decide(.idle, now: 0) == .nothing)
        #expect(decide(.unknown, now: 0) == .nothing)
    }

    @Test("Ended by hand: the same game does not start again, another does")
    func stopped() {
        #expect(decide(.game("A"), stopped: "A", now: 0) == .nothing)
        #expect(decide(.game("B"), stopped: "A", now: 0) == .start(gameId: "B"))
    }

    @Test("Two misses a minute apart end it, one does not")
    func misses() {
        #expect(decide(.game("A"), seen: 0, now: 3) == .seen)
        #expect(decide(.idle, seen: 0, now: 3) == .missed)
        #expect(decide(.idle, seen: 0, missed: 3, now: 3.5) == .nothing)
        #expect(decide(.otherGame, seen: 0, missed: 3, now: 6) == .end)
    }

    @Test("Hidden or failed: the session stays, until half a day has passed")
    func unknown() {
        #expect(decide(.unknown, seen: 0, now: 3) == .nothing)
        #expect(decide(.unknown, seen: 0, missed: 3, now: 60) == .nothing)
        #expect(decide(.unknown, seen: 0, now: 12 * 60) == .end)
    }

    @Test("After a break: one miss ends it, the same game hours later is a new one")
    func afterABreak() {
        #expect(decide(.idle, seen: 0, now: 30) == .end)
        #expect(decide(.game("A"), seen: 0, now: 5 * 60) == .seen)
        #expect(decide(.game("A"), seen: 0, now: 20 * 60) == .replace(gameId: "A"))
        #expect(decide(.game("B"), seen: 0, now: 1) == .replace(gameId: "B"))
    }

    @Test("It ended when PSN last saw the game played, not when the app was opened")
    func endDate() {
        func end(lastPlayed: Double?, played: Double?, now: Double = 1_000) -> Date {
            AutoSession.endDate(
                startedAt: start, lastSeen: at(10), lastPlayed: lastPlayed.map(at), played: played.map { $0 * 60 }, now: at(now)
            )
        }
        #expect(end(lastPlayed: nil, played: nil) == at(10))
        // PSN's list is behind.
        #expect(end(lastPlayed: -60, played: 0) == at(10))
        #expect(end(lastPlayed: 12, played: 0) == at(12))
        #expect(end(lastPlayed: 120, played: 118) == at(120))
        // Played again the next day: the first evening's own length.
        #expect(end(lastPlayed: 900, played: 100) == at(100))
        #expect(end(lastPlayed: 120, played: 118, now: 60) == at(60))
    }
}

@Suite("The journal of what was played with the app closed")
struct PlayJournalTests {
    private func growth(_ from: Double, _ to: Double, since: Double = 0, until: Double) -> PlayGrowth {
        PlayGrowth(gameId: "A", from: from * 60, to: to * 60, since: at(since), until: at(until))
    }

    private func kept(_ id: String, _ from: Double, _ to: Double, started: Double = 0, words: Bool = false) -> PlayJournal.Kept {
        .init(sessionId: id, startedAt: at(started), span: from * 60...to * 60, hasWords: words)
    }

    private func span(_ from: Double, _ to: Double) -> ClosedRange<Double> { from * 60...to * 60 }

    @Test("Growth is time PSN added since the last play; a first look or a linked title is not")
    func grows() {
        func growth(from: Double?, since: Double?, to: Double, until: Double?) -> PlayGrowth? {
            PlayJournal.growth(gameId: "A", from: from, since: since.map(at), to: to, until: until.map(at))
        }
        #expect(growth(from: 0, since: 0, to: 3600, until: 100)?.seconds == 3600)
        #expect(growth(from: nil, since: nil, to: 3600, until: 100) == nil)
        #expect(growth(from: 0, since: nil, to: 3600, until: 100) == nil)
        #expect(growth(from: 3600, since: 0, to: 3600, until: 100) == nil)
        // Fifty hours in an evening: another edition of the game joined the count.
        #expect(growth(from: 0, since: 0, to: 180_000, until: 300) == nil)
    }

    @Test("Only what no session has is journaled, five minutes or more")
    func uncovered() {
        let grown = growth(100, 200, until: 200)
        #expect(PlayJournal.uncovered(grown, by: []) == 6000...12_000)
        #expect(PlayJournal.uncovered(grown, by: [span(90, 150)]) == 9000...12_000)
        #expect(PlayJournal.uncovered(grown, by: [span(90, 197)]) == nil)
        #expect(PlayJournal.uncovered(grown, by: [span(90, .infinity)]) == nil)
        #expect(PlayJournal.uncovered(growth(100, 104, until: 10), by: []) == nil)
    }

    @Test("An entry ends with the last play and lasts what PSN counted")
    func entry() {
        let grown = growth(100, 200, until: 1_440)
        let whole = PlayJournal.entry(for: grown, 6000...12_000)
        #expect(whole.sessionId == "psn-A-12000")
        #expect(whole.endedAt == at(1_440))
        #expect(whole.startedAt == at(1_340))
        #expect(PlayJournal.isJournaled(whole.sessionId))
        // Never before the last play that was known already.
        #expect(PlayJournal.entry(for: growth(0, 100, since: 5, until: 100), 0...6000).startedAt == at(5))
    }

    @Test("PSN counting late belongs to the session that just ended")
    func continues() {
        // The app saw an hour; PSN added it after the game was closed.
        #expect(PlayJournal.continues(endedAt: at(60), endPlaySeconds: 6000, growth: growth(100, 165, until: 65)))
        // The next evening is its own.
        #expect(!PlayJournal.continues(endedAt: at(60), endPlaySeconds: 6000, growth: growth(100, 165, until: 1_440)))
        #expect(!PlayJournal.continues(endedAt: at(60), endPlaySeconds: 0, growth: growth(100, 165, until: 65)))
    }

    @Test("Two devices journal one evening once, and both keep the same entry")
    func redundant() {
        // The same entry twice: the earlier start stays, in any order.
        let twins = [kept("psn-A-6000", 0, 100, started: 1), kept("psn-A-6000", 0, 100, started: 2)]
        #expect(PlayJournal.redundant(twins) == [1])
        #expect(PlayJournal.redundant(twins.reversed()) == [0])
        // Two evenings on one device, both at once on the other.
        #expect(PlayJournal.redundant([kept("psn-A-12000", 0, 200), kept("psn-A-6000", 0, 100), kept("psn-A-12000", 100, 200)]) == [0])
        // A session the app saw tells it; words are never lost.
        #expect(PlayJournal.redundant([kept("psn-A-6000", 0, 100), kept("tracked", 0, 98)]) == [0])
        #expect(PlayJournal.redundant([kept("psn-A-6000", 0, 100, words: true), kept("tracked", 0, 100)]) == [])
        #expect(PlayJournal.redundant([kept("psn-A-6000", 0, 100), kept("psn-A-12000", 100, 200)]) == [])
    }
}
