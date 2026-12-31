import Foundation
import Testing
@testable import PlatinaAssistant

/// The comments' wire (docs/assistant.md §12), as server/assistant/src/comments.ts reads and sends it.
@Suite("Comments wire")
struct CommentsClientTests {
    @Test("A page with a removed comment, its answers, and an answer to an answer")
    func page() throws {
        let body = """
        {"count": 3, "more": true, "comments": [
          {"id": 12, "at": 1800000000500, "author": "ab", "name": "Kestrel", "platinum": true, "text": "41 h", "replies": []},
          {"id": 9, "at": 1800000000000, "removed": true, "replies": [
            {"id": 10, "at": 1800000000000, "author": "cd", "name": "Eve", "platinum": false, "text": "Yes", "to": "Bob"}]}]}
        """
        let page = try JSONDecoder().decode(CommentsPage.self, from: Data(body.utf8))
        #expect(page.count == 3)
        #expect(page.more)
        #expect(page.comments[0].hasPlatinum)
        #expect(page.comments[0].date == Date(timeIntervalSince1970: 1_800_000_000.5))
        #expect(page.comments[1].isRemoved)
        #expect(page.comments[1].replies.first?.answered == "Bob")
    }

    @Test("A comment and a removal go out with nothing for what they have not")
    func out() throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        let draft = CommentDraft(voter: "ab", name: "Kestrel", about: .init(game: "NPWR10001_00", name: "Emberfall", shape: nil), platinum: false, text: "Hi")
        #expect(String(decoding: try encoder.encode(draft), as: UTF8.self)
            == #"{"about":{"game":"NPWR10001_00","name":"Emberfall"},"name":"Kestrel","platinum":false,"text":"Hi","voter":"ab"}"#)
        #expect(String(decoding: try encoder.encode(CommentsWire.Erasure(voter: "ab", id: nil)), as: UTF8.self) == #"{"voter":"ab"}"#)
    }

    @Test("Each refusal has its own reason", arguments: [
        (422, #"{"error":"refused","reason":"words"}"#, CommentRefusal.words),
        (422, #"{"error":"refused","reason":"link"}"#, .link),
        (429, #"{"error":"limit","reason":"pause"}"#, .tooSoon),
        (429, #"{"error":"limit","reason":"day"}"#, .tooMany),
        (429, #"{"error":"limit","reason":"thread"}"#, .fullThread),
        (403, #"{"error":"banned"}"#, .banned),
        (404, #"{"error":"gone"}"#, .gone),
    ])
    func refusals(status: Int, body: String, refusal: CommentRefusal) {
        #expect(CommentRefusal.from(status: status, body: Data(body.utf8)) == refusal)
    }

    @Test("Other errors stay the server's")
    func others() {
        #expect(CommentRefusal.from(status: 500, body: Data()) == nil)
        #expect(CommentRefusal.from(status: 401, body: Data(#"{"error":"attest"}"#.utf8)) == nil)
    }

    #if canImport(CryptoKit)
    @Test("The author's code is the one the server makes")
    func author() {
        // authorCode("00…01") in server/assistant/src/comments.ts.
        #expect(CommentAuthor.code(voter: String(repeating: "0", count: 63) + "1") == "b750552313d5fc6d08e34650")
    }
    #endif
}
