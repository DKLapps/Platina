#if canImport(SwiftData)
import Foundation
import Observation
import os
import PlatinaCore
import PlatinaAssistant

/// Stratege's estimate of the person's platinums to chase (docs/assistant.md §10): the library's
/// "quick platinums" order and Plati's advice on what to finish. Asked after a sync, one game at a
/// time and a few games a run, so a big library fills in over several launches without a burst
/// of requests; kept in the cache, asked again after `foundTTL` (a miss after `missTTL`).
@MainActor
@Observable
public final class PlatinumEstimateService {
    /// What the server is asked: the game's list, or nil when Stratege has no page of it.
    public typealias Lookup = @Sendable (_ name: String, _ platform: String, _ listId: String) async throws -> CatalogLookup?

    public static let foundTTL: TimeInterval = 14 * 24 * 3600
    public static let missTTL: TimeInterval = 3 * 24 * 3600
    /// Games asked at most per run.
    public static let perRun = 20

    private let store: LibraryStore
    private let lookup: Lookup?
    @ObservationIgnored private var running = false

    private static let log = Logger(subsystem: "dakacom.Platina", category: "Estimates")

    public init(store: LibraryStore, lookup: Lookup?) {
        self.store = store
        self.lookup = lookup
    }

    public convenience init(store: LibraryStore, client: CatalogLookupClient?) {
        var lookup: Lookup?
        if let client {
            lookup = { @Sendable (name: String, platform: String, listId: String) async throws -> CatalogLookup? in
                try await client.lookup(name: name, platform: platform, listId: listId)
            }
        }
        self.init(store: store, lookup: lookup)
    }

    /// The games to ask now: a platinum not earned yet, never asked or asked long enough ago;
    /// the most recently played first.
    public static func due(
        games: [GameRecord], records: [String: PlatinumEstimateRecord], now: Date, limit: Int = perRun
    ) -> [GameRecord] {
        games
            .filter { game in
                guard game.definedPlatinum > 0, !game.isPlatinumEarned else { return false }
                guard let record = records[game.id] else { return true }
                return now.timeIntervalSince(record.checkedAt) > (record.found ? foundTTL : missTTL)
            }
            .sorted { $0.lastUpdated > $1.lastUpdated }
            .prefix(limit)
            .map { $0 }
    }

    /// Asks for the games that are due. Stops at the first failure: the server or Stratege is
    /// down, the next run tries again.
    public func refresh(now: Date = .now) async {
        guard let lookup, !running else { return }
        running = true
        defer { running = false }
        guard let games = try? store.games(), let records = try? store.estimateRecords() else { return }
        for game in Self.due(games: games, records: records, now: now) {
            guard !Task.isCancelled else { return }
            let gameId = game.id
            do {
                let found = try await lookup(game.name, game.isPS4 ? "PS4" : "PS5", gameId)
                try store.saveEstimate(gameId: gameId, found: found != nil, estimate: found.map(Self.estimate), url: found?.url, at: now)
            } catch {
                Self.log.error("Estimate failed: \(String(describing: error), privacy: .public)")
                return
            }
        }
    }

    /// The platinum's difficulty and hours in a server's answer.
    public static func estimate(_ lookup: CatalogLookup) -> PlatinumEstimate {
        PlatinumEstimate(
            difficulty: lookup.summary?.difficulty,
            hoursMin: lookup.summary?.hoursMin,
            hoursMax: lookup.summary?.hoursMax,
            averageHours: lookup.averagePlatinumHours
        )
    }
}
#endif
