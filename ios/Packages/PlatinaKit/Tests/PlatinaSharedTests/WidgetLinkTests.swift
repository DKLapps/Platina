import Foundation
import Testing
@testable import PlatinaShared

@Suite("Widget links")
struct WidgetLinkTests {
    @Test("Every link reads back from its address", arguments: [
        WidgetLink.game("NPWR28536_00"), .trophy(gameId: "NPWR28536_00", trophyId: 12), .steps("NPWR28536_00"), .session,
    ])
    func roundTrip(link: WidgetLink) throws {
        #expect(WidgetLink(try #require(link.url)) == link)
    }

    @Test("Anything else is not a link", arguments: [
        "https://example.com/game?id=1", "platina://game", "platina://game?id=", "platina://trophy?id=NPWR1", "platina://nothing",
    ])
    func refused(address: String) throws {
        #expect(WidgetLink(try #require(URL(string: address))) == nil)
    }

    @Test("A snapshot written before the links still reads")
    func oldTrophy() throws {
        let old = #"{"name":"A","gameName":"B","type":"gold","earnedAt":"2026-12-01T10:00:00Z"}"#
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let trophy = try decoder.decode(WidgetSnapshot.Trophy.self, from: Data(old.utf8))
        #expect(trophy.link == nil)
    }
}
