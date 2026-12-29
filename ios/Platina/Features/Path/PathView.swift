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
/// the chosen one, its chapter's steps or the trophies left as a list; then the trophies almost
/// earned, the latest trophies and sessions.
struct PathView: View {
    @Environment(AppModel.self) private var app
    @Query(sort: \GameRecord.lastUpdated, order: .reverse) private var games: [GameRecord]
    @Query private var plans: [GamePlanRecord]
    @Query(PathQueries.recentTrophies) private var recentTrophies: [TrophyRecord]
    @Query(PathQueries.recentSessions) private var recentSessions: [PlaySessionRecord]
    /// The unearned trophies with a counter: a few dozen, where walking every game's trophies
    /// read the whole library on each pass of this screen.
    @Query(PathQueries.countedTrophies) private var countedTrophies: [TrophyRecord]
    @State private var route: Route?
    /// The game picked here, or the demo's; `lastGameId` keeps it between launches.
    @State private var pickedGameId: String? = ScreenshotDemo.pathGameId
    @AppStorage("path.lastGame") private var lastGameId = ""
    @AppStorage(DisplaySettings.hiddenTrophiesKey) private var showsHiddenTrophies = false

    /// The screens the path opens.
    private enum Route: Hashable {
        case game(String)
        case trophy(String)
    }

