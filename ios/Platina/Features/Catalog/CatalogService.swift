import Foundation
import Observation
import os
import PSNKit
import PlatinaAssistant
import PlatinaStore

/// Any game of the PlayStation Store, not only the person's (docs/domains/screens.md §3.2): the
/// search under the Games tab's own results, and a store game's card. PSN finds the games and
/// gives any list's trophies; which list a store game has, and the platinum's numbers, come from
/// Stratege through Plati's server (docs/assistant.md §10). Kept in memory while the app runs:
/// PSN's requests are spared, a game opened twice is asked once.
@MainActor
@Observable
final class CatalogService {
    enum SearchState: Equatable {
        case idle
        case searching
        case loaded
        case failed(String)
    }

    /// What a store game's card shows.
    struct Details: Equatable {
        /// The trophy list and the platinum's numbers; nil when Stratege has no page of the game.
        let lookup: CatalogLookup?
        let trophies: [Trophy]
        let groups: [TrophyGroup]
    }

    enum DetailState: Equatable {
        case loading
        case loaded(Details)
        case failed(String)
    }

    private(set) var term = ""
    private(set) var results: [CatalogGame] = []
    private(set) var searchState: SearchState = .idle
    private(set) var details: [String: DetailState] = [:]

    private let client: PSNClient
    private let store: LibraryStore
    private let lookupClient: CatalogLookupClient?
    /// A PSN failure for the app: an ended session leads to sign-in.
    @ObservationIgnored var onError: ((any Error) -> Void)?
    @ObservationIgnored private var searches: [String: [CatalogGame]] = [:]

    private static let log = Logger(subsystem: "dakacom.Platina", category: "Catalog")

    /// Shortest search the store is asked for: one letter finds thousands of games.
    static let minimumTerm = 2

    init(client: PSNClient, store: LibraryStore, lookupClient: CatalogLookupClient?) {
        self.client = client
        self.store = store
        self.lookupClient = lookupClient
    }

    // MARK: Search

    /// Searches the store, once the person stops typing (the caller's task waits first).
    func search(_ raw: String) async {
        let term = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        self.term = term
        guard term.count >= Self.minimumTerm else {
            results = []
            searchState = .idle
            return
        }
        if let cached = searches[term.lowercased()] {
            results = cached
            searchState = .loaded
            return
        }
        searchState = .searching
        do {
            let found = try await client.searchCatalog(term)
            guard !Task.isCancelled, self.term == term else { return }
            searches[term.lowercased()] = found
            results = found
            searchState = .loaded
        } catch {
            guard !Task.isCancelled, self.term == term else { return }
            Self.log.error("Search failed: \(String(describing: error), privacy: .public)")
            onError?(error)
            results = []
            searchState = .failed(error.userMessage)
        }
    }

    /// The person's own game for a store game, by the title ids their played games link to.
    func ownedGameId(for game: CatalogGame) -> String? {
        guard let titleId = game.titleId,
              let lists = try? store.titleLinks()[titleId] else { return nil }
        return lists.first { (try? store.game($0)) != nil }
    }

    /// The person's own game for a trophy list, if they have it.
    func ownedGameId(listId: String) -> String? {
        (try? store.game(listId)) != nil ? listId : nil
    }

    // MARK: A store game

    func detailState(for game: CatalogGame) -> DetailState {
        details[game.id] ?? .loading
    }

    /// Finds the game's list and reads its trophies, unless it is known already (or `retry`).
    func load(_ game: CatalogGame, retry: Bool = false) async {
        if !retry, let state = details[game.id], state != .loading { return }
        details[game.id] = .loading
        do {
            let lookup = try await lookupList(of: game)
            guard let lookup else {
                details[game.id] = .loaded(Details(lookup: nil, trophies: [], groups: []))
                return
            }
            async let trophies = client.catalogTrophies(npCommunicationId: lookup.npCommunicationId, npServiceName: lookup.npServiceName)
            async let groups = client.catalogTrophyGroups(npCommunicationId: lookup.npCommunicationId, npServiceName: lookup.npServiceName)
            details[game.id] = .loaded(Details(lookup: lookup, trophies: try await trophies, groups: (try? await groups) ?? []))
        } catch {
            Self.log.error("Game failed: \(String(describing: error), privacy: .public)")
            onError?(error)
            details[game.id] = .failed(error.userMessage)
        }
    }

    /// The list on Stratege: the game's PS5 one first, then its PS4 one (the server looks under
    /// both; the platform only says where first).
    private func lookupList(of game: CatalogGame) async throws -> CatalogLookup? {
        guard let lookupClient else { return nil }
        if let found = try await lookupClient.lookup(name: game.invariantName, platform: game.mainPlatform) {
            return found
        }
        // The store's localized name, where it differs: Stratege also lists some games by it.
        guard game.name != game.invariantName else { return nil }
        return try await lookupClient.lookup(name: game.name, platform: game.mainPlatform)
    }
}
