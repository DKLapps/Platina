#if canImport(SwiftData)
import Foundation
import SwiftData
import Testing
import PSNKit
import PlatinaCore
import PlatinaAssistant
@testable import PlatinaStore

/// The comments' server in memory.
private final class FakeComments: CommentsTransport, @unchecked Sendable {
    private let lock = NSLock()
    private var nextId = 100
    var page = CommentsPage(count: 0, comments: [])
    var older = CommentsPage(count: 0, comments: [])
    var failure: (any Error)?
    private(set) var drafts: [CommentDraft] = []
    private(set) var reports: [(id: Int, reason: CommentReport)] = []
    private(set) var erased: [Int?] = []
    private(set) var asked: [Int?] = []
    private(set) var unblocked: [String] = []
    /// Runs once while the next page is on its way.
    var onAsk: (@Sendable () async -> Void)?

    private func locked<T>(_ work: () throws -> T) throws -> T {
        try lock.withLock {
            if let failure { throw failure }
            return try work()
        }
    }

    func comments(of game: CommentDraft.Game, before: Int?) async throws -> CommentsPage {
        let answer = try locked {
            asked.append(before)
            return before == nil ? page : older
        }
        let work = onAsk
        onAsk = nil
        await work?()
        return answer
    }

    func unblock(author: String, voter: String) async throws { try locked { unblocked.append(author) } }

    func write(_ draft: CommentDraft) async throws -> GameComment {
        try locked {
            drafts.append(draft)
            nextId += 1
            return GameComment(id: nextId, date: .now, author: CommentAuthor.code(voter: draft.voter), name: draft.name, hasPlatinum: draft.platinum, text: draft.text)
        }
    }

    func erase(id: Int?, voter: String) async throws { try locked { erased.append(id) } }
    func report(id: Int, reason: CommentReport, voter: String) async throws { try locked { reports.append((id, reason)) } }
    func standing(voter: String, name: String) async throws -> CommentStanding { try locked { CommentStanding(moderator: true, waiting: 2) } }
    func reported(voter: String, name: String) async throws -> [ReportedComment] { [] }
    func decide(id: Int, _ decision: CommentDecision, voter: String, name: String) async throws {}
}

/// The players' comments on the phone (docs/assistant.md §12), over the demo library.
@MainActor
@Suite("Comments on games")
struct CommentsTests {
    private let server = FakeComments()
    private let store: LibraryStore
    private let defaults: UserDefaults
    private let comments: CommentsService
    private let gameId: String

    init() async throws {
        store = LibraryStore(container: try LibraryStore.makeContainer(inMemory: true))
        await LibrarySync(client: PSNDemo.client(language: "en-US"), store: store).sync(force: true)
        defaults = try #require(UserDefaults(suiteName: "comments-\(UUID().uuidString)"))
        comments = CommentsService(store: store, transport: server, defaults: defaults)
        gameId = try #require(try store.games().first(where: \.isPlatinumEarned)).id
        server.page = CommentsPage(count: 4, comments: [
            GameComment(id: 9, date: .now, author: "bob", name: "Bob", text: "Easy", replies: [
                GameComment(id: 10, date: .now, author: "eve", name: "Eve", text: "Not for me"),
                GameComment(id: 11, date: .now, author: "ann", name: "Ann", text: "Nor me"),
            ]),
            GameComment(id: 8, date: .now, author: "eve", name: "Eve", text: "Chapter 6 locks the quests"),
        ], more: true)
        server.older = CommentsPage(count: 5, comments: [GameComment(id: 7, date: .now, author: "bob", name: "Bob", text: "First")])
    }

    private var ids: [Int] { comments.thread(gameId).comments.flatMap { [$0.id] + $0.replies.map(\.id) } }

    @Test("A thread comes once in a while, then by pages")
    func pages() async throws {
        #expect(comments.thread(gameId).state == .loading)
        await comments.load(gameId)
        await comments.load(gameId)
        #expect(server.asked == [nil])
        #expect(comments.thread(gameId).count == 4)
        try await comments.loadMore(gameId)
        try await comments.loadMore(gameId)
        #expect(server.asked == [nil, 8])
        #expect(ids == [9, 10, 11, 8, 7])
        #expect(!comments.thread(gameId).hasMore)
    }

    @Test("Without a network an empty thread says so, and one that came stays")
    func failure() async throws {
        server.failure = AssistantServerError.http(status: 500)
        await comments.load(gameId)
        #expect(comments.thread(gameId).state == .failed)
        server.failure = nil
        await comments.load(gameId)
        server.failure = AssistantServerError.http(status: 500)
        await comments.load(gameId, force: true)
        #expect(comments.thread(gameId).state == .loaded)
        #expect(ids == [9, 10, 11, 8])
        await #expect(throws: AssistantServerError.self) { try await comments.loadMore(gameId) }
    }

    @Test("A comment goes out with the name, the game and its platinum, and stands first; an answer under its thread")
    func writing() async throws {
        await comments.load(gameId)
        try await comments.write("41 hours", about: gameId)
        let draft = try #require(server.drafts.first)
        let profile = try #require(try store.profile())
        #expect(draft.name == profile.onlineId)
        #expect(draft.platinum)
        #expect(draft.about.shape != nil)
        #expect(draft.voter == RatingVoter.code(accountId: profile.accountId))
        #expect(comments.thread(gameId).comments.first?.author == comments.ownAuthor)
        // An answer to an answer stands under the same comment.
        let eve = try #require(comments.thread(gameId).comments.first { $0.id == 9 }?.replies.first)
        try await comments.write("Try the bow", about: gameId, answering: eve)
        #expect(server.drafts.last?.to == 10)
        #expect(ids == [101, 9, 10, 11, 102, 8])
        #expect(comments.thread(gameId).count == 6)
    }

