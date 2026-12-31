import Foundation
#if canImport(CryptoKit)
import CryptoKit
#endif

/// A player's comment on a game, as the server sends it (`GET /v1/comments`, docs/assistant.md §12).
public struct GameComment: Decodable, Equatable, Sendable, Identifiable {
    public let id: Int
    public let date: Date
    /// Taken away, with answers left under it: the rest says nothing.
    public let isRemoved: Bool
    /// The writer's code (`CommentAuthor`): the person's own comments and the blocked are known by it.
    public let author: String
    public let name: String
    public let hasPlatinum: Bool
    public let text: String
    /// A reply to a reply: whom it answers.
    public let answered: String?
    public var replies: [GameComment]

    public init(
        id: Int, date: Date, author: String, name: String, hasPlatinum: Bool = false, text: String,
        answered: String? = nil, replies: [GameComment] = [], isRemoved: Bool = false
    ) {
        self.id = id
        self.date = date
        self.author = author
        self.name = name
        self.hasPlatinum = hasPlatinum
        self.text = text
        self.answered = answered
        self.replies = replies
        self.isRemoved = isRemoved
    }

    private enum Key: String, CodingKey {
        case id, at, removed, author, name, platinum, text, to, replies
    }

    public init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: Key.self)
        id = try values.decode(Int.self, forKey: .id)
        date = Date(timeIntervalSince1970: try values.decode(Double.self, forKey: .at) / 1000)
        isRemoved = try values.decodeIfPresent(Bool.self, forKey: .removed) ?? false
        author = try values.decodeIfPresent(String.self, forKey: .author) ?? ""
        name = try values.decodeIfPresent(String.self, forKey: .name) ?? ""
        hasPlatinum = try values.decodeIfPresent(Bool.self, forKey: .platinum) ?? false
        text = try values.decodeIfPresent(String.self, forKey: .text) ?? ""
        answered = try values.decodeIfPresent(String.self, forKey: .to)
        replies = try values.decodeIfPresent([GameComment].self, forKey: .replies) ?? []
    }
}

/// A page of a game's comments, the newest first.
public struct CommentsPage: Decodable, Equatable, Sendable {
    /// Of all of them, replies too.
    public let count: Int
    public let comments: [GameComment]
    /// There are older ones: asked with `before` the last one's id.
    public let more: Bool

    public init(count: Int, comments: [GameComment], more: Bool = false) {
        self.count = count
        self.comments = comments
        self.more = more
    }
}

/// A comment as it goes to the server.
public struct CommentDraft: Encodable, Equatable, Sendable {
    /// The game, as in a vote (`RatingVote`): its lists on PS4 and PS5 have one thread.
    public struct Game: Encodable, Equatable, Sendable {
        public let game: String
        public let name: String
        public let shape: String?

        public init(game: String, name: String, shape: String?) {
            self.game = game
            self.name = String(name.prefix(200))
            self.shape = shape
        }
    }

    public let voter: String
    /// The PSN ID the others see.
    public let name: String
    public let about: Game
    public let platinum: Bool
    public let text: String
    /// The comment it answers.
    public let to: Int?

    public init(voter: String, name: String, about: Game, platinum: Bool, text: String, to: Int? = nil) {
        self.voter = voter
        self.name = name
        self.about = about
        self.platinum = platinum
        self.text = text
        self.to = to
    }
}

/// Why a comment is reported. `block`: the person hid its author.
public enum CommentReport: String, Codable, Sendable, CaseIterable {
    case spam, abuse, spoiler, other, block
}

/// What the server says of the person: may they write, do they decide on reports, and how many wait.
public struct CommentStanding: Decodable, Equatable, Sendable {
    public let banned: Bool
    public let moderator: Bool
    public let waiting: Int?

    public init(banned: Bool = false, moderator: Bool = false, waiting: Int? = nil) {
        self.banned = banned
        self.moderator = moderator
        self.waiting = waiting
    }
}

/// A reported comment, for the moderator.
public struct ReportedComment: Decodable, Equatable, Sendable, Identifiable {
    public let id: Int
    public let at: Double
    public let game: String
    public let gameName: String
    public let name: String
    public let text: String
    /// Two people's reports hide it until the moderator decides.
    public let hidden: Bool
    public let reasons: [String: Int]

    public var date: Date { Date(timeIntervalSince1970: at / 1000) }

    public init(id: Int, at: Double, game: String, gameName: String, name: String, text: String, hidden: Bool, reasons: [String: Int]) {
        self.id = id
        self.at = at
        self.game = game
        self.gameName = gameName
        self.name = name
        self.text = text
        self.hidden = hidden
        self.reasons = reasons
    }
}

public enum CommentDecision: String, Encodable, Sendable {
    case keep, remove
    /// Everything the author wrote goes, and they write no more.
    case ban
}

