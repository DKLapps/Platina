import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
import Testing
@testable import PSNKit

/// The store's catalog, on a real answer of the search (PSNAWP's test recording, trimmed to five
/// games and their pictures).
@Suite("Catalog")
struct CatalogTests {
    private func object(_ text: String?) throws -> [String: Any] {
        let data = Data((text ?? "").utf8)
        return try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
    }

    @Test("A search: the app's persisted query, the games with their title ids, platforms and art")
    func search() async throws {
        let transport = MockTransport { request in
            #expect(request.url?.path == "/api/graphql/v1/op")
            #expect(request.queryItems["operationName"] == "metGetContextSearchResults")
            #expect(request.value(forHTTPHeaderField: "apollographql-client-name") == "PlayStationApp-Android")
            return try Fixture.reply("catalogSearch")
        }
        let client = PSNClient(store: InMemoryTokenStore(validTokens), transport: transport, language: "ru-RU", now: { fixedNow })
        let games = try await client.searchCatalog("  GTA ")
        #expect(games.map(\.name) == [
            "Grand Theft Auto VI",
            "Grand Theft Auto V (PlayStation®5)",
            "Grand Theft Auto: The Trilogy – The Definitive Edition",
            "Red Dead Redemption 2",
            "Red Dead Redemption",
        ])
        #expect(games.map(\.titleId) == ["PPSA01547_00", "PPSA03420_00", "PPSA05804_00", "CUSA03041_00", "PPSA30528_00"])
        #expect(games[2].platforms == ["PS5", "PS4"])
        #expect(games[3].mainPlatform == "PS4")
        #expect(games[0].keyArtURL?.absoluteString.contains("1c8e3e304f0bad2d99ffed828ad460ebe5949608cb82a5dd") == true)
        #expect(games.allSatisfy { $0.coverURL != nil && $0.logoURL != nil })

        let request = try #require(transport.requests.first)
        let variables = try object(request.queryItems["variables"])
        #expect(variables["searchTerm"] as? String == "GTA")
        #expect(variables["searchContext"] as? String == "MobileUniversalSearchGame")
        let persisted = try object(request.queryItems["extensions"])["persistedQuery"] as? [String: Any]
        #expect(persisted?["sha256Hash"] as? String == PSNClient.catalogSearchHash)
    }

    @Test("An empty search asks nothing")
    func emptySearch() async throws {
        let transport = MockTransport { _ in .init(status: 500) }
        let client = PSNClient(store: InMemoryTokenStore(validTokens), transport: transport, language: "ru-RU", now: { fixedNow })
        #expect(try await client.searchCatalog("   ").isEmpty)
        #expect(transport.requestCount == 0)
    }

    @Test("A title id comes out of a product id, nothing else does")
    func titleIds() {
        #expect(CatalogGame.titleId(fromProductId: "UP1004-CUSA03041_00-REDEMPTIONFULL02") == "CUSA03041_00")
        #expect(CatalogGame.titleId(fromProductId: "10000730") == nil)
        #expect(CatalogGame.titleId(fromProductId: nil) == nil)
    }

    @Test("A list's trophies without a player: definitions only, nothing earned, no request for /users/me/")
    func trophies() async throws {
        let transport = MockTransport { request in
            let path = request.url?.path ?? ""
            #expect(!path.contains("/users/"))
            #expect(path.hasSuffix("/trophy/v1/npCommunicationIds/NPWR28536_00/trophyGroups/all/trophies"))
            #expect(request.queryItems["npServiceName"] == "trophy2")
            return try Fixture.reply("titleTrophies")
        }
        let client = PSNClient(store: InMemoryTokenStore(validTokens), transport: transport, language: "ru-RU", now: { fixedNow })
        let trophies = try await client.catalogTrophies(npCommunicationId: "NPWR28536_00", npServiceName: "trophy2")
        #expect(trophies.count == 3)
        #expect(trophies.first?.name == "Божественность")
        #expect(trophies.allSatisfy { !$0.isEarned && $0.earnedRate == nil })
    }

    @Test("A store game survives JSON: the \"Want the platinum\" list keeps it to open its card again")
    func codable() throws {
        let game = CatalogGame(
            conceptId: "10002694", name: "Культ ягнёнка", invariantName: "Cult of the Lamb", platforms: ["PS5", "PS4"],
            titleId: "PPSA05664_00", art: [PSNGameArt(url: "https://image.api.playstation.com/a.png", type: "MASTER")]
        )
        let copy = try JSONDecoder().decode(CatalogGame.self, from: JSONEncoder().encode(game))
        #expect(copy == game)
        #expect(copy.coverURL == game.coverURL)
    }
}
