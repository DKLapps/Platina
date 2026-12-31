#if canImport(SwiftData)
import Foundation
import Observation
import os
import PlatinaCore
import PlatinaAssistant

/// The players' comments on games (docs/assistant.md §12): a game's thread as it came from the server,
/// what the person writes, reports and hides. Threads live in memory; on the phone stay only the
/// authors the person blocked, the comments they reported, and that they have agreed to the rules.
@MainActor
@Observable
public final class CommentsService {
    /// A game's thread, as much of it as has come.
    public struct Conversation: Equatable, Sendable {
        public enum State: Equatable, Sendable {
            case loading, loaded, failed
        }

        public fileprivate(set) var state: State = .loading
        /// The newest first, each with its replies; without the blocked and the reported.
        public fileprivate(set) var comments: [GameComment] = []
        /// Of the whole thread, replies too, less what is hidden on this phone.
        public fileprivate(set) var count = 0
        public fileprivate(set) var hasMore = false
        /// All that came, what is hidden here too.
        fileprivate var all: [GameComment] = []
        /// The server's count.
        fileprivate var total = 0
        fileprivate var loadedAt: Date?
        /// Written in or taken from while a page was on its way: that page is older than this.
        fileprivate var changes = 0
    }

    /// An author the person does not want to see.
    public struct Blocked: Codable, Equatable, Sendable, Identifiable {
        public let author: String
        public let name: String
        public var id: String { author }
    }

    /// A report on its way to the server; it waits here for a network.
    private struct Report: Codable, Equatable {
        let id: Int
        let reason: CommentReport
    }

    /// A comment not sent yet.
    public struct Draft: Equatable, Sendable {
        public let text: String
        public let answered: GameComment?

        public init(text: String = "", answered: GameComment? = nil) {
            self.text = text
            self.answered = answered
        }
    }

    public static let maxLength = 500
    /// How long a thread stays fresh.
    static let freshFor: TimeInterval = 5 * 60
    private static let reportedKept = 500

    public private(set) var threads: [String: Conversation] = [:]
    public private(set) var blocked: [Blocked]
    /// The person has read the rules and knows that their PSN ID shows.
    public private(set) var hasAcceptedRules: Bool
    /// What the server says of the person; nil until asked.
    public private(set) var standing: CommentStanding?

    private let store: LibraryStore
    private let transport: (any CommentsTransport)?
    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private var loading: [String: Task<Void, Never>] = [:]
    @ObservationIgnored private var loadingMore: [String: Task<Void, any Error>] = [:]
    @ObservationIgnored private var reported: [Int]
    @ObservationIgnored private var unsent: [Report]
    @ObservationIgnored private var sendingReports: Task<Void, Never>?
    /// What was being written when its screen closed, and whom it answers.
    @ObservationIgnored private var drafts: [String: Draft] = [:]

    private static let rulesKey = "comments.rulesAccepted"
    private static let blockedKey = "comments.blocked"
    private static let reportedKey = "comments.reported"
    private static let unsentKey = "comments.unsentReports"
    private static let log = Logger(subsystem: "dakacom.Platina", category: "Comments")

    /// `transport` nil: no server, or a device that cannot sign (a Mac).
    public init(store: LibraryStore, transport: (any CommentsTransport)?, defaults: UserDefaults = .standard) {
        self.store = store
        self.transport = transport
        self.defaults = defaults
        hasAcceptedRules = defaults.bool(forKey: Self.rulesKey)
        blocked = defaults.data(forKey: Self.blockedKey).flatMap { try? JSONDecoder().decode([Blocked].self, from: $0) } ?? []
        reported = defaults.array(forKey: Self.reportedKey) as? [Int] ?? []
        unsent = defaults.data(forKey: Self.unsentKey).flatMap { try? JSONDecoder().decode([Report].self, from: $0) } ?? []
    }

    public var isAvailable: Bool { transport != nil }

