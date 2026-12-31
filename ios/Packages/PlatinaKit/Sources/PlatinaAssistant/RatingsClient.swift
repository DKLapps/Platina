import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
#if canImport(CryptoKit)
import CryptoKit
#endif

/// A vote for a platinum as the server takes it (`POST /v1/ratings`, docs/assistant.md §11).
public struct RatingVote: Codable, Equatable, Sendable {
    /// The game's trophy list, `NPWR…`.
    public let game: String
    public let name: String
    /// Bronze, silver and gold trophies of the base game, "30-12-4": tells a remake from its
    /// original of the same name.
    public let shape: String?
    /// 1 to 5.
    public let difficulty: Int
    public let hours: Double?

    public init(game: String, name: String, shape: String?, difficulty: Int, hours: Double?) {
        self.game = game
        self.name = String(name.prefix(200))
        self.shape = shape
        self.difficulty = difficulty
        self.hours = hours
    }
}

/// What the players say of a game's platinum, as the server sends it.
public struct RatingAnswer: Codable, Equatable, Sendable {
    public struct Hours: Codable, Equatable, Sendable {
        public let median: Double
        public let low: Double
        public let high: Double

        public init(median: Double, low: Double, high: Double) {
            self.median = median
            self.low = low
            self.high = high
        }
    }

    public let game: String
    public let count: Int
    public let average: Double?
    public let levels: [Int]?
    public let hours: Hours?

    public init(game: String, count: Int, average: Double? = nil, levels: [Int]? = nil, hours: Hours? = nil) {
        self.game = game
        self.count = count
        self.average = average
        self.levels = levels
        self.hours = hours
    }
}

/// The person's own vote as the server keeps it: for a new phone.
public struct RatingOwnVote: Codable, Equatable, Sendable {
    public let game: String
    public let difficulty: Int
    public let hours: Double?

    public init(game: String, difficulty: Int, hours: Double? = nil) {
        self.game = game
        self.difficulty = difficulty
        self.hours = hours
    }
}

/// The ratings' server. `voter`: the code of the person's account (`RatingVoter`).
public protocol RatingsTransport: Sendable {
    func ratings(of games: [String]) async throws -> [RatingAnswer]
    func vote(_ votes: [RatingVote], voter: String) async throws -> [RatingAnswer]
    func ownVotes(voter: String) async throws -> [RatingOwnVote]
    /// Takes one vote back, or all of them.
    func remove(game: String?, voter: String) async throws
}

/// Games in one request.
public let ratingsPerRequest = 50

struct RatingsWire {
    struct Votes: Encodable { let voter: String; let votes: [RatingVote] }
    struct Mine: Encodable { let voter: String }
    struct Removal: Encodable { let voter: String; let game: String? }
    struct Answers: Decodable { let ratings: [RatingAnswer] }
    struct Own: Decodable { let votes: [RatingOwnVote] }
}

#if canImport(CryptoKit)
/// The code a PSN account votes under: SHA-256 of its number, so an account has one vote for a game
/// from any phone and the number itself is not sent.
public enum RatingVoter {
    public static func code(accountId: String) -> String {
        SHA256.hash(data: Data("platina.ratings:\(accountId)".utf8)).map { String(format: "%02x", $0) }.joined()
    }
}
#endif

#if canImport(Darwin)
/// Asks Plati's server. Reading takes no signature; a vote is signed, as the builds are.
public final class RatingsClient: RatingsTransport, @unchecked Sendable {
    private let baseURL: URL
    private let session: URLSession
    private let signer: any AssistantSigner

    public init(baseURL: URL, signer: any AssistantSigner, session: URLSession = .shared) {
        self.baseURL = baseURL
        self.signer = signer
        self.session = session
    }

    public func ratings(of games: [String]) async throws -> [RatingAnswer] {
        var components = URLComponents(url: baseURL.appending(path: "v1/ratings"), resolvingAgainstBaseURL: false)!
        components.queryItems = [URLQueryItem(name: "ids", value: games.joined(separator: ","))]
        let data = try await load(URLRequest(url: components.url!))
        return try JSONDecoder().decode(RatingsWire.Answers.self, from: data).ratings
    }

    public func vote(_ votes: [RatingVote], voter: String) async throws -> [RatingAnswer] {
        let data = try await send("POST", path: "v1/ratings", body: RatingsWire.Votes(voter: voter, votes: votes))
        return try JSONDecoder().decode(RatingsWire.Answers.self, from: data).ratings
    }

    public func ownVotes(voter: String) async throws -> [RatingOwnVote] {
        let data = try await send("POST", path: "v1/ratings/mine", body: RatingsWire.Mine(voter: voter))
        return try JSONDecoder().decode(RatingsWire.Own.self, from: data).votes
    }

    public func remove(game: String?, voter: String) async throws {
        _ = try await send("DELETE", path: "v1/ratings", body: RatingsWire.Removal(voter: voter, game: game))
    }

    private func send(_ method: String, path: String, body: some Encodable) async throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        let data = try encoder.encode(body)
        do {
            return try await attempt(method, path: path, body: data)
        } catch let error as AssistantServerError where error == .attestation(reason: "unknown_key") {
            // The server forgot the key: a new one, once.
            await signer.reset()
            return try await attempt(method, path: path, body: data)
        }
    }

    private func attempt(_ method: String, path: String, body: Data) async throws -> Data {
        var request = URLRequest(url: baseURL.appending(path: path))
        request.httpMethod = method
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = body
        for (name, value) in try await signer.headers(for: body) {
            request.setValue(value, forHTTPHeaderField: name)
        }
        return try await load(request)
    }

    private func load(_ request: URLRequest) async throws -> Data {
        var request = request
        request.timeoutInterval = 30
        let (data, response) = try await session.data(for: request)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard status == 200 else { throw AssistantServerError.from(status: status, body: data) }
        return data
    }
}
#endif
