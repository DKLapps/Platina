import Foundation
import CoreSpotlight
import OSLog
import PSNKit
import PlatinaStore

/// The person's games and trophies in the iPhone's search (Spotlight). A result opens the game,
/// or the trophy on its game's screen (`SpotlightIndex.open`).
///
/// Written after every sync, only for games that changed since the last time (a stamp per game
/// in `UserDefaults`). Hidden trophies not yet earned stay out of the index, unless the person
/// shows hidden trophies in Settings. Signing out removes everything.
@MainActor
enum SpotlightIndex {
    private static let gamesDomain = "games"
    private static let trophiesDomain = "trophies"
    private static let stampsKey = "spotlight.stamps"
    nonisolated private static let log = Logger(subsystem: "dakacom.Platina", category: "Spotlight")

    /// The run in progress: a sync during it waits for the next one.
    private static var isRunning = false
    /// Grows on sign-out: a run that started before it stops.
    private static var generation = 0

    // MARK: Writing

    /// Brings the index up to date with the store.
    static func update(store: LibraryStore) {
        guard !ScreenshotDemo.isOn, !isRunning, CSSearchableIndex.isIndexingAvailable() else { return }
        isRunning = true
        let started = generation
        Task {
            defer { isRunning = false }
            await run(store: store, generation: started)
        }
    }

    /// Removes the person's games and trophies from the search (sign-out).
    static func eraseAll() {
        generation += 1
        UserDefaults.standard.removeObject(forKey: stampsKey)
        guard CSSearchableIndex.isIndexingAvailable() else { return }
        CSSearchableIndex.default().deleteSearchableItems(
            withDomainIdentifiers: [gamesDomain, trophiesDomain]
        ) { error in
            if let error { log.error("Spotlight erase failed: \(error.localizedDescription, privacy: .public)") }
        }
    }

    private static func run(store: LibraryStore, generation started: Int) async {
        guard let games = try? store.games() else { return }
        let showsHidden = DisplaySettings.showsHiddenTrophies
        let language = AppLanguage.code
        var stamps = UserDefaults.standard.dictionary(forKey: stampsKey) as? [String: String] ?? [:]
        let index = CSSearchableIndex.default()

        // Games no longer in the library.
        let ids = Set(games.map(\.id))
        let gone = stamps.keys.filter { !ids.contains($0) }
        if !gone.isEmpty {
            do {
                try await index.deleteSearchableItems(withIdentifiers: gone.map(gameIdentifier))
                try await index.deleteSearchableItems(withDomainIdentifiers: gone.map(trophiesDomain(_:)))
                for id in gone { stamps[id] = nil }
            } catch {
                log.error("Spotlight delete failed: \(error.localizedDescription, privacy: .public)")
            }
        }

        // Every await may see a sign-out: each game is read again just before it is written.
        for id in games.map(\.id) {
            guard started == generation, let game = try? store.game(id) else { return }
            let stamp = stamp(game, showsHidden: showsHidden, language: language)
            guard stamps[id] != stamp else { continue }
            let items = [item(for: game)] + trophyItems(for: game, showsHidden: showsHidden)
            do {
                // A trophy that leaves the index (the hidden ones hidden again) goes first.
                try await index.deleteSearchableItems(withDomainIdentifiers: [trophiesDomain(id)])
                try await index.indexSearchableItems(items)
                guard started == generation else { return }
                stamps[id] = stamp
                UserDefaults.standard.set(stamps, forKey: stampsKey)
            } catch {
                log.error("Spotlight index failed: \(error.localizedDescription, privacy: .public)")
                return
            }
        }
        UserDefaults.standard.set(stamps, forKey: stampsKey)
    }

    /// What the game's items show: a change of any of it writes them again.
    private static func stamp(_ game: GameRecord, showsHidden: Bool, language: String) -> String {
        let details = game.detailsLastUpdated.map { "\($0.timeIntervalSince1970)" } ?? "-"
        return [
            game.name, game.platform, "\(game.progress)", "\(game.earned.total)", details,
            game.iconURLString ?? "", showsHidden ? "h" : "", language,
        ].joined(separator: "|")
    }

    private static func item(for game: GameRecord) -> CSSearchableItem {
        let attributes = CSSearchableItemAttributeSet(contentType: .content)
        attributes.title = game.name
        attributes.displayName = game.name
        attributes.contentDescription = String(
            localized: "spotlight.game.detail \(game.platform) \(PercentText.whole(game.progress))"
        )
        attributes.keywords = ["PlayStation", game.platform, String(localized: "spotlight.keyword.trophies")]
        attributes.lastUsedDate = game.lastPlayed ?? game.lastUpdated
        let item = CSSearchableItem(
            uniqueIdentifier: gameIdentifier(game.id),
            domainIdentifier: gamesDomain,
            attributeSet: attributes
        )
        item.expirationDate = .distantFuture
        return item
    }

    private static func trophyItems(for game: GameRecord, showsHidden: Bool) -> [CSSearchableItem] {
        game.trophies
            .filter { $0.isEarned || !$0.isHidden || showsHidden }
            .map { trophy in
                let attributes = CSSearchableItemAttributeSet(contentType: .content)
                attributes.title = trophy.name
                attributes.displayName = trophy.name
                let status = trophy.isEarned
                    ? String(localized: "spotlight.trophy.earned \(game.name) \(trophy.type.title)")
                    : String(localized: "spotlight.trophy.notEarned \(game.name) \(trophy.type.title)")
                attributes.contentDescription = trophy.detail.isEmpty ? status : "\(status)\n\(trophy.detail)"
                attributes.keywords = [game.name, trophy.type.title, String(localized: "spotlight.keyword.trophy")]
                if let earnedAt = trophy.earnedAt { attributes.lastUsedDate = earnedAt }
                let item = CSSearchableItem(
                    uniqueIdentifier: trophyIdentifier(trophy.key),
                    domainIdentifier: trophiesDomain(game.id),
                    attributeSet: attributes
                )
                item.expirationDate = .distantFuture
                return item
            }
    }

    // MARK: Opening

    /// What a result opens.
    enum Target: Equatable {
        case game(String)
        case trophy(gameId: String, key: String)
    }

    /// The result the person tapped (`CSSearchableItemActionType`).
    static func target(of activity: NSUserActivity) -> Target? {
        guard let identifier = activity.userInfo?[CSSearchableItemActivityIdentifier] as? String else { return nil }
        return target(identifier: identifier)
    }

    static func target(identifier: String) -> Target? {
        if let id = identifier.dropPrefix(gamePrefix), !id.isEmpty {
            return .game(id)
        }
        if let key = identifier.dropPrefix(trophyPrefix), let gameId = key.split(separator: "#").first {
            return .trophy(gameId: String(gameId), key: key)
        }
        return nil
    }

    private static let gamePrefix = "game:"
    private static let trophyPrefix = "trophy:"

    private static func gameIdentifier(_ id: String) -> String { gamePrefix + id }
    private static func trophyIdentifier(_ key: String) -> String { trophyPrefix + key }
    /// The trophies of one game: a domain under `trophies`, so erasing that one takes them all.
    private static func trophiesDomain(_ gameId: String) -> String { "\(trophiesDomain).\(gameId)" }
}

private extension String {
    func dropPrefix(_ prefix: String) -> String? {
        hasPrefix(prefix) ? String(dropFirst(prefix.count)) : nil
    }
}
