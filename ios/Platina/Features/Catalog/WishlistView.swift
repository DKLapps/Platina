import SwiftUI
import SwiftData
import DesignTokens
import DesignSupport
import DesignComponents
import PSNKit
import PlatinaCore
import PlatinaStore

/// "Want the platinum" (docs/domains/screens.md §3.2): store games the person means to play, with
/// the platinum's difficulty and hours from Stratege, in the order they pick (the latest added,
/// the fastest, the easiest). A game opens its store card, or the person's own screen once they
/// play it. Several can be selected and taken off the list. Sits in the Games tab's detail
/// column, inside its navigation stack.
struct WishlistView: View {
    @Environment(AppModel.self) private var app
    @Query private var records: [WishlistRecord]

    @AppStorage("wishlist.sort") private var sort: WishlistSort = .added
    @State private var mode: CardListMode = .browsing
    @State private var selection: Set<String> = []
    @State private var opened: Destination?

    enum Destination: Hashable {
        case store(CatalogGame)
        case own(String)
    }

    private var byId: [String: WishlistRecord] {
        Dictionary(records.map { ($0.conceptId, $0) }, uniquingKeysWith: { first, _ in first })
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: AppSpacing.lg) {
                content
            }
            .screenPadding()
            .readableWidth()
            .padding(.bottom, AppSpacing.xxl)
        }
        .background(AppColors.Background.page)
        .navigationTitle(Text("wishlist.title"))
        .toolbar {
            if mode == .browsing, records.count > 1 {
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        Picker(selection: $sort) {
                            ForEach(WishlistSort.allCases) { sort in
                                Text(sort.title).tag(sort)
                            }
                        } label: {
                            Text("library.sort")
                        }
                    } label: {
                        Label(String(localized: "library.sort"), symbol: "arrow.up.arrow.down")
                    }
                }
            }
        }
        .cardListToolbar(
            mode: $mode,
            selection: $selection,
            allIDs: records.map(\.conceptId),
            canReorder: false,
            onDeleteSelected: removeSelected
        )
        .navigationDestination(item: $opened) { destination in
            switch destination {
            case .store(let game): CatalogGameView(game: game).id(game.id)
            case .own(let gameId): GameView(gameId: gameId).id(gameId)
            }
        }
    }

    @ViewBuilder
    private var content: some View {
        if records.isEmpty {
            EmptyState(
                icon: "star",
                title: String(localized: "wishlist.empty.title"),
                description: String(localized: "wishlist.empty.message")
            )
        } else {
            let lookup = byId
            let items = Array(lookup.values.map(\.item)).sorted(by: sort)
            CardList(items, layout: .cards, mode: mode, selection: $selection, onOpen: open) { (item: WishlistItem) in
                if let record = lookup[item.id] {
                    WishlistRow(record: record, ownedGameId: ownedGameId(record))
                        .contextMenu {
                            Button(role: .destructive) {
                                try? app.store.removeWishes([item.id])
                            } label: {
                                Label(String(localized: "wishlist.remove"), symbol: "trash")
                            }
                        }
                }
            }
        }
    }

    /// The person's own game for a game on the list, once they have played it.
    private func ownedGameId(_ record: WishlistRecord) -> String? {
        if !record.npCommunicationId.isEmpty, let owned = app.catalog.ownedGameId(listId: record.npCommunicationId) {
            return owned
        }
        return record.game.flatMap { app.catalog.ownedGameId(for: $0) }
    }

    private func open(_ item: WishlistItem) {
        guard let record = byId[item.id] else { return }
        if let owned = ownedGameId(record) {
            opened = .own(owned)
        } else if let game = record.game {
            opened = .store(game)
        }
    }

    private func removeSelected() {
        try? app.store.removeWishes(selection)
        selection = []
        mode = .browsing
    }
}

/// A game on the list: its cover and name, the platinum's difficulty and hours, and whether the
/// person plays it already.
private struct WishlistRow: View {
    let record: WishlistRecord
    let ownedGameId: String?

    var body: some View {
        ThumbnailRow(title: record.name) {
            RemotePhoto(key: "game-store-\(record.conceptId)", url: record.game?.coverURL)
        } details: {
            MetaLine(meta)
                .lineLimit(1)
        }
    }

    private var meta: [MetaItem] {
        var items: [MetaItem] = []
        let estimate = record.estimate
        if let difficulty = estimate.difficulty {
            items.append(.label(
                String(localized: "wishlist.difficulty \(difficulty.formatted(.number.precision(.fractionLength(0...1))))"),
                systemImage: "gauge.with.dots.needle.50percent"
            ))
        }
        if let hours = estimate.hoursText {
            items.append(.label(String(localized: "wishlist.hours \(hours)"), systemImage: "clock"))
        }
        if items.isEmpty, let platforms = record.game?.platforms, !platforms.isEmpty {
            items.append(.text(platforms.joined(separator: " · ")))
        }
        if ownedGameId != nil {
            items.append(.label(String(localized: "catalog.search.owned"), systemImage: "checkmark.circle.fill", tint: AppColors.Status.positiveText))
        }
        return items
    }
}

extension WishlistSort {
    var title: String {
        switch self {
        case .added: String(localized: "wishlist.sort.added")
        case .fastest: String(localized: "wishlist.sort.fastest")
        case .easiest: String(localized: "wishlist.sort.easiest")
        }
    }
}
