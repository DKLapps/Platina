#if canImport(SwiftData)
import Foundation
import Observation
import SwiftData
import PlatinaAssistant

/// How a build of a guide, a walkthrough or a chapter goes, for the anonymous statistics
/// (docs/domains/analytics.md): no game in it.
public enum BuildReport: Equatable, Sendable {
    case requested
    case ready
    /// The failure's short code.
    case failed(String)
}

/// Guides to games (docs/assistant.md §4): the stored one first, then the server's cache, then
/// a build (Stratege.ru and the web, a minute or two). A build costs money, so it runs when the
/// person asks for it or Plati needs it, never on its own.
@MainActor
@Observable
public final class GuideService {
    public enum BuildState: Equatable {
        case idle
        case building(step: String)
        case failed(String)
    }

    public private(set) var states: [String: BuildState] = [:]
    /// Bumped on every stored guide, so views reading `guide(for:)` redraw.
    public private(set) var revision = 0

    /// Called as a build starts and ends, whoever asked for it (the person or Plati).
    @ObservationIgnored public var onBuild: ((BuildReport) -> Void)?

    private let store: LibraryStore
    private let transport: (any AssistantTransport)?
    private let consent: AIConsent
    private let language: String
    private let now: () -> Date
    @ObservationIgnored private var memory: [String: Guide] = [:]
    /// Games with no stored guide, and the revision that found none: a game's screen and Plati's
    /// `list_games` ask again and again, and a fetch each time found nothing again.
    @ObservationIgnored private var missing: [String: Int] = [:]

    public init(
        store: LibraryStore, transport: (any AssistantTransport)?, language: String, consent: AIConsent = .given,
        now: @escaping () -> Date = { Date() }
    ) {
        self.store = store
        self.consent = consent
        self.transport = transport
        self.language = language
        self.now = now
    }

    public var isAvailable: Bool { transport != nil }

    public func state(for gameId: String) -> BuildState { states[gameId] ?? .idle }

    /// The stored guide of a game, if any.
    public func guide(for gameId: String) -> Guide? {
        _ = revision
        if let cached = memory[gameId] { return cached }
        if missing[gameId] == revision { return nil }
        let key = "\(gameId):\(language)"
        var descriptor = FetchDescriptor<GuideRecord>(predicate: #Predicate { $0.key == key })
        descriptor.fetchLimit = 1
        guard let record = try? store.context.fetch(descriptor).first,
              let guide = try? JSONDecoder().decode(Guide.self, from: record.json) else {
            missing[gameId] = revision
            return nil
        }
        memory[gameId] = guide
        return guide
    }

    /// The server's cached guide, if someone already built it: free, so a game's screen asks.
    public func fetchCached(gameId: String) async {
        guard guide(for: gameId) == nil, let transport else { return }
        if let guide = try? await transport.cachedGuide(gameId: gameId, language: language) {
            save(guide, gameId: gameId)
        }
    }

    /// Builds (or rebuilds) a game's guide on the server and stores it.
    @discardableResult
    public func build(gameId: String, refresh: Bool = false) async -> Guide? {
        guard let game = try? store.game(gameId) else { return nil }
        return await build(game: GuideRequest.Game(record: game), refresh: refresh)
    }

    /// Builds the guide of a game given with its trophies: a store game the person has not
    /// played (the catalog), which has no record. Stored like any guide, by its list's id.
    @discardableResult
    public func build(game: GuideRequest.Game, refresh: Bool = false) async -> Guide? {
        guard let transport else { return nil }
        let gameId = game.npCommunicationId
        if case .building = state(for: gameId) { return nil }
        guard consent.isGiven else {
            states[gameId] = .failed(WalkthroughService.noConsent)
            return nil
        }
        let request = GuideRequest(language: language, refresh: refresh, game: game)
        states[gameId] = .building(step: "start")
        onBuild?(.requested)
        let guide = await run(transport.guide(request), gameId: gameId)
        if guide != nil {
            onBuild?(.ready)
        } else if case .failed(let code) = state(for: gameId) {
            onBuild?(.failed(code))
        }
        return guide
    }

    /// Runs a build's stream, keeping its state; the guide is stored when it comes.
    private func run(_ stream: AsyncThrowingStream<GuideStreamEvent, Error>, gameId: String) async -> Guide? {
        do {
            for try await event in stream {
                switch event {
                case .progress(let step):
                    states[gameId] = .building(step: step)
                case .guide(let guide):
                    save(guide, gameId: gameId)
                    states[gameId] = .idle
                    return guide
                case .error(let code, _):
                    states[gameId] = .failed(code)
                    return nil
                }
            }
            states[gameId] = .failed("no_guide")
        } catch {
            states[gameId] = .failed(WalkthroughService.code(error))
        }
        return nil
    }

    /// The guide, built if there is none: what Plati's `get_guide` asks.
    public func guideBuildingIfNeeded(gameId: String) async -> Guide? {
        if let guide = guide(for: gameId) { return guide }
        await fetchCached(gameId: gameId)
        if let guide = guide(for: gameId) { return guide }
        return await build(gameId: gameId)
    }

    private func save(_ guide: Guide, gameId: String) {
        guard let data = try? JSONEncoder().encode(guide) else { return }
        let key = "\(gameId):\(language)"
        var descriptor = FetchDescriptor<GuideRecord>(predicate: #Predicate { $0.key == key })
        descriptor.fetchLimit = 1
        if let record = try? store.context.fetch(descriptor).first {
            record.json = data
            record.fetchedAt = now()
        } else {
            store.context.insert(GuideRecord(gameId: gameId, language: language, json: data, fetchedAt: now()))
        }
        try? store.context.save()
        memory[gameId] = guide
        revision += 1
    }
}
#endif
