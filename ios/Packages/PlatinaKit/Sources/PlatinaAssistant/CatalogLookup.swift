import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// A store game's trophy list and its platinum's numbers, from Stratege.ru through Plati's server
/// (`GET /v1/catalog/stratege`, docs/assistant.md §10): Sony links a store game to its trophy
/// list only for an account that played it.
public struct CatalogLookup: Sendable, Hashable, Decodable {
    public struct Summary: Sendable, Hashable, Decodable {
        public let difficulty: Double?
        public let hoursMin: Double?
        public let hoursMax: Double?
        public let playthroughs: Int?
        public let onlineTrophies: Int?
        public let missableTrophies: Int?
        public let glitchedTrophies: Int?
        public let difficultyAffects: Bool?
    }

    public struct Rarity: Sendable, Hashable, Decodable {
        public let id: Int
        public let rate: Double
    }

    /// The trophy list: what PSN's trophy endpoints take.
    public let npCommunicationId: String
    /// `trophy2` (PS5) or `trophy` (PS4).
    public let npServiceName: String
    /// `PS5` or `PS4`: the list's console.
    public let platform: String
    public let title: String
    /// The game's page on Stratege, for the source line.
    public let url: String
    /// Of Stratege's players who have the game, %.
    public let platinumPercent: Double?
    public let averagePlatinumHours: Double?
    public let summary: Summary?
    /// PSN's share of players with each trophy, by trophy id.
    public let rarity: [Rarity]

    public var rates: [Int: Double] {
        Dictionary(rarity.map { ($0.id, $0.rate) }, uniquingKeysWith: { first, _ in first })
    }

    public var sourceURL: URL? { URL(string: url) }

    struct Answer: Decodable {
        let found: Bool
        let game: CatalogLookup?
    }
}

/// Asks Plati's server for a store game's trophy list. No signature: the lookup calls no model,
/// so it works where Plati cannot write (the Mac, the simulator).
public struct CatalogLookupClient: Sendable {
    private let baseURL: URL
    private let session: URLSession

    public init(baseURL: URL, session: URLSession = .shared) {
        self.baseURL = baseURL
        self.session = session
    }

    /// The game's list and numbers, or nil when Stratege has no page of it. `listId`: the
    /// person's own game, whose trophy list is known; only a page of that list counts.
    public func lookup(name: String, platform: String, listId: String? = nil) async throws -> CatalogLookup? {
        var components = URLComponents(url: baseURL.appending(path: "v1/catalog/stratege"), resolvingAgainstBaseURL: false)!
        components.queryItems = [URLQueryItem(name: "name", value: name), URLQueryItem(name: "platform", value: platform)]
            + (listId.map { [URLQueryItem(name: "id", value: $0)] } ?? [])
        var request = URLRequest(url: components.url!)
        request.timeoutInterval = 45
        let (data, response) = try await session.data(for: request)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard status == 200 else { throw AssistantServerError.from(status: status, body: data) }
        return try Self.decode(data)
    }

    static func decode(_ data: Data) throws -> CatalogLookup? {
        let answer = try JSONDecoder().decode(CatalogLookup.Answer.self, from: data)
        return answer.found ? answer.game : nil
    }
}