    private struct Me {
        let voter: String
        let name: String
        var author: String { CommentAuthor.code(voter: voter) }
    }

    private var me: Me? {
        guard let profile = (try? store.profile()).flatMap({ $0 }), let name = profile.onlineId, !name.isEmpty else { return nil }
        return Me(voter: RatingVoter.code(accountId: profile.accountId), name: name)
    }

    /// The person's own code: theirs are the comments with it.
    public var ownAuthor: String? { me?.author }
    /// The name their comments carry.
    public var ownName: String? { me?.name }

    public func thread(_ gameId: String) -> Conversation { threads[gameId] ?? Conversation() }

    private func about(_ gameId: String) -> CommentDraft.Game? {
        guard let game = try? store.game(gameId) else { return nil }
        return .init(game: gameId, name: game.name, shape: game.trophyShape)
    }

    // MARK: Reading

    /// The thread's newest page, unless it has just come. The request is the service's own: a screen that
    /// closes, or another one that opens over it, does not cut it short, and both wait for the same one.
    public func load(_ gameId: String, force: Bool = false, now: Date = .now) async {
        guard transport != nil else { return }
        if let running = loading[gameId] { return await running.value }
        if !force, let loaded = threads[gameId]?.loadedAt, now.timeIntervalSince(loaded) < Self.freshFor { return }
        let task = Task { await fetch(gameId, now: now) }
        loading[gameId] = task
        await task.value
    }

    private func fetch(_ gameId: String, now: Date) async {
        defer { loading[gameId] = nil }
        guard let transport, let about = about(gameId) else { return }
        var thread = threads[gameId] ?? Conversation()
        if thread.state == .failed { thread.state = .loading }
        threads[gameId] = thread
        sendReports()
        do {
            // A page older than what the person has just written or taken back is asked for again.
            for _ in 0..<3 {
                let changes = threads[gameId]?.changes
                let page = try await transport.comments(of: about, before: nil)
                guard threads[gameId]?.changes == changes else { continue }
                var fresh = Conversation()
                fresh.changes = changes ?? 0
                fresh.take(page)
                fresh.loadedAt = now
                threads[gameId] = shown(fresh)
                return
            }
        } catch {
            Self.log.error("Comments failed: \(String(describing: error), privacy: .public)")
            // What came before, or was written meanwhile, stays.
            if threads[gameId]?.loadedAt == nil, threads[gameId]?.all.isEmpty == true { threads[gameId]?.state = .failed }
        }
    }

    /// The next, older page. Throws: it did not come.
    public func loadMore(_ gameId: String) async throws {
        if let running = loadingMore[gameId] { return try await running.value }
        guard let transport, let about = about(gameId), threads[gameId]?.hasMore == true, loading[gameId] == nil,
              let oldest = threads[gameId]?.all.last?.id else { return }
        let task = Task {
            defer { loadingMore[gameId] = nil }
            let page = try await transport.comments(of: about, before: oldest)
            // Started over meanwhile: the footer asks again from there.
            guard var thread = threads[gameId], thread.all.last?.id == oldest else { return }
            thread.take(page)
            threads[gameId] = shown(thread)
        }
        loadingMore[gameId] = task
        try await task.value
    }

    /// Without the blocked and the reported; an empty place goes with its last answer.
    private func shown(_ thread: Conversation) -> Conversation {
        let authors = Set(blocked.map(\.author))
        let ids = Set(reported)
        let hides = { (comment: GameComment) in authors.contains(comment.author) || ids.contains(comment.id) }
        var thread = thread
        thread.comments = thread.all.compactMap { comment in
            var comment = comment
            comment.replies.removeAll(where: hides)
            guard comment.isRemoved || hides(comment) else { return comment }
            return comment.replies.isEmpty ? nil : comment.emptied
        }
        thread.count = max(0, thread.total - thread.all.told + thread.comments.told)
        return thread
    }

