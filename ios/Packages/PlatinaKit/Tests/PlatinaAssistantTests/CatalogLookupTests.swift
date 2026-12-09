import Foundation
import Testing
@testable import PlatinaAssistant

/// The server's answer for a store game (docs/assistant.md §10), as `GET /v1/catalog/stratege` sends it.
@Suite("Catalog lookup")
struct CatalogLookupTests {
    @Test("A found game: its list, the platinum's numbers, the rarity by trophy id")
    func found() throws {
        let json = """
        {"found": true, "game": {"npCommunicationId": "NPWR28536_00", "npServiceName": "trophy2", "platform": "PS5",
         "title": "Cult of the Lamb", "url": "https://stratege.ru/ps5/games/cult_of_the_lamb/trophies/spisok",
         "owners": 6846, "platinumPercent": 31.2, "averagePlatinumHours": 14,
         "summary": {"difficulty": 4, "hoursMin": 10, "hoursMax": null, "playthroughs": 1, "onlineTrophies": 0,
                     "missableTrophies": 1, "glitchedTrophies": 0, "difficultyAffects": false},
         "rarity": [{"id": 0, "rate": 9.8}, {"id": 1, "rate": 88.5}]}}
        """
        let game = try #require(try CatalogLookupClient.decode(Data(json.utf8)))
        #expect(game.npCommunicationId == "NPWR28536_00")
        #expect(game.npServiceName == "trophy2")
        #expect(game.summary?.difficulty == 4)
        #expect(game.summary?.hoursMax == nil)
        #expect(game.rates[1] == 88.5)
        #expect(game.sourceURL?.host == "stratege.ru")
    }

    @Test("Not on Stratege: nil, not an error")
    func notFound() throws {
        #expect(try CatalogLookupClient.decode(Data(#"{"found": false}"#.utf8)) == nil)
    }
}