/// Why the server did not take a comment.
public enum CommentRefusal: Error, Equatable, Sendable {
    case words, link, long, empty
    /// Written too soon after the last one, or too many a day.
    case tooSoon, tooMany
    /// The comment it answers has as many answers as one takes.
    case fullThread
    case banned
    /// What it answers is gone.
    case gone

    private struct Body: Decodable {
        let error: String
        let reason: String?
    }

    static func from(status: Int, body: Data) -> CommentRefusal? {
        let parsed = try? JSONDecoder().decode(Body.self, from: body)
        switch (status, parsed?.error, parsed?.reason) {
        case (422, _, "words"): return .words
        case (422, _, "link"): return .link
        case (422, _, "long"): return .long
        case (422, _, _): return .empty
        case (429, _, "pause"): return .tooSoon
        case (429, _, "thread"): return .fullThread
        case (429, _, _): return .tooMany
        case (403, "banned", _): return .banned
        case (404, "gone", _): return .gone
        default: return nil
        }
    }
}

/// The comments' server. `voter`: the code of the person's account (`RatingVoter`).
public protocol CommentsTransport: Sendable {
    /// Another console's list of the game finds the thread by its name and trophies.
    func comments(of game: CommentDraft.Game, before: Int?) async throws -> CommentsPage
    func write(_ draft: CommentDraft) async throws -> GameComment
    /// Takes the person's one comment back, or all of them.
    func erase(id: Int?, voter: String) async throws
    func report(id: Int, reason: CommentReport, voter: String) async throws
    /// The author's replies may come as pushes again.
    func unblock(author: String, voter: String) async throws
    func standing(voter: String, name: String) async throws -> CommentStanding
    func reported(voter: String, name: String) async throws -> [ReportedComment]
    func decide(id: Int, _ decision: CommentDecision, voter: String, name: String) async throws
}

struct CommentsWire {
    struct Written: Decodable { let comment: GameComment }
    struct Erasure: Encodable { let voter: String; let id: Int? }
    struct Report: Encodable { let voter: String; let id: Int; let reason: CommentReport }
    struct Unblock: Encodable { let voter: String; let author: String }
    struct Me: Encodable { let voter: String; let name: String }
    struct Queue: Decodable { let reports: [ReportedComment] }
    struct Decision: Encodable { let voter: String; let name: String; let id: Int; let action: CommentDecision }
}

#if canImport(CryptoKit)
/// The code the others know a writer by: the server makes the same (server/assistant/src/comments.ts).
public enum CommentAuthor {
    public static func code(voter: String) -> String {
        SHA256.hash(data: Data("platina.comments:\(voter)".utf8)).prefix(12).map { String(format: "%02x", $0) }.joined()
    }
}
#endif

#if canImport(Darwin)
public final class CommentsClient: CommentsTransport, Sendable {
    private let requests: SignedRequests

    public init(baseURL: URL, signer: any AssistantSigner, session: URLSession = .shared) {
        requests = SignedRequests(baseURL: baseURL, signer: signer, session: session) { CommentRefusal.from(status: $0, body: $1) }
    }

    public func comments(of game: CommentDraft.Game, before: Int?) async throws -> CommentsPage {
        var query = ["game": game.game]
        if let shape = game.shape { query.merge(["name": game.name, "shape": shape]) { $1 } }
        if let before { query["before"] = String(before) }
        return try JSONDecoder().decode(CommentsPage.self, from: try await requests.get("v1/comments", query: query))
    }

    public func write(_ draft: CommentDraft) async throws -> GameComment {
        let data = try await requests.send("POST", path: "v1/comments", body: draft)
        return try JSONDecoder().decode(CommentsWire.Written.self, from: data).comment
    }

    public func erase(id: Int?, voter: String) async throws {
        _ = try await requests.send("DELETE", path: "v1/comments", body: CommentsWire.Erasure(voter: voter, id: id))
    }

    public func report(id: Int, reason: CommentReport, voter: String) async throws {
        _ = try await requests.send("POST", path: "v1/comments/report", body: CommentsWire.Report(voter: voter, id: id, reason: reason))
    }

    public func unblock(author: String, voter: String) async throws {
        _ = try await requests.send("POST", path: "v1/comments/unblock", body: CommentsWire.Unblock(voter: voter, author: author))
    }

    public func standing(voter: String, name: String) async throws -> CommentStanding {
        let data = try await requests.send("POST", path: "v1/comments/me", body: CommentsWire.Me(voter: voter, name: name))
        return try JSONDecoder().decode(CommentStanding.self, from: data)
    }

    public func reported(voter: String, name: String) async throws -> [ReportedComment] {
        let data = try await requests.send("POST", path: "v1/comments/queue", body: CommentsWire.Me(voter: voter, name: name))
        return try JSONDecoder().decode(CommentsWire.Queue.self, from: data).reports
    }

    public func decide(id: Int, _ decision: CommentDecision, voter: String, name: String) async throws {
        _ = try await requests.send("POST", path: "v1/comments/decide", body: CommentsWire.Decision(voter: voter, name: name, id: id, action: decision))
    }
}
#endif
