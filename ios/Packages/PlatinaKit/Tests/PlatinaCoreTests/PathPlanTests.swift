import Foundation
import Testing
@testable import PlatinaCore

private func game(
    _ id: String, played daysAgo: Double?, chasing: Bool = false, shelved: Bool = false,
    platinum: Bool = false, completed: Bool = false
) -> PathPlan.Game {
    let now = Date(timeIntervalSince1970: 1_790_000_000)
    return PathPlan.Game(
        id: id, isChasing: chasing, isShelved: shelved, isPlatinumEarned: platinum, isCompleted: completed,
        lastPlayed: daysAgo.map { now.addingTimeInterval(-$0 * 86_400) }
    )
}

@Suite struct PathGamesTests {
    @Test func chasedThenRunningThenRecent() {
        let games = [
            game("recent", played: 1), game("chased-old", played: 30, chasing: true),
            game("chased", played: 3, chasing: true), game("running", played: 9), game("older", played: 5),
        ]
        #expect(PathPlan.games(games, runningId: "running") == ["chased", "chased-old", "running", "recent", "older"])
        #expect(PathPlan.games(games, runningId: "chased") == ["chased", "chased-old", "recent", "older", "running"])
        #expect(PathPlan.games(games, runningId: "unknown").count == 5)
    }

    @Test func finishedAndShelvedStayOut() {
        let games = [
            game("done", played: 1, chasing: true, platinum: true, completed: true),
            game("platinum", played: 1, platinum: true),
            game("later", played: 1, shelved: true),
            game("never", played: nil),
            // The platinum is earned, and the person still goes for its DLC.
            game("dlc", played: 2, chasing: true, platinum: true),
        ]
        #expect(PathPlan.games(games, runningId: nil) == ["dlc"])
        // On the console now: it is in the row whatever was planned.
        #expect(PathPlan.games(games, runningId: "later") == ["dlc", "later"])
    }

    @Test func theLimitNeverCutsChasedGames() {
        let games = (0..<4).map { game("c\($0)", played: Double($0), chasing: true) } + (0..<4).map { game("r\($0)", played: Double($0)) }
        #expect(PathPlan.games(games, runningId: nil, limit: 3) == ["c0", "c1", "c2", "c3"])
        #expect(PathPlan.games(games, runningId: nil, limit: 6) == ["c0", "c1", "c2", "c3", "r0", "r1"])
    }

    @Test func remembersTheGameWhileItIsThere() {
        #expect(PathPlan.selected(in: ["a", "b"], remembered: "b") == "b")
        #expect(PathPlan.selected(in: ["a", "b"], remembered: "gone") == "a")
        #expect(PathPlan.selected(in: [], remembered: "a") == nil)
    }
}

@Suite struct PathTrophiesTests {
    @Test func missableFirstThenTheMostCommon() {
        let trophies: [PathPlan.Trophy] = [
            .init(id: 1, rate: 8.1), .init(id: 2, rate: 66.7), .init(id: 3, rate: nil),
            .init(id: 4, rate: 2), .init(id: 5, rate: 34.6), .init(id: 6, rate: 34.6),
        ]
        #expect(PathPlan.trophies(trophies) == [2, 5, 6, 1, 4, 3])
        #expect(PathPlan.trophies(trophies, missable: [4, 1]) == [1, 4, 2, 5, 6, 3])
    }

    @Test func moreNeverHidesOneRow() {
        #expect(PathPlan.shown(of: 3, limit: 4) == 3)
        #expect(PathPlan.shown(of: 5, limit: 4) == 5)
        #expect(PathPlan.shown(of: 6, limit: 4) == 4)
    }
}

@Suite struct PathStepsTests {
    @Test func foldsWhatIsPassed() {
        #expect(PathPlan.line(done: [true, true, false, false]) == .init(passed: [0, 1], current: 2, ahead: [3]))
        // A step ticked out of order (its trophy came early) is behind too.
        #expect(PathPlan.line(done: [false, true, false]) == .init(passed: [1], current: 0, ahead: [2]))
        #expect(PathPlan.line(done: [true, true]) == .init(passed: [0, 1], current: nil, ahead: []))
        #expect(PathPlan.line(done: []) == .init(passed: [], current: nil, ahead: []))
    }

    @Test func aShortNameTakesTheNextSentence() {
        let text = PathPlan.split("Страж врат. Держитесь вплотную и парируйте второй удар. На половине здоровья он зовёт гончих.")
        #expect(text.headline == "Страж врат. Держитесь вплотную и парируйте второй удар.")
        #expect(text.rest == "На половине здоровья он зовёт гончих.")
    }

    @Test func oneSentenceIsAllHeadline() {
        let one = "Follow the river north to the Citadel’s outer wall"
        #expect(PathPlan.split(one) == .init(headline: one, rest: ""))
        #expect(PathPlan.split("") == .init(headline: "", rest: ""))
    }

    @Test func dotsInsideASentenceDoNotSplit() {
        let sentences = PathPlan.sentences("Ride to St. Denis at ур. 20, 3.5 km away. Then wait! «Он» придёт сам… Готово?\nLast line")
        #expect(sentences == ["Ride to St. Denis at ур. 20, 3.5 km away.", "Then wait!", "«Он» придёт сам…", "Готово?", "Last line"])
    }

    @Test func quotesCloseWithTheirSentence() {
        #expect(PathPlan.sentences("Ответьте «Нет!» Затем уходите.") == ["Ответьте «Нет!»", "Затем уходите."])
    }

    @Test func nothingIsLost() {
        let text = "Open it. Go left (mind the trap.) Take E. T. home. Done"
        let split = PathPlan.split(text, minimum: 0)
        #expect("\(split.headline) \(split.rest)" == text)
    }
}
