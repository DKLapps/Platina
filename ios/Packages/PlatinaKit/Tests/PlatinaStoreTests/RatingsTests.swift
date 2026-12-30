#if canImport(SwiftData)
import Foundation
import SwiftData
import Testing
import PSNKit
import PlatinaCore
import PlatinaAssistant
@testable import PlatinaStore

/// The ratings' server in memory: keeps the votes, can be off.
private final class FakeRatings: RatingsTransport, @unchecked Sendable {
    private let lock = NSLock()
    private var votes: [String: RatingVote] = [:]
    private var off = false
    private var asked: [[String]] = []
    var others: [String: RatingAnswer] = [:]
    var own: [RatingOwnVote] = []

    var isOff: Bool {
        get { lock.withLock { off } }
        set { lock.withLock { off = newValue } }
    }
    var kept: [String: RatingVote] { lock.withLock { votes } }
    var askedGames: [[String]] { lock.withLock { asked } }

    private func check() throws {
        if isOff { throw AssistantServerError.http(status: 500) }
    }

    func ratings(of games: [String]) async throws -> [RatingAnswer] {
        try check()
        lock.withLock { asked.append(games) }
        return games.map { others[$0] ?? RatingAnswer(game: $0, count: kept[$0] == nil ? 0 : 1) }
    }

    func vote(_ new: [RatingVote], voter: String) async throws -> [RatingAnswer] {
        try check()
        lock.withLock { for vote in new { votes[vote.game] = vote } }
        return new.map { RatingAnswer(game: $0.game, count: 1) }
    }

    func ownVotes(voter: String) async throws -> [RatingOwnVote] {
        try check()
        return own
    }

    func remove(game: String?, voter: String) async throws {
        try check()
        lock.withLock { if let game { votes[game] = nil } else { votes = [:] } }
    }
}

/// The players' ratings on the phone (docs/assistant.md §11), over the demo library: Starwake,
/// Mosswick and others have their platinum.
@MainActor
@Suite("Ratings of platinums")
struct RatingsTests {
    private let server = FakeRatings()
    private let store: LibraryStore
    private let ratings: RatingsService

    init() async throws {
        store = LibraryStore(container: try LibraryStore.makeContainer(inMemory: true))
        await LibrarySync(client: PSNDemo.client(language: "en-US"), store: store).sync(force: true)
        ratings = RatingsService(store: store, transport: server)
    }

    private func platinumGame() throws -> GameRecord {
        try #require(try store.games().first(where: \.isPlatinumEarned))
    }

    @Test("A vote is kept at once and sent with the game's name and trophies")
    func rate() async throws {
        let game = try platinumGame()
        ratings.rate(.hard, hours: 38, gameId: game.id)
        #expect(try store.rating(game.id)?.difficulty == .hard)
        await ratings.refresh()
        let sent = try #require(server.kept[game.id])
        #expect(sent.name == game.name)
        #expect(sent.shape?.split(separator: "-").count == 3)
        #expect(sent.difficulty == 4)
        #expect(sent.hours == 38)
        #expect(try store.rating(game.id)?.isSent == true)
        #expect(try store.rating(game.id)?.summary?.count == 1)
    }

    @Test("Without the server a vote waits, and goes with the next sync")
    func offline() async throws {
        let game = try platinumGame()
        server.isOff = true
        ratings.rate(.hard, hours: nil, gameId: game.id)
        await ratings.refresh()
        #expect(try store.rating(game.id)?.isSent == false)
        #expect(server.kept.isEmpty)
        server.isOff = false
        await ratings.refresh()
        #expect(server.kept[game.id]?.difficulty == 4)
        #expect(try store.rating(game.id)?.isSent == true)
    }

