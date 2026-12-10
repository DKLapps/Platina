import SwiftUI
import DesignTokens
import DesignSupport
import DesignComponents
import PSNKit

/// Under the Games tab's own results while the person searches: the PlayStation Store's games
/// for the same words, PS5 and PS4 (docs/domains/screens.md §3.2). `LibraryView` asks the store
/// once the typing stops.
struct CatalogSearchSection: View {
    let query: String
    let onOpen: (CatalogGame) -> Void
    @Environment(AppModel.self) private var app

    var body: some View {
        let catalog = app.catalog
        let isActive = query.trimmingCharacters(in: .whitespacesAndNewlines).count >= CatalogService.minimumTerm
        Group {
            if isActive {
                VStack(alignment: .leading, spacing: AppSpacing.md) {
                    SectionHeader(String(localized: "catalog.search.header"), systemImage: "magnifyingglass")
                    switch catalog.searchState {
                    case .idle, .searching:
                        CardListSkeleton(layout: .cards, count: 3)
                    case .failed(let message):
                        StatusBanner(message, status: .warning) {
                            Task { await catalog.search(query) }
                        }
                    case .loaded:
                        if catalog.results.isEmpty {
                            Text("catalog.search.empty")
                                .font(AppTypography.bodySmall)
                                .foregroundStyle(AppColors.Text.secondary)
                        } else {
                            CardList(catalog.results, layout: .cards, onOpen: onOpen) { (game: CatalogGame) in
                                CatalogGameRow(game: game, isOwned: catalog.ownedGameId(for: game) != nil)
                            }
                        }
                    }
                }
            }
        }
    }
}

/// A store game in the search: its cover, name and consoles, and whether the person has it.
private struct CatalogGameRow: View {
    let game: CatalogGame
    let isOwned: Bool

    var body: some View {
        ThumbnailRow(title: game.name) {
            RemotePhoto(key: "game-store-\(game.id)", url: game.coverURL)
        } details: {
            MetaLine(meta)
                .lineLimit(1)
        }
    }

    private var meta: [MetaItem] {
        var items: [MetaItem] = [.text(game.platforms.joined(separator: " · "))]
        if isOwned {
            items.append(.label(String(localized: "catalog.search.owned"), systemImage: "checkmark.circle.fill", tint: AppColors.Status.positiveText))
        }
        return items
    }
}
