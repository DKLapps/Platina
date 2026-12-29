import Foundation
import Testing
@testable import PlatinaAssistant

/// The switch in Settings, turned by the test.
final class ConsentSwitch: @unchecked Sendable {
    private let lock = NSLock()
    private var value: Bool

    init(_ value: Bool) { self.value = value }

    var isOn: Bool {
        get { lock.withLock { value } }
        set { lock.withLock { value = newValue } }
    }

    var consent: AIConsent { AIConsent { self.isOn } }
}

/// The server behind the permission: counts what reached it.
private final class CountingServer: AssistantTransport, WalkthroughTransport, @unchecked Sendable {
    private let lock = NSLock()
    private var asked: [String] = []
    private var ready: [String] = []

    /// What reached the model, and what was read from the cache.
    var posts: [String] { lock.withLock { asked } }
    var gets: [String] { lock.withLock { ready } }

    private func post<Event>(_ name: String) -> AsyncThrowingStream<Event, Error> {
        lock.withLock { asked.append(name) }
        return AsyncThrowingStream { $0.finish() }
    }

    private func get(_ name: String) {
        lock.withLock { ready.append(name) }
    }

    func turn(_ request: AssistantTurnRequest) -> AsyncThrowingStream<AssistantStreamEvent, Error> { post("turn") }
    func guide(_ request: GuideRequest) -> AsyncThrowingStream<GuideStreamEvent, Error> { post("guide") }
    func walkthrough(_ request: GuideRequest) -> AsyncThrowingStream<WalkthroughStreamEvent, Error> { post("walkthrough") }
    func chapter(_ request: ChapterRequest) -> AsyncThrowingStream<WalkthroughStreamEvent, Error> { post("chapter") }

    func cachedGuide(gameId: String, language: String) async throws -> Guide? { get("guide"); return nil }
    func cachedWalkthrough(gameId: String, language: String) async throws -> Walkthrough? { get("walkthrough"); return nil }
    func cachedChapter(gameId: String, language: String, chapterId: String) async throws -> ChapterSteps? { get("chapter"); return nil }
}

@Suite("The permission to send data to Anthropic")
struct AIConsentTests {
    private static let game = GuideRequest.Game(
        npCommunicationId: "NPWR1", name: "Emberfall", platform: "PS5", trophySetVersion: "01.00", trophies: []
    )

    /// Sends one of each request that reaches the model; how many were refused.
    private func sendAll(_ server: CountingServer, _ consent: AIConsent) async -> Int {
        let assistant = server.asking(consent), walkthroughs = server.askingForBuilds(consent)
        var refused = 0
        func drain<Event>(_ stream: AsyncThrowingStream<Event, Error>) async {
            do {
                for try await _ in stream {}
            } catch {
                #expect(error as? AssistantServerError == .consentRequired)
                refused += 1
            }
        }
        await drain(assistant.turn(AssistantTurnRequest(language: "ru", messages: [])))
        await drain(assistant.guide(GuideRequest(language: "ru", refresh: false, game: Self.game)))
        await drain(walkthroughs.walkthrough(GuideRequest(language: "ru", refresh: false, game: Self.game)))
        await drain(walkthroughs.chapter(ChapterRequest(language: "ru", refresh: false, game: Self.game, chapterId: "c1")))
        return refused
    }

    @Test("Nothing reaches the model before the permission, everything after it, nothing once it is taken back")
    func gate() async {
        let server = CountingServer()
        let setting = ConsentSwitch(false)
        #expect(await sendAll(server, setting.consent) == 4)
        #expect(server.posts.isEmpty)

        setting.isOn = true
        #expect(await sendAll(server, setting.consent) == 0)
        #expect(server.posts == ["turn", "guide", "walkthrough", "chapter"])

        setting.isOn = false
        #expect(await sendAll(server, setting.consent) == 4)
        #expect(server.posts.count == 4)
    }

    @Test("What is already built opens without the permission")
    func cached() async throws {
        let server = CountingServer()
        let consent = ConsentSwitch(false).consent
        _ = try await server.asking(consent).cachedGuide(gameId: "NPWR1", language: "ru")
        _ = try await server.askingForBuilds(consent).cachedWalkthrough(gameId: "NPWR1", language: "ru")
        _ = try await server.askingForBuilds(consent).cachedChapter(gameId: "NPWR1", language: "ru", chapterId: "c1")
        #expect(server.gets == ["guide", "walkthrough", "chapter"])
        #expect(server.posts.isEmpty)
    }

    @Test("A person who never touched the switch has not agreed")
    func offByDefault() {
        AIConsent.forget()
        #expect(!AIConsent.stored.isGiven)
        UserDefaults.standard.set(true, forKey: AIConsent.key)
        #expect(AIConsent.stored.isGiven)
        AIConsent.forget()
        #expect(!AIConsent.stored.isGiven)
    }
}