    @Test("An answer not sent keeps whom it answers")
    func keptDraft() async throws {
        await comments.load(gameId)
        let answered = try #require(comments.thread(gameId).comments.first)
        comments.keepDraft(.init(text: "Try", answered: answered), for: gameId)
        #expect(comments.draft(for: gameId) == .init(text: "Try", answered: answered))
        #expect(comments.draft(for: "another") == .init())
        comments.reset()
        #expect(comments.draft(for: gameId) == .init())
    }

    @Test("A refusal leaves the thread as it was; a ban is remembered")
    func refusal() async throws {
        await comments.load(gameId)
        server.failure = CommentRefusal.words
        await #expect(throws: CommentRefusal.words) { try await comments.write("…", about: gameId) }
        #expect(ids.count == 4)
        server.failure = CommentRefusal.banned
        await #expect(throws: CommentRefusal.banned) { try await comments.write("…", about: gameId) }
        #expect(comments.standing?.banned == true)
    }

    @Test("A comment taken back leaves its place while answers stand under it")
    func erasing() async throws {
        await comments.load(gameId)
        let bob = try #require(comments.thread(gameId).comments.first)
        try await comments.erase(bob, in: gameId)
        #expect(comments.thread(gameId).comments.first?.isRemoved == true)
        #expect(comments.thread(gameId).comments.first?.text == "")
        #expect(comments.thread(gameId).count == 3)
        for reply in bob.replies { try await comments.erase(reply, in: gameId) }
        #expect(ids == [8])
    }

    @Test("A reported comment goes from the phone at once and for good; its report waits for a network, over a relaunch too")
    func reporting() async throws {
        await comments.load(gameId)
        let eve = try #require(comments.thread(gameId).comments.last)
        server.failure = AssistantServerError.http(status: 500)
        comments.report(eve, reason: .spoiler)
        await comments.settle()
        #expect(ids == [9, 10, 11])
        #expect(comments.thread(gameId).count == 3)
        #expect(server.reports.isEmpty)
        server.failure = nil
        let again = CommentsService(store: store, transport: server, defaults: defaults)
        await again.load(gameId)
        await again.settle()
        #expect(server.reports.map(\.reason) == [.spoiler])
        #expect(again.thread(gameId).comments.map(\.id) == [9])
        await again.load(gameId, force: true)
        await again.settle()
        #expect(server.reports.count == 1)
    }

    @Test("What is written while a page is on its way is not lost to it, nor a failure to it")
    func writingMeanwhile() async throws {
        let comments = self.comments, gameId = self.gameId, server = self.server
        server.onAsk = { try? await comments.write("41 hours", about: gameId) }
        await comments.load(gameId)
        // The page was older than the comment: asked for again.
        #expect(server.asked == [nil, nil])
        server.onAsk = {
            try? await comments.write("Bow for the second boss", about: gameId)
            server.failure = AssistantServerError.http(status: 500)
        }
        await comments.load(gameId, force: true)
        #expect(comments.thread(gameId).state == .loaded)
        #expect(comments.thread(gameId).comments.first?.text == "Bow for the second boss")
    }

    @Test("A screen that closes does not cut the request short")
    func cancelled() async throws {
        let comments = self.comments, gameId = self.gameId
        let screen = Task { await comments.load(gameId) }
        screen.cancel()
        await comments.load(gameId)
        #expect(comments.thread(gameId).state == .loaded)
    }

    @Test("Everything of the person's goes at once, and of a banned author's")
    func removingAuthors() async throws {
        await comments.load(gameId)
        try await comments.write("41 hours", about: gameId)
        try await comments.eraseAll()
        #expect(ids == [9, 10, 11, 8])
        try await comments.decide(8, .ban)
        #expect(ids == [9, 11])
        #expect(comments.thread(gameId).count == 2)
        #expect(comments.thread(gameId).state == .loaded)
    }

    @Test("A blocked author's comments and answers do not show, after a relaunch too, until unblocked")
    func blocking() async throws {
        await comments.load(gameId)
        let eve = try #require(comments.thread(gameId).comments.last)
        comments.block(authorOf: eve)
        #expect(ids == [9, 11])
        #expect(comments.thread(gameId).count == 2)
        await comments.settle()
        #expect(server.reports.map(\.reason) == [.block])
        let again = CommentsService(store: store, transport: server, defaults: defaults)
        await again.load(gameId)
        #expect(again.thread(gameId).comments.map(\.id) == [9])
        #expect(again.blocked.map(\.name) == ["Eve"])
        again.unblock(try #require(again.blocked.first))
        #expect(again.thread(gameId).comments.map(\.id) == [9, 8])
    }

    @Test("The server hears of the person only once they agreed to the rules, and a sign-out forgets it")
    func rules() async throws {
        await comments.refreshStanding()
        #expect(comments.standing == nil)
        comments.acceptRules()
        await comments.refreshStanding()
        #expect(comments.standing == CommentStanding(moderator: true, waiting: 2))
        comments.reset()
        #expect(!comments.hasAcceptedRules)
        #expect(comments.standing == nil)
        #expect(!CommentsService(store: store, transport: server, defaults: defaults).hasAcceptedRules)
    }
}
#endif