    private func hideAgain() {
        for (gameId, thread) in threads { threads[gameId] = shown(thread) }
    }

    /// Changes a thread the person sees.
    private func change(_ gameId: String, _ work: (inout Conversation) -> Void) {
        var thread = threads[gameId] ?? Conversation()
        work(&thread)
        thread.changes += 1
        threads[gameId] = shown(thread)
    }

    // MARK: Writing

    public func draft(for gameId: String) -> Draft { drafts[gameId] ?? Draft() }
    public func keepDraft(_ draft: Draft, for gameId: String) { drafts[gameId] = draft }

    public func acceptRules() {
        hasAcceptedRules = true
        defaults.set(true, forKey: Self.rulesKey)
    }

    /// Writes a comment, or an answer to one, and gives it back as it stands in the thread. Throws
    /// `CommentRefusal` where the server does not take it.
    @discardableResult
    public func write(_ text: String, about gameId: String, answering target: GameComment? = nil) async throws -> GameComment {
        guard let transport, let me, let about = about(gameId) else { throw AssistantServerError.notConfigured }
        let hasPlatinum = (try? store.game(gameId))?.isPlatinumEarned == true
        do {
            let comment = try await transport.write(CommentDraft(
                voter: me.voter, name: me.name, about: about, platinum: hasPlatinum, text: text, to: target?.id
            ))
            change(gameId) { $0.add(comment, answering: target?.id) }
            return comment
        } catch CommentRefusal.banned {
            standing = CommentStanding(banned: true, moderator: standing?.moderator ?? false, waiting: standing?.waiting)
            throw CommentRefusal.banned
        }
    }

    /// Takes the person's comment back.
    public func erase(_ comment: GameComment, in gameId: String) async throws {
        guard let transport, let me else { return }
        try await transport.erase(id: comment.id, voter: me.voter)
        change(gameId) { $0.remove(comment.id) }
    }

    /// Takes back all the person has written. Throws: nothing was removed.
    public func eraseAll() async throws {
        guard let transport, let me else { return }
        try await transport.erase(id: nil, voter: me.voter)
        for gameId in threads.keys { change(gameId) { $0.remove(by: me.author) } }
    }

    // MARK: Reports and blocks

    /// The comment is gone from this phone at once; the moderator hears of it, without a network later.
    public func report(_ comment: GameComment, reason: CommentReport) {
        reported = Array((reported + [comment.id]).suffix(Self.reportedKept))
        defaults.set(reported, forKey: Self.reportedKey)
        hideAgain()
        queue(Report(id: comment.id, reason: reason))
    }

    /// Nothing of this author's shows on this phone any more, nor comes as a push; the moderator hears which
    /// comment did it.
    public func block(authorOf comment: GameComment) {
        guard !comment.author.isEmpty, comment.author != ownAuthor, !blocked.contains(where: { $0.author == comment.author }) else { return }
        blocked.append(Blocked(author: comment.author, name: comment.name))
        saveBlocked()
        hideAgain()
        queue(Report(id: comment.id, reason: .block))
    }

    public func unblock(_ author: Blocked) {
        blocked.removeAll { $0.author == author.author }
        saveBlocked()
        hideAgain()
        guard let transport, let me else { return }
        Task { try? await transport.unblock(author: author.author, voter: me.voter) }
    }

    private func saveBlocked() {
        defaults.set(try? JSONEncoder().encode(blocked), forKey: Self.blockedKey)
    }

    private func queue(_ report: Report) {
        unsent.append(report)
        saveUnsent()
        sendReports()
    }

    private func saveUnsent() {
        defaults.set(try? JSONEncoder().encode(unsent), forKey: Self.unsentKey)
    }

