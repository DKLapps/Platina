import Foundation

/// The person's permission to send their data to Anthropic, whose Claude Plati runs on (App Review
/// 5.1.2(i): a third-party AI gets personal data only after an explicit yes). A switch in Settings,
/// off until the person turns it on; turning it off takes the permission back at once.
public struct AIConsent: Sendable {
    /// The switch's key: a missing value is a no.
    public static let key = "plati.sendsDataToAnthropic"

    /// The switch in Settings.
    public static let stored = AIConsent { UserDefaults.standard.bool(forKey: key) }

    /// Never asked for: for tests of everything else.
    public static let given = AIConsent { true }

    private let read: @Sendable () -> Bool

    public init(_ read: @escaping @Sendable () -> Bool) {
        self.read = read
    }

    public var isGiven: Bool { read() }

    /// Another person may sign in next: they decide for themselves.
    public static func forget() {
        UserDefaults.standard.removeObject(forKey: key)
    }
}

/// The only way from the app to the server's Claude: every request that reaches it asks the
/// permission first, each call of a turn's loop included, so that a switch turned off half way
/// stops the next one. What is already built (the GETs) comes from the server's cache, without a
/// model and without the person's data, and needs none.
struct ConsentedAssistant: AssistantTransport {
    let base: any AssistantTransport
    let consent: AIConsent

    func turn(_ request: AssistantTurnRequest) -> AsyncThrowingStream<AssistantStreamEvent, Error> {
        consent.isGiven ? base.turn(request) : .refused()
    }

    func guide(_ request: GuideRequest) -> AsyncThrowingStream<GuideStreamEvent, Error> {
        consent.isGiven ? base.guide(request) : .refused()
    }

    func cachedGuide(gameId: String, language: String) async throws -> Guide? {
        try await base.cachedGuide(gameId: gameId, language: language)
    }
}

/// The walkthroughs' side of `ConsentedAssistant`.
struct ConsentedWalkthroughs: WalkthroughTransport {
    let base: any WalkthroughTransport
    let consent: AIConsent

    func walkthrough(_ request: GuideRequest) -> AsyncThrowingStream<WalkthroughStreamEvent, Error> {
        consent.isGiven ? base.walkthrough(request) : .refused()
    }

    func chapter(_ request: ChapterRequest) -> AsyncThrowingStream<WalkthroughStreamEvent, Error> {
        consent.isGiven ? base.chapter(request) : .refused()
    }

    func cachedWalkthrough(gameId: String, language: String) async throws -> Walkthrough? {
        try await base.cachedWalkthrough(gameId: gameId, language: language)
    }

    func cachedChapter(gameId: String, language: String, chapterId: String) async throws -> ChapterSteps? {
        try await base.cachedChapter(gameId: gameId, language: language, chapterId: chapterId)
    }
}

extension AssistantTransport {
    /// This transport behind the person's permission.
    public func asking(_ consent: AIConsent) -> any AssistantTransport {
        ConsentedAssistant(base: self, consent: consent)
    }
}

extension WalkthroughTransport {
    /// This transport behind the person's permission.
    public func askingForBuilds(_ consent: AIConsent) -> any WalkthroughTransport {
        ConsentedWalkthroughs(base: self, consent: consent)
    }
}

private extension AsyncThrowingStream where Failure == Error {
    /// Nothing was sent: the person has not allowed it.
    static func refused() -> AsyncThrowingStream<Element, Error> {
        AsyncThrowingStream { $0.finish(throwing: AssistantServerError.consentRequired) }
    }
}
