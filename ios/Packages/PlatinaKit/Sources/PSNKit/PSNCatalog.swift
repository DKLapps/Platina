import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

// The PlayStation Store's catalog, for a game the person has not played (the Games tab's search,
// docs/domains/psn.md): the PlayStation App's own search, a GraphQL persisted query like Game
// Help's (PSNAWP's `search` asks the same), and the trophies of any list by its id, which PSN
// gives without a player. Which list a store game has, Sony tells only an account that played
// it: the app asks Plati's server, which reads it on Stratege (docs/assistant.md §10).

/// A game of the PlayStation Store's catalog.
public struct CatalogGame: Codable, Sendable, Hashable, Identifiable {
    public init(conceptId: String, name: String, invariantName: String, platforms: [String], titleId: String?, art: [PSNGameArt]) {
        self.conceptId = conceptId
        self.name = name
        self.invariantName = invariantName
        self.platforms = platforms
        self.titleId = titleId
        self.art = art
    }

    /// The store's concept: the game across its editions.
    public let conceptId: String
    /// In the app's language where the store has it.
    public let name: String
    /// The English name: what trophy sites call the game.
    public let invariantName: String
    /// `PS5`, `PS4`.
    public let platforms: [String]
    /// `PPSA01547_00`: the title id of the default product, from its product id
    /// (`EP1004-PPSA01547_00-GTAVIULTIMATE001`).
    public let titleId: String?
    public let art: [PSNGameArt]

    public var id: String { conceptId }
    public var isPS5: Bool { platforms.contains("PS5") }
    /// PS5 first: a game on both has its PS5 trophy list looked up first.
    public var mainPlatform: String { isPS5 ? "PS5" : "PS4" }
    public var keyArtURL: URL? { PSNGameArt.url(in: art, PSNGameArt.keyArtTypes) }
    public var logoURL: URL? { PSNGameArt.url(in: art, [PSNGameArt.logo]) }
    /// The square cover for a row: the store's master art, else its poster.
    public var coverURL: URL? { PSNGameArt.url(in: art, [PSNGameArt.master, PSNGameArt.portraitBanner, PSNGameArt.gameHubCoverArt]) }
    public var heroLayers: PSNGameArt.HeroLayers? { PSNGameArt.heroLayers(in: art) }

    /// `PPSA01547_00` out of `EP1004-PPSA01547_00-GTAVIULTIMATE001`.
    static func titleId(fromProductId id: String?) -> String? {
        guard let parts = id?.split(separator: "-"), parts.count >= 2 else { return nil }
        let title = String(parts[1])
        return title.range(of: #"^[A-Z]{4}\d{5}_\d{2}$"#, options: .regularExpression) != nil ? title : nil
    }
}

extension PSNGameArt {
    /// The store's square art.
    public static let master = "MASTER"
}

// MARK: - Requests

extension PSNClient {
    static let catalogSearchHash = "a2fbc15433b37ca7bfcd7112f741735e13268f5e9ebd5ffce51b85acc126f41d"

    /// Games of the PlayStation Store for a search, PS5 and PS4 only, in the store's order. One
    /// request: the first page (about 30 games), enough for a search as you type.
    public func searchCatalog(_ term: String) async throws -> [CatalogGame] {
        let term = term.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !term.isEmpty else { return [] }
        let data: CatalogSearchData = try await graphQL(
            "metGetContextSearchResults",
            variables: CatalogSearchVariables(searchTerm: term, searchContext: "MobileUniversalSearchGame", displayTitleLocale: language),
            hash: Self.catalogSearchHash
        )
        let domains = data.universalContextSearch?.results ?? []
        let games = domains.first { $0.domain == "MobileGames" } ?? domains.first
        return (games?.searchResults ?? []).compactMap { $0.result?.catalogGame }
    }

    /// Every trophy of a list, base game and DLC, as the game defines them: for a game the person
    /// has not played (nothing earned, no rarity: PSN gives those only to a player).
    public func catalogTrophies(npCommunicationId: String, npServiceName: String) async throws -> [Trophy] {
        let definitions = try await allTrophyDefinitions(npCommunicationId: npCommunicationId, npServiceName: npServiceName)
        return Self.merge(definitions: definitions, earnings: [])
    }

    /// The groups of a list (the base game and its DLC), for a game the person has not played.
    public func catalogTrophyGroups(npCommunicationId: String, npServiceName: String) async throws -> [TrophyGroup] {
        let response: TrophyGroupsResponse = try await get(
            "trophy/v1/npCommunicationIds/\(npCommunicationId)/trophyGroups",
            query: [URLQueryItem(name: "npServiceName", value: npServiceName)]
        )
        return response.trophyGroups
    }
}

// MARK: - Wire format

private struct CatalogSearchVariables: Encodable {
    let searchTerm: String
    let searchContext: String
    let displayTitleLocale: String
}

struct CatalogSearchData: Decodable {
    struct Context: Decodable {
        let results: [Domain]?
    }

    struct Domain: Decodable {
        let domain: String?
        let searchResults: [Item]?
    }

    struct Item: Decodable {
        let result: Result?
    }

    struct Media: Decodable {
        let role: String?
        let type: String?
        let url: String?
    }

    struct Product: Decodable {
        let id: String?
        let media: [Media]?
    }

    /// A concept, or a product on its own (a subscription, an add-on): only games with a
    /// console of the app's count.
    struct Result: Decodable {
        let __typename: String?
        let id: String?
        let name: String?
        let invariantName: String?
        let platforms: [String]?
        let media: [Media]?
        let defaultProduct: Product?

        var catalogGame: CatalogGame? {
            guard let id, let name, !name.isEmpty else { return nil }
            let platforms = (platforms ?? []).map { $0.uppercased() }.filter { $0 == "PS5" || $0 == "PS4" }
            guard !platforms.isEmpty else { return nil }
            let productId = __typename == "Product" ? id : defaultProduct?.id
            let images = (media ?? []) + (defaultProduct?.media ?? [])
            return CatalogGame(
                conceptId: id,
                name: name,
                invariantName: invariantName ?? name,
                platforms: platforms.sorted(by: >),
                titleId: CatalogGame.titleId(fromProductId: productId),
                art: images.filter { $0.type == nil || $0.type == "IMAGE" }.map { PSNGameArt(url: $0.url, type: $0.role) }
            )
        }
    }

    let universalContextSearch: Context?
}
