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

        public internal(set) var state: State = .loading
        /// The newest first, each with its replies; without the blocked and the reported.
        public internal(set) var comments: [GameComment] = []
        /// Of the whole thread on the server, replies too.
        public internal(set) var count = 0
        public internal(set) var hasMore = false
        var loadedAt: Date?
        /// Where the next page starts; not the last comment shown, which may be hidden here.
        var oldest: Int?
    }

    /// An author the person does not want to see.
    public struct Blocked: Codable, Equatable, Sendable, Identifiable {
        public let author: String
        public let name: String
        public var id: String { author }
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
    @ObservationIgnored private var loading: Set<String> = []
    @ObservationIgnored private var reported: [Int]
    /// What was being written when its screen closed.
    @ObservationIgnored private var drafts: [String: String] = [:]

    private static let rulesKey = "comments.rulesAccepted"
    private static let blockedKey = "comments.blocked"
    private static let reportedKey = "comments.reported"
    private static let log = Logger(subsystem: "dakacom.Platina", category: "Comments")

    /// `transport` nil: no server, or a device that cannot sign (a Mac).
    public init(store: LibraryStore, transport: (any CommentsTransport)?, defaults: UserDefaults = .standard) {
        self.store = store
        self.transport = transport
        self.defaults = defaults
        hasAcceptedRules = defaults.bool(forKey: Self.rulesKey)
        blocked = defaults.data(forKey: Self.blockedKey).flatMap { try? JSONDecoder().decode([Blocked].self, from: $0) } ?? []
        reported = defaults.array(forKey: Self.reportedKey) as? [Int] ?? []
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

    // MARK: Reading

    /// The thread's newest page, unless it has just come.
    public func load(_ gameId: String, force: Bool = false, now: Date = .now) async {
        guard let transport, !loading.contains(gameId) else { return }
        if !force, let loaded = threads[gameId]?.loadedAt, now.timeIntervalSince(loaded) < Self.freshFor { return }
        loading.insert(gameId)
        defer { loading.remove(gameId) }
        var thread = threads[gameId] ?? Conversation()
        if thread.state == .failed { thread.state = .loading }
        threads[gameId] = thread
        do {
            let page = try await transport.comments(of: gameId, before: nil)
            thread = Conversation()
            thread.take(page, shown: shown(page.comments))
            thread.loadedAt = now
        } catch {
            Self.log.error("Comments failed: \(String(describing: error), privacy: .public)")
            // What came before stays readable.
            if thread.loadedAt == nil { thread.state = .failed }
        }
        threads[gameId] = thread
    }

    /// The next, older page. Throws: it did not come.
    public func loadMore(_ gameId: String) async throws {
        guard let transport, let oldest = threads[gameId]?.oldest, threads[gameId]?.hasMore == true, !loading.contains(gameId) else { return }
        loading.insert(gameId)
        defer { loading.remove(gameId) }
        let page = try await transport.comments(of: gameId, before: oldest)
        guard threads[gameId]?.oldest == oldest else { return }
        threads[gameId]?.take(page, shown: shown(page.comments))
    }

    /// Without the blocked and the reported; an empty place goes with its last answer.
    private func shown(_ comments: [GameComment]) -> [GameComment] {
        let authors = Set(blocked.map(\.author))
        let ids = Set(reported)
        let hides = { (comment: GameComment) in authors.contains(comment.author) || ids.contains(comment.id) }
        return comments.compactMap { comment in
            var comment = comment
            comment.replies.removeAll(where: hides)
            guard comment.isRemoved || hides(comment) else { return comment }
            return comment.replies.isEmpty ? nil : comment.emptied
        }
    }

    private func hideAgain() {
        for gameId in threads.keys {
            guard let comments = threads[gameId]?.comments else { continue }
            threads[gameId]?.comments = shown(comments)
        }
    }

    // MARK: Writing

    public func draft(for gameId: String) -> String { drafts[gameId] ?? "" }
    public func keepDraft(_ text: String, for gameId: String) { drafts[gameId] = text }

    public func acceptRules() {
        hasAcceptedRules = true
        defaults.set(true, forKey: Self.rulesKey)
    }

    /// Writes a comment, or an answer to one. Throws `CommentRefusal` where the server does not take it.
    public func write(_ text: String, about gameId: String, answering target: GameComment? = nil) async throws {
        guard let transport, let me, let game = try store.game(gameId) else { throw AssistantServerError.notConfigured }
        let comment: GameComment
        do {
            comment = try await transport.write(CommentDraft(
                voter: me.voter, name: me.name,
                about: .init(game: gameId, name: game.name, shape: game.trophyShape),
                platinum: game.isPlatinumEarned, text: text, to: target?.id
            ))
        } catch CommentRefusal.banned {
            standing = CommentStanding(banned: true, moderator: standing?.moderator ?? false, waiting: standing?.waiting)
            throw CommentRefusal.banned
        }
        var thread = threads[gameId] ?? Conversation()
        thread.add(comment, answering: target?.id)
        threads[gameId] = thread
    }

    /// Takes the person's comment back.
    public func erase(_ comment: GameComment, in gameId: String) async throws {
        guard let transport, let me else { return }
        try await transport.erase(id: comment.id, voter: me.voter)
        threads[gameId]?.remove(comment.id)
    }

    /// Takes back all the person has written. Throws: nothing was removed.
    public func eraseAll() async throws {
        guard let transport, let me else { return }
        try await transport.erase(id: nil, voter: me.voter)
        // Counts and answers are the server's to tell anew.
        threads = [:]
    }

    // MARK: Reports and blocks

    /// Tells the moderator; the comment is gone from this phone at once.
    public func report(_ comment: GameComment, reason: CommentReport) async throws {
        guard let transport, let me else { return }
        try await transport.report(id: comment.id, reason: reason, voter: me.voter)
        hide(comment)
    }

    private func hide(_ comment: GameComment) {
        reported = Array((reported + [comment.id]).suffix(Self.reportedKept))
        defaults.set(reported, forKey: Self.reportedKey)
        hideAgain()
    }

    /// Nothing of this author's shows on this phone any more; the moderator hears which comment did it.
    public func block(authorOf comment: GameComment) {
        guard !comment.author.isEmpty, comment.author != ownAuthor, !blocked.contains(where: { $0.author == comment.author }) else { return }
        blocked.append(Blocked(author: comment.author, name: comment.name))
        saveBlocked()
        hideAgain()
        guard let transport, let me else { return }
        Task { try? await transport.report(id: comment.id, reason: .block, voter: me.voter) }
    }

    public func unblock(_ author: Blocked) {
        blocked.removeAll { $0.author == author.author }
        saveBlocked()
        // Their comments come back with the threads.
        threads = [:]
    }

    private func saveBlocked() {
        defaults.set(try? JSONEncoder().encode(blocked), forKey: Self.blockedKey)
    }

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
        if decision == .ban {
            threads = [:]
        } else if decision == .remove {
            for gameId in threads.keys { threads[gameId]?.remove(id) }
        }
    }

    /// Signed out: the next account agrees to the rules itself.
    public func reset() {
        threads = [:]
        drafts = [:]
        standing = nil
        hasAcceptedRules = false
        defaults.removeObject(forKey: Self.rulesKey)
    }
}