    /// The latest sessions shown.
    private static let sessionsShown = 3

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
        // A game asked for from outside (`AppModel.pathRequest`) that the row would not offer.
        if let pickedGameId, !ids.contains(pickedGameId), let picked = byId[pickedGameId], !picked.isCompleted {
            games.insert(picked, at: 0)
        }
        return games
    }

    /// Unearned trophies with a counter at least half full, the fullest first.
    private var almostEarned: [TrophyRecord] {
        countedTrophies
            .filter { ($0.progress?.fraction ?? 0) >= 0.5 }
            .sorted { ($0.progress?.fraction ?? 0) > ($1.progress?.fraction ?? 0) }
            .prefix(3)
            .map { $0 }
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
                    sinceLastTime
                    // On an iPad or a Mac window the rest stands beside the path.
                    AdaptiveColumns {
                        chosen(pathGames.first { $0.id == selectedId })
                    } side: {
                        rest
                    } narrow: {
                        VStack(alignment: .leading, spacing: AppSpacing.xxl) {
                            chosen(pathGames.first { $0.id == selectedId })
                            rest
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
                }
            }
            // "What's next" from the Control Center, in a game with no steps to go through.
            .onChange(of: app.pathRequest, initial: true) { _, request in
                guard let request, request.isFresh else { return }
                route = nil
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
    }

    private func select(_ gameId: String) {
        pickedGameId = gameId
        lastGameId = gameId
    }

    // MARK: Sections

    @ViewBuilder
    private var sinceLastTime: some View {
        if let since = app.sinceLastTime, let game = games.first(where: { $0.id == since.gameId }) {
            SinceLastTimeCard(
                since: since,
                gameName: game.name,
                onNote: { app.openSinceLastTimeNote() },
                onClose: { withAnimation(AppAnimation.gentleSpring) { app.dismissSinceLastTime() } }
            )
        }
    }

    @ViewBuilder
    private func chosen(_ game: GameRecord?) -> some View {
        if let game {
            PathGame(game: game, onOpenGame: { route = .game(game.id) }, onOpenTrophy: { route = .trophy($0) })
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

    private var rest: some View {
        VStack(alignment: .leading, spacing: AppSpacing.xl) {
            almostSection
            recentSection
            sessionsSection
        }
    }

    @ViewBuilder
    private var almostSection: some View {
        let trophies = almostEarned
        if !trophies.isEmpty {
            VStack(alignment: .leading, spacing: AppSpacing.md) {
                SectionHeader(String(localized: "path.almost.header"), systemImage: "gauge.with.dots.needle.67percent")
                CardList(trophies, layout: .section) { (trophy: TrophyRecord) in
                    Button {
                        route = .trophy(trophy.key)
                    } label: {
                        AlmostEarnedRow(trophy: trophy, isRevealed: showsHiddenTrophies)
                    }
                    .buttonStyle(.plain)
                    // A button keeps the row's own inset to its label.
                    .rowDividerInset(TrophyRow.dividerInset)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    @ViewBuilder
    private var recentSection: some View {
        if !recentTrophies.isEmpty {
            VStack(alignment: .leading, spacing: AppSpacing.md) {
                SectionHeader(String(localized: "path.recent.header"), systemImage: "clock.arrow.circlepath")
                ActivityTimeline(recentTrophies) { trophy in
                    TimelineMarker(systemImage: trophy.type.systemImage, color: trophy.type.color)
                } content: { trophy in
                    Button {
                        route = .trophy(trophy.key)
                    } label: {
                        VStack(alignment: .leading, spacing: AppSpacing.xxs) {
                            Text(verbatim: trophy.name)
                                .font(AppTypography.bodyEmphasis)
                                .foregroundStyle(AppColors.Text.primary)
                            MetaLine([
                                .text(trophy.game?.name ?? ""),
                                .text(trophy.earnedAt.map { Formatting.relativeTime($0) } ?? ""),
                            ])
                            .font(AppTypography.caption)
                        }
                        .opensScreen()
                    }
                    .buttonStyle(.plain)
                }
                .padding(AppSpacing.lg)
                .cardStyle()
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    @ViewBuilder
    private var sessionsSection: some View {
        let sessions = recentSessions.filter(\.isWorthShowing).prefix(Self.sessionsShown)
        if !sessions.isEmpty {
            VStack(alignment: .leading, spacing: AppSpacing.md) {
                SectionHeader(String(localized: "path.sessions.header"), systemImage: "list.bullet.rectangle")
                CardList(Array(sessions), layout: .section, onOpen: { app.endedSession = $0 }) { (session: PlaySessionRecord) in
                    SessionRow(session: session)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

/// A trophy whose counter is at least half full: its name, whole, the game under it and the
/// counter. A hidden trophy keeps its name until it is opened, as everywhere.
private struct AlmostEarnedRow: View {
    let trophy: TrophyRecord
    let isRevealed: Bool

    private var isSpoilerHidden: Bool { trophy.isHidden && !isRevealed }

    var body: some View {
        ThumbnailRow(title: isSpoilerHidden ? String(localized: "trophy.hidden.title") : trophy.name) {
            if isSpoilerHidden {
                AchievementMedal(systemImage: PlatinaPalette.hiddenCup, color: trophy.type.color, isEarned: false, size: ThumbnailMetrics.rowImageSize)
            } else {
                RemotePhoto(key: "trophy-row-\(trophy.key)", url: trophy.iconURL)
                    .saturation(0)
                    .opacity(0.7)
                    .accessibilityHidden(true)
            }
        } details: {
            VStack(alignment: .leading, spacing: AppSpacing.xs) {
                Text(verbatim: trophy.game?.name ?? "")
                    .lineLimit(2)
                if let progress = trophy.progress {
                    TrophyCounterBar(progress: progress, color: trophy.type.color)
                }
            }
        }
        .padding(.vertical, AppSpacing.md)
        .opensScreen(dividerInset: TrophyRow.dividerInset)
    }
}

/// A finished session in a list: the game, the day, the time and the trophies it brought.
struct SessionRow: View {
    let session: PlaySessionRecord

    var body: some View {
        ItemRow(
            session.gameName,
            detail: session.summary,
            meta: [
                MetaLine([
                    .text(session.startedAt.formatted(date: .abbreviated, time: .shortened)),
                    .label(PlayTimeText.duration(session.playedSeconds), systemImage: "clock"),
                    .label(session.earnedTrophyIds.count.formatted(), systemImage: "trophy.fill"),
                ]),
            ],
            leading: .symbol("gamecontroller.fill"),
            titleLineLimit: 1
        ) {
            DisclosureChevron()
        }
    }
}

/// The path's queries with a limit. Outside the view: a `@Query` that names a static member of
/// its own view, by the property's own name, is a circular reference to newer compilers.
private enum PathQueries {
    static var recentTrophies: FetchDescriptor<TrophyRecord> {
        var descriptor = FetchDescriptor<TrophyRecord>(
            predicate: #Predicate { $0.isEarned == true },
            sortBy: [SortDescriptor(\.earnedAt, order: .reverse)]
        )
        descriptor.fetchLimit = 4
        return descriptor
    }

    static var countedTrophies: FetchDescriptor<TrophyRecord> {
        FetchDescriptor<TrophyRecord>(predicate: #Predicate { $0.isEarned == false && $0.progressTarget != nil })
    }

    static var recentSessions: FetchDescriptor<PlaySessionRecord> {
        var descriptor = FetchDescriptor<PlaySessionRecord>(
            predicate: #Predicate { $0.endedAt != nil },
            sortBy: [SortDescriptor(\.startedAt, order: .reverse)]
        )
        // More than shown: the shortest ones are left out (`isWorthShowing`).
        descriptor.fetchLimit = 20
        return descriptor
    }
}
