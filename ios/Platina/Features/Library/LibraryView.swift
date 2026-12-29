import SwiftUI
import SwiftData
import DesignTokens
import DesignSupport
import DesignComponents
import PSNKit
import PlatinaCore
import PlatinaStore

/// The PS5 games: shelves, an order, search (docs/domains/screens.md §3.2). On an iPad or in a Mac window
/// the list and the open game stand side by side (`NavigationSplitView`, stage 10); on a phone the
/// split view collapses into a stack, the list first.
struct LibraryView: View {
    @Environment(AppModel.self) private var app
    @Query(sort: \GameRecord.lastUpdated, order: .reverse) private var games: [GameRecord]
    @Query private var plans: [GamePlanRecord]
    @Query private var estimateRecords: [PlatinumEstimateRecord]

    /// nil: every game (the chips' "All").
    @State private var shelf: GameShelf?
    @State private var sort: GameSort = .recent
    @State private var query = ""
    @State private var openedGame: String? = ScreenshotDemo.screen?.opensGame == true ? ScreenshotDemo.openedGameId : nil
    /// A store game from the search that the person does not have.
    @State private var openedStoreGame: CatalogGame?
    /// The "Want the platinum" list in the detail column.
    @State private var showsWishlist = false
    /// What a collapsed split view (a phone) shows: the list, or the open game over it.
    @State private var compactColumn: NavigationSplitViewColumn =
        ScreenshotDemo.screen.map { $0.opensGame && $0.showsGameOnPhone } == true ? .detail : .sidebar

    private var statuses: [String: GamePlanStatus] {
        Dictionary(plans.map { ($0.gameId, $0.status) }, uniquingKeysWith: { first, _ in first })
    }

    private var estimates: [String: PlatinumEstimate] {
        Dictionary(estimateRecords.compactMap { record in record.estimate.map { (record.gameId, $0) } }, uniquingKeysWith: { first, _ in first })
    }

    private var summaries: [GameSummary] {
        let lookup = statuses
        let estimates = estimates
        return games.map { $0.summary(status: lookup[$0.id] ?? .none, estimate: estimates[$0.id]) }
    }

    var body: some View {
        NavigationSplitView(preferredCompactColumn: $compactColumn) {
            list
                // Wide enough for a row's words beside its cover and ring on an iPad.
                .navigationSplitViewColumnWidth(min: 300, ideal: 340, max: 400)
                // A tap on a trophy notification opens its game.
                .onChange(of: app.alerts.openRequest, initial: true) { _, request in
                    guard let request, request.isFresh else { return }
                    showsWishlist = false
                    openedGame = request.gameId
                    compactColumn = .detail
                }
        } detail: {
            NavigationStack {
                if ScreenshotDemo.screen == .chapter || ScreenshotDemo.screen == .chapterFailed {
                    // The App Store's screenshots of the current chapter and of every chapter.
                    ChapterView(gameId: ScreenshotDemo.gameId, chapterId: ScreenshotDemo.chapterId)
                } else if ScreenshotDemo.screen == .walkthrough {
                    WalkthroughView(gameId: ScreenshotDemo.gameId)
                } else if let openedGame {
                    // A game of its own each time: its sections, filters and loading start over.
                    GameView(gameId: openedGame)
                        .id(openedGame)
                } else if let openedStoreGame {
                    CatalogGameView(game: openedStoreGame)
                        .id(openedStoreGame.id)
                } else if showsWishlist {
                    WishlistView()
                } else {
                    EmptyState(
                        icon: "square.stack",
                        title: String(localized: "library.pick.title"),
                        description: String(localized: "library.pick.message")
                    )
                    .screenPadding()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(AppColors.Background.page)
                }
            }
            // Asked for from outside: whatever was open over the game goes.
            .id(app.alerts.openRequest?.id)
        }
    }