extension CommentsService.Conversation {
    /// The next page under what is here.
    fileprivate mutating func take(_ page: CommentsPage, shown: [GameComment]) {
        let known = Set(comments.map(\.id))
        comments += shown.filter { !known.contains($0.id) }
        count = page.count
        hasMore = page.more
        oldest = page.comments.last?.id ?? oldest
        state = .loaded
    }

    fileprivate mutating func add(_ comment: GameComment, answering target: Int?) {
        if let target {
            guard let index = comments.firstIndex(where: { $0.id == target || $0.replies.contains { $0.id == target } }) else { return }
            guard !comments[index].replies.contains(where: { $0.id == comment.id }) else { return }
            comments[index].replies.append(comment)
        } else {
            guard !comments.contains(where: { $0.id == comment.id }) else { return }
            comments.insert(comment, at: 0)
        }
        count += 1
        // Written before the thread came, or after it failed: it is one now.
        state = .loaded
    }

    fileprivate mutating func remove(_ id: Int) {
        if let index = comments.firstIndex(where: { $0.id == id }) {
            if comments[index].replies.isEmpty {
                comments.remove(at: index)
            } else {
                comments[index] = comments[index].emptied
            }
            count = max(0, count - 1)
        } else if let index = comments.firstIndex(where: { $0.replies.contains { $0.id == id } }) {
            comments[index].replies.removeAll { $0.id == id }
            if comments[index].isRemoved, comments[index].replies.isEmpty { comments.remove(at: index) }
            count = max(0, count - 1)
        }
    }
}

extension GameComment {
    /// Only the place its answers stand under.
    fileprivate var emptied: GameComment {
        GameComment(id: id, date: date, author: "", name: "", text: "", replies: replies, isRemoved: true)
    }
}
#endif
