#if canImport(SwiftData)
import Foundation
import SwiftData
import Testing
import PSNKit
import PlatinaCore
@testable import PlatinaAssistant
@testable import PlatinaStore

@MainActor
@Suite("Want the platinum: the store")
struct WishlistStoreTests {
    private let game = CatalogGame(
        conceptId: "10002694", name: "Cult of the Lamb", invariantName: "Cult of the Lamb", platforms: ["PS5"],
        titleId: "PPSA05664_00", art: [PSNGameArt(url: "https://image.api.playstation.com/a.png", type: "MASTER")]
    )

    private func lookup(difficulty: Int, hoursMin: Int) throws -> CatalogLookup {
        let json = """
        {"found": true, "game": {"npCommunicationId": "NPWR28536_00", "npServiceName": "trophy2", "platform": "PS5",
         "title": "Cult of the Lamb", "url": "https://stratege.ru/ps5/games/cult_of_the_lamb/trophies/spisok",
         "platinumPercent": 31.2, "averagePlatinumHours": 14,
         "summary": {"difficulty": \(difficulty), "hoursMin": \(hoursMin)}, "rarity": []}}
        """
        return try #require(try CatalogLookupClient.decode(Data(json.utf8)))
    }

    @Test("A game goes on the list once, with its numbers, and opens again as the same store game")
    func add() throws {
        let store = LibraryStore(container: try LibraryStore.makeContainer(inMemory: true))
        try store.addWish(game, lookup: nil, at: Date(timeIntervalSince1970: 10))
        try store.addWish(game, lookup: try lookup(difficulty: 4, hoursMin: 10), at: Date(timeIntervalSince1970: 20))

        let records = try store.context.fetch(FetchDescriptor<WishlistRecord>())
        #expect(records.count == 1)
        let record = try #require(records.first)
        #expect(record.game == game)
        #expect(record.npCommunicationId == "NPWR28536_00")
        #expect(record.estimate == PlatinumEstimate(difficulty: 4, hoursMin: 10, hoursMax: nil, averageHours: 14))
        #expect(record.addedAt == Date(timeIntervalSince1970: 10))
    }

    @Test("New numbers are written; the same ones are not")
    func update() throws {
        let store = LibraryStore(container: try LibraryStore.makeContainer(inMemory: true))
        try store.addWish(game, lookup: try lookup(difficulty: 4, hoursMin: 10), at: Date(timeIntervalSince1970: 10))
        try store.updateWish(game.id, lookup: try lookup(difficulty: 4, hoursMin: 10), at: Date(timeIntervalSince1970: 20))
        #expect(try store.wish(game.id)?.updatedAt == Date(timeIntervalSince1970: 10))
        try store.updateWish(game.id, lookup: try lookup(difficulty: 5, hoursMin: 12), at: Date(timeIntervalSince1970: 30))
        #expect(try store.wish(game.id)?.difficulty == 5)
        #expect(try store.wish(game.id)?.updatedAt == Date(timeIntervalSince1970: 30))
    }

    @Test("Removed games leave the list")
    func remove() throws {
        let store = LibraryStore(container: try LibraryStore.makeContainer(inMemory: true))
        try store.addWish(game, lookup: nil)
        try store.removeWishes([game.id])
        #expect(try store.wish(game.id) == nil)
    }
}
#endif