    private var list: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: AppSpacing.lg) {
                SyncStatusBanner()
                content
                CatalogSearchSection(query: query, onOpen: open(storeGame:))
            }
            .screenPadding()
            .readableWidth()
            .padding(.bottom, AppSpacing.xxl)
        }
        .background(AppColors.Background.page)
        .navigationTitle(Text("library.title"))
        // Always on view: under the title of a phone it hid until the list was pulled down.
        .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: Text("library.search"))
        .dsRefreshable { await app.sync.sync(force: true) }
        // The store's games for the same words, once the typing stops.
        .task(id: query) {
            try? await Task.sleep(for: Self.searchPause)
            guard !Task.isCancelled else { return }
            await app.catalog.search(query)
        }
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button(action: openWishlist) {
                    Label(String(localized: "wishlist.title"), symbol: "star")
                }
            }
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    Picker(selection: $sort) {
                        ForEach(GameSort.allCases) { sort in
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

    /// The pause in typing before the PlayStation Store is searched.
    private static let searchPause: Duration = .milliseconds(450)

    private func open(_ gameId: String) {
        showsWishlist = false
        openedStoreGame = nil
        openedGame = gameId
        compactColumn = .detail
    }

    /// A store game: the person's own screen of it when they have it, else its store card.
    private func open(storeGame: CatalogGame) {
        if let owned = app.catalog.ownedGameId(for: storeGame) {
            open(owned)
            return
        }
        showsWishlist = false
        openedGame = nil
        openedStoreGame = storeGame
        compactColumn = .detail
    }

    /// "Want the platinum": the store games the person means to play.
    private func openWishlist() {
        openedGame = nil
        openedStoreGame = nil
        showsWishlist = true
        compactColumn = .detail
    }

    @ViewBuilder
    private var content: some View {
        if games.isEmpty {
            emptyLibrary
        } else {
            let all = summaries
            let counts = all.counts()
            ChipPicker(
                options: GameShelf.allCases.filter { $0 != .all },
                selection: $shelf,
                allTitle: String(localized: "shelf.all.count \(counts[.all] ?? 0)")
            ) { shelf in
                String(localized: "shelf.chip \(shelf.title) \(counts[shelf] ?? 0)")
            }

            let visible = all.filtered(shelf: shelf ?? .all, query: query, sort: sort)
            if visible.isEmpty {
                // With a search, the store's games below answer it.
                if query.trimmingCharacters(in: .whitespacesAndNewlines).count < CatalogService.minimumTerm {
                        EmptyState(
                        icon: "line.3.horizontal.decrease.circle",
                        title: String(localized: "library.noMatches.title"),
                        description: String(localized: "library.noMatches.message")
                    )
                }
            } else {
                let byId = Dictionary(games.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
                CardList(visible, layout: .cards, onOpen: { open($0.id) }) { (summary: GameSummary) in
                    if let game = byId[summary.id] {
                        // "Quick platinums": how long the platinum still takes, by Stratege.
                        GameRow(game: game, status: summary.status, hoursLeft: sort == .quickest ? summary.hoursLeft : nil)
                    }
                }
            }
        }
    }

    @ViewBuilder
    private var emptyLibrary: some View {
        switch app.sync.status {
        case .failed(let error):
            EmptyState(
                icon: "wifi.exclamationmark",
                title: String(localized: "library.error.title"),
                description: error.userMessage,
                actionTitle: String(localized: "common.retry"),
                action: { Task { await app.sync.sync(force: true) } },
                style: .error
            )
        case .syncing:
            VStack(spacing: AppSpacing.md) {
                ChipPickerSkeleton(showsTitle: false)
                CardListSkeleton(layout: .cards, count: 5)
            }
        case .idle:
            if app.sync.lastSyncedAt == nil {
                CardListSkeleton(layout: .cards, count: 5)
            } else {
                EmptyState(
                    icon: "gamecontroller",
                    title: String(localized: "library.empty.title"),
                    description: String(localized: "library.empty.message")
                )
            }
        }
    }
}
