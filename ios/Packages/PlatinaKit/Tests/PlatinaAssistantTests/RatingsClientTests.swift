import Foundation
import Testing
@testable import PlatinaAssistant

/// The ratings' wire (docs/assistant.md §11), as server/assistant/src/ratings.ts reads and sends it.
@Suite("Ratings wire")
struct RatingsClientTests {
    private func json(_ value: some Encodable) throws -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        return String(decoding: try encoder.encode(value), as: UTF8.self)
    }

    @Test("A vote goes out with what it has, and nothing for what it has not")
    func vote() throws {
        let full = RatingVote(game: "NPWR10001_00", name: "Emberfall", shape: "30-12-4", difficulty: 4, hours: 38)
        #expect(try json(RatingsWire.Votes(voter: "ab", votes: [full]))
            == #"{"voter":"ab","votes":[{"difficulty":4,"game":"NPWR10001_00","hours":38,"name":"Emberfall","shape":"30-12-4"}]}"#)
        let bare = RatingVote(game: "NPWR10001_00", name: "Emberfall", shape: nil, difficulty: 4, hours: nil)
        #expect(try json(bare) == #"{"difficulty":4,"game":"NPWR10001_00","name":"Emberfall"}"#)
        #expect(try json(RatingsWire.Removal(voter: "ab", game: nil)) == #"{"voter":"ab"}"#)
    }

    @Test("A game with few votes comes with their count alone")
    func answers() throws {
        let body = """
        {"ratings": [{"game": "NPWR10001_00", "count": 2},
          {"game": "NPWR10002_00", "count": 129, "average": 3.6, "levels": [6, 13, 32, 54, 24],
           "hours": {"median": 41, "low": 34, "high": 52.5}}]}
        """
        let ratings = try JSONDecoder().decode(RatingsWire.Answers.self, from: Data(body.utf8)).ratings
        #expect(ratings[0] == RatingAnswer(game: "NPWR10001_00", count: 2))
        #expect(ratings[1].average == 3.6)
        #expect(ratings[1].levels?.reduce(0, +) == 129)
        #expect(ratings[1].hours?.high == 52.5)
    }

    #if canImport(CryptoKit)
    @Test("An account's code is always the same, 64 hex digits, and not its number")
    func voter() {
        let code = RatingVoter.code(accountId: "7700000000000000001")
        #expect(code == RatingVoter.code(accountId: "7700000000000000001"))
        #expect(code != RatingVoter.code(accountId: "7700000000000000002"))
        #expect(code.count == 64)
        #expect(code.allSatisfy { "0123456789abcdef".contains($0) })
    }
    #endif
}
