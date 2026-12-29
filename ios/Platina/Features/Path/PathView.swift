import SwiftUI
import SwiftData
import DesignTokens
import DesignSupport
import DesignComponents
import PSNKit
import PlatinaShared
import PlatinaCore
import PlatinaStore

/// "The path" (docs/domains/screens.md §3.1): the person's games in a row, and under it what to do now in
/// the chosen one: how far the platinum is, where the person stopped, its chapter's steps or the
/// trophies left, those almost earned. What was done already is in the profile's journal.
struct PathView: View {
    @Environment(AppModel.self) private var app
    @Query(sort: \GameRecord.lastUpdated, order: .reverse) private var games: [GameRecord]
    @Query private var plans: [GamePlanRecord]
    /// The unearned trophies with a counter: a few dozen, where walking every game's trophies
    /// read the whole library on each pass of this screen.
    @Query(PathQueries.countedTrophies) private var countedTrophies: [TrophyRecord]
    @State private var route: Route?
    /// The game picked here, or the demo's; `lastGameId` keeps it between launches.
    @State private var pickedGameId: String? = ScreenshotDemo.pathGameId
    /// The game asked for from outside (`AppModel.pathRequest`): in the row even where it would not be.
    @State private var requestedGameId: String?
    @AppStorage("path.lastGame") private var lastGameId = ""
    @AppStorage(DisplaySettings.hiddenTrophiesKey) private var showsHiddenTrophies = false

    /// The screens the path opens.
    private enum Route: Hashable {
        case game(String)
        case trophy(String)
        case day(JournalDay.Key)
    }

    /// The chosen game's trophies with a counter shown.
    private static let almostShown = 3

    /// The row's games, in the order of `PathPlan`.
    private var pathGames: [GameRecord] {
        let statuses = Dictionary(plans.map { ($0.gameId, $0.status) }, uniquingKeysWith: { first, _ in first })
        let byId = Dictionary(games.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let ids = PathPlan.games(
            games.map { game in
                PathPlan.Game(
                    id: game.id,
                    isChasing: statuses[game.id] == .chasing,
                    isShelved: statuses[game.id]?.isShelved ?? false,
                    isPlatinumEarned: game.isPlatinumEarned,
                    isCompleted: game.isCompleted,
                    lastPlayed: game.lastPlayed ?? game.lastUpdated
                )
            },
            runningId: app.runningGameId
        )
        var games = ids.compactMap { byId[$0] }
        if let requestedGameId, !ids.contains(requestedGameId), let requested = byId[requestedGameId], !requested.isCompleted {
            games.insert(requested, at: 0)
        }
        return games
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                let pathGames = self.pathGames
                let selectedId = PathPlan.selected(in: pathGames.map(\.id), remembered: pickedGameId ?? lastGameId)
                VStack(alignment: .leading, spacing: AppSpacing.xl) {
                    SyncStatusBanner()
                    if pathGames.count > 1 {
                        PathGameChips(games: pathGames, selectedId: selectedId, onSelect: select)
                    }
                    let selected = pathGames.first { $0.id == selectedId }
                    // On an iPad or a Mac window the last play and the counters stand beside the path.
                    AdaptiveColumns {
                        chosen(selected, showsLastPlay: false)
                    } side: {
                        if let selected {
                            lastPlay(selected)
                            almostSection(selected)
                        }
                    } narrow: {
                        VStack(alignment: .leading, spacing: AppSpacing.xxl) {
                            chosen(selected, showsLastPlay: true)
                            if let selected { almostSection(selected) }
                        }
                    }
                }
                .screenPadding()
                .readableWidth(AppLayout.wideWidth)
                .padding(.bottom, AppSpacing.xxl)
            }
            .background(AppColors.Background.page)
            .navigationTitle(Text("path.title"))
            .dsRefreshable {
                await app.watchConsole(force: true)
                await app.sync.sync(force: true)
            }
            .navigationDestination(item: $route) { route in
                switch route {
                case .game(let gameId): GameView(gameId: gameId)
                case .trophy(let key): TrophyView(trophyKey: key)
                case .day(let key): JournalDayView(key: key)
                }
            }
            // "What's next" from the Control Center, in a game with no steps to go through.
            .onChange(of: app.pathRequest, initial: true) { _, request in
                guard let request, request.isFresh else { return }
                route = nil
                requestedGameId = request.gameId
                select(request.gameId)
            }
            .task {
                // CI's hang probe: the demo opens its game from here, as a tap on its card would.
                if ScreenshotDemo.screen == .pathGame {
                    try? await Task.sleep(for: .seconds(8))
                    route = .game(ScreenshotDemo.gameId)
                }
            }
        }
        // Asked for from outside: whatever was open over the path goes, so the asked game shows.
        .id(app.pathRequest?.id)
    }

    private func select(_ gameId: String) {
        pickedGameId = gameId
        lastGameId = gameId
    }

    // MARK: Sections

    @ViewBuilder
    private func chosen(_ game: GameRecord?, showsLastPlay: Bool) -> some View {
        if let game {
            PathGame(game: game, onOpenGame: { route = .game(game.id) }, onOpenTrophy: { route = .trophy($0) }) {
                if showsLastPlay { lastPlay(game) }
            }
            // Another game's rows start folded.
            .id(game.id)
        } else {
            EmptyState(
                icon: "scope",
                title: String(localized: "path.empty.title"),
                description: String(localized: "path.empty.message")
            )
        }
    }

    /// Where the person stopped, unless the game runs now.
    @ViewBuilder
    private func lastPlay(_ game: GameRecord) -> some View {
        if app.runningGameId != game.id, app.sessions.current?.gameId != game.id {
            PathLastPlay(gameId: game.id) { route = .day($0) }
                .id(game.id)
        }
    }

    @ViewBuilder
    private func almostSection(_ game: GameRecord) -> some View {
        let almost = AlmostEarned.sorted(countedTrophies)
        let own = almost.filter { $0.gameId == game.id }
        let others = almost.count - own.count
        if !almost.isEmpty {
            VStack(alignment: .leading, spacing: AppSpacing.md) {
                SectionHeader(String(localized: "path.almost.header"))
                FormSection {
                    ForEach(own.prefix(Self.almostShown)) { trophy in
                        Button {
                            route = .trophy(trophy.key)
                        } label: {
                            AlmostEarnedRow(trophy: trophy, isRevealed: showsHiddenTrophies, showsGame: false)
                        }
                        .buttonStyle(.plain)
                        // A button keeps the row's own inset to its label.
                        .rowDividerInset(TrophyRow.dividerInset)
                    }
                    if others > 0 {
                        UniversalRow(
                            String(localized: "path.almost.others \(others)"),
                            titleColor: AppColors.Text.action,
                            accessory: .navigation { AlmostEarnedView() }
                        )
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

/// The path's query. Outside the view: a `@Query` that names a static member of
/// its own view, by the property's own name, is a circular reference to newer compilers.
enum PathQueries {
    static var countedTrophies: FetchDescriptor<TrophyRecord> {
        FetchDescriptor<TrophyRecord>(predicate: #Predicate { $0.isEarned == false && $0.progressTarget != nil })
    }
}