    @Test("A changed vote and one taken back reach the server")
    func change() async throws {
        let game = try platinumGame()
        ratings.rate(.hard, hours: nil, gameId: game.id)
        ratings.rate(.easy, hours: 12, gameId: game.id)
        await ratings.refresh()
        #expect(server.kept[game.id]?.difficulty == 1)
        ratings.takeBack(gameId: game.id)
        await ratings.refresh()
        #expect(server.kept.isEmpty)
        #expect(try store.rating(game.id)?.difficulty == nil)
        #expect(try store.rating(game.id)?.isSent == true)
    }

    @Test("The set asks about platinums not answered yet, the rarest first")
    func deck() async throws {
        let all = ratings.deck()
        #expect(all.count > 2)
        #expect(all.map { $0.rate ?? 100 } == all.map { $0.rate ?? 100 }.sorted())
        ratings.rate(.medium, hours: nil, gameId: all[0].id)
        ratings.skip(gameId: all[1].id)
        #expect(ratings.deck().map(\.id) == all.dropFirst(2).map(\.id))
        await ratings.refresh()
        // A skipped one is nobody's business but the phone's.
        #expect(server.kept.keys.sorted() == [all[0].id])
    }

    @Test("Votes of another phone come back once, and do not touch what was changed here")
    func restore() async throws {
        let all = ratings.deck()
        server.isOff = true
        ratings.rate(.easy, hours: nil, gameId: all[0].id)
        server.isOff = false
        server.own = [.init(game: all[0].id, difficulty: 5), .init(game: all[1].id, difficulty: 3, hours: 20)]
        await ratings.restore()
        #expect(try store.rating(all[0].id)?.difficulty == .easy)
        #expect(try store.rating(all[1].id)?.difficulty == .medium)
        #expect(try store.rating(all[1].id)?.hours == 20)
        // Asked once: a vote taken back here does not come back from there.
        ratings.takeBack(gameId: all[1].id)
        await ratings.restore()
        #expect(try store.rating(all[1].id)?.difficulty == nil)
        #expect(try store.profile()?.ratingsRestoredAt != nil)
    }

    @Test("Hours PSN had not counted yet join the vote after a sync")
    func lateHours() async throws {
        let game = try platinumGame()
        let platinum = try #require(game.platinumTrophy?.earnedAt)
        game.lastPlayed = platinum - 7200
        #expect(ratings.playedHours(game) == nil)
        ratings.rate(.hard, hours: nil, gameId: game.id)
        await ratings.refresh()
        #expect(server.kept[game.id]?.hours == nil)
        game.lastPlayed = platinum + 600
        game.playSeconds = 38 * 3600
        await ratings.refresh()
        #expect(server.kept[game.id]?.hours == 38)
    }

    @Test("A game's numbers are asked once a day")
    func load() async throws {
        let id = try platinumGame().id
        server.others[id] = RatingAnswer(game: id, count: 129, average: 3.6, levels: [6, 13, 32, 54, 24], hours: .init(median: 41, low: 34, high: 52))
        let now = Date()
        await ratings.load([id], now: now)
        await ratings.load([id], now: now + 3600)
        #expect(server.askedGames.count == 1)
        #expect(try store.rating(id)?.summary == PlatinumRatingSummary(count: 129, average: 3.6, levels: [6, 13, 32, 54, 24], hours: .init(median: 41, low: 34, high: 52)))
        await ratings.load([id], now: now + RatingsService.freshFor + 1)
        #expect(server.askedGames.count == 2)
    }

    @Test("Deleting takes every vote off the server; signing out leaves nothing on the phone")
    func removal() async throws {
        let game = try platinumGame()
        ratings.rate(.hard, hours: nil, gameId: game.id)
        try await ratings.removeAll()
        #expect(server.kept.isEmpty)
        #expect(try store.rating(game.id)?.difficulty == nil)
        server.isOff = true
        ratings.rate(.hard, hours: nil, gameId: game.id)
        await #expect(throws: (any Error).self) { try await ratings.removeAll() }
        #expect(try store.rating(game.id)?.difficulty == .hard)
        try store.eraseCache()
        #expect(try store.ratings().isEmpty)
    }
}
#endif