    /// The reports left from without a network go with the next one, or when a thread is read.
    private func sendReports() {
        guard sendingReports == nil, !unsent.isEmpty, let transport, let me else { return }
        sendingReports = Task {
            defer { sendingReports = nil }
            while let next = unsent.first {
                do {
                    try await transport.report(id: next.id, reason: next.reason, voter: me.voter)
                } catch is CommentRefusal {
                    // Too many for a day: the server will not take it, now or again.
                } catch {
                    Self.log.error("Report not sent: \(String(describing: error), privacy: .public)")
                    return
                }
                if unsent.first == next { unsent.removeFirst() }
                saveUnsent()
            }
        }
    }

    /// The reports on their way, for the tests.
    func settle() async { await sendingReports?.value }

    // MARK: The moderator

    /// Whether the person may write and decides on reports. Asked only for someone who writes.
    public func refreshStanding() async {
        guard hasAcceptedRules, let transport, let me else { return }
        do {
            standing = try await transport.standing(voter: me.voter, name: me.name)
        } catch {
            Self.log.error("Standing failed: \(String(describing: error), privacy: .public)")
        }
    }

    public func reportedComments() async throws -> [ReportedComment] {
        guard let transport, let me else { return [] }
        let found = try await transport.reported(voter: me.voter, name: me.name)
        standing = CommentStanding(banned: false, moderator: true, waiting: found.count)
        return found
    }

    public func decide(_ id: Int, _ decision: CommentDecision) async throws {
        guard let transport, let me else { return }
        try await transport.decide(id: id, decision, voter: me.voter, name: me.name)
        guard decision != .keep else { return }
        for gameId in threads.keys {
            change(gameId) { thread in
                if decision == .ban, let author = thread.author(of: id) { thread.remove(by: author) }
                thread.remove(id)
            }
        }
    }

    /// Signed out: the next account agrees to the rules itself.
    public func reset() {
        threads = [:]
        drafts = [:]
        standing = nil
        unsent = []
        saveUnsent()
        hasAcceptedRules = false
        defaults.removeObject(forKey: Self.rulesKey)
    }
}

extension CommentsService.Conversation {
    /// The next page under what is here.
    fileprivate mutating func take(_ page: CommentsPage) {
        let known = Set(all.map(\.id))
        all += page.comments.filter { !known.contains($0.id) }
        total = page.count
        hasMore = page.more
        state = .loaded
    }

    fileprivate mutating func add(_ comment: GameComment, answering target: Int?) {
        // Written before the thread came, or after it failed: it is one now.
        state = .loaded
        if let target {
            guard let index = all.firstIndex(where: { $0.id == target || $0.replies.contains { $0.id == target } }),
                  !all[index].replies.contains(where: { $0.id == comment.id }) else { return }
            all[index].replies.append(comment)
        } else {
            guard !all.contains(where: { $0.id == comment.id }) else { return }
            all.insert(comment, at: 0)
        }
        total += 1
    }

    fileprivate mutating func remove(_ id: Int) {
        remove { $0.id == id }
    }

    fileprivate mutating func remove(by author: String) {
        remove { $0.author == author }
    }

    /// A comment with answers leaves its place to them.
    private mutating func remove(where gone: (GameComment) -> Bool) {
        let before = all.told
        all = all.compactMap { comment in
            var comment = comment
            comment.replies.removeAll(where: gone)
            guard comment.isRemoved || gone(comment) else { return comment }
            return comment.replies.isEmpty ? nil : comment.emptied
        }
        total = max(0, total - before + all.told)
    }

    fileprivate func author(of id: Int) -> String? {
        all.lazy.flatMap { [$0] + $0.replies }.first { $0.id == id }?.author
    }
}

extension [GameComment] {
    /// Comments with words in them, answers too.
    fileprivate var told: Int { reduce(0) { $0 + ($1.isRemoved ? 0 : 1) + $1.replies.count } }
}

extension GameComment {
    /// Only the place its answers stand under.
    fileprivate var emptied: GameComment {
        GameComment(id: id, date: date, author: "", name: "", text: "", replies: replies, isRemoved: true)
    }
}
#endif
