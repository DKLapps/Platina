import SwiftUI
import SwiftData
import DesignTokens
import DesignSupport
import DesignComponents
import PSNKit
import PlatinaShared
import PlatinaCore
import PlatinaStore

/// "The path" (docs/domains/screens.md §3.1): the games the person goes for, the trophies almost earned, the latest trophies and sessions.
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
    @AppStorage(DisplaySettings.hiddenTrophiesKey) private var showsHiddenTrophies = false

    /// The screens the path opens.
    private enum Route: Hashable {
        case game(String)
        case trophy(String)
    }

    private var chasing: [GameRecord] {
        let ids = Set(plans.filter { $0.status == .chasing }.map(\.gameId))
        return games.filter { ids.contains($0.id) && !$0.isCompleted }
    }

    /// Close to the platinum and not chased yet: `chasing` worked out by the caller, once.
    private func closeToPlatinum(besides chasing: [GameRecord]) -> [GameRecord] {
        let shelved = Set(plans.filter { $0.status.isShelved }.map(\.gameId))
        let chasingIds = Set(chasing.map(\.id))
        return games
            .filter { $0.definedPlatinum > 0 && !$0.isPlatinumEarned && $0.progress >= 60 }
            .filter { !shelved.contains($0.id) && !chasingIds.contains($0.id) }
            .sorted { $0.progress > $1.progress }
            .prefix(3)
            .map { $0 }
    }

    /// Unearned trophies with a counter at least half full, the fullest first.
    private var almostEarned: [TrophyRecord] {
        countedTrophies
            .filter { ($0.progress?.fraction ?? 0) >= 0.5 }
            .sorted { ($0.progress?.fraction ?? 0) > ($1.progress?.fraction ?? 0) }
            .prefix(5)
            .map { $0 }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: AppSpacing.xl) {
                    SyncStatusBanner()
                    chasingSection
                    // Side by side on an iPad or a Mac window, one under another on a phone.
                    LazyVGrid(columns: AppLayout.cardColumns(), alignment: .leading, spacing: AppSpacing.xl) {
                        almostSection
                        recentSection
                        sessionsSection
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
            .task {
                // CI's hang probe: the demo opens its game from here, as a tap on its card would.
                if ScreenshotDemo.screen == .pathGame {
                    try? await Task.sleep(for: .seconds(8))
                    route = .game(ScreenshotDemo.gameId)
                }
            }
        }
    }

    // MARK: Sections

    @ViewBuilder
    private var chasingSection: some View {
        let chasing = self.chasing
        let close = closeToPlatinum(besides: chasing)
        VStack(alignment: .leading, spacing: AppSpacing.md) {
            SectionHeader(String(localized: "path.chasing.header"), systemImage: "scope")
            if chasing.isEmpty {
                if close.isEmpty {
                    EmptyState(
                        icon: "scope",
                        title: String(localized: "path.chasing.empty.title"),
                        description: String(localized: "path.chasing.empty.message"),
                        style: .compact
                    )
                }
            } else {
                CardList(chasing, layout: .grid, onOpen: { route = .game($0.id) }) { (game: GameRecord) in
                    ChasingGameCard(game: game)
                }
            }
            if !close.isEmpty {
                SectionHeader(String(localized: "path.close.header"), systemImage: "flag.checkered")
                CardList(close, layout: .grid, onOpen: { route = .game($0.id) }) { (game: GameRecord) in
                    ChasingGameCard(game: game)
                }
            }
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
                        route = .game(trophy.gameId)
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
                        .frame(maxWidth: .infinity, alignment: .leading)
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
        if !recentSessions.isEmpty {
            VStack(alignment: .leading, spacing: AppSpacing.md) {
                SectionHeader(String(localized: "path.sessions.header"), systemImage: "list.bullet.rectangle")
                CardList(recentSessions, layout: .section, onOpen: { route = .game($0.gameId) }) { (session: PlaySessionRecord) in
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
    }
}

/// A game the person goes for: its progress and what is left.
private struct ChasingGameCard: View {
    let game: GameRecord

    var body: some View {
        VStack(alignment: .leading, spacing: AppSpacing.md) {
            GameRow(game: game, status: .none, showsLeft: false)
            Text(verbatim: TrophiesLeftText.line(game))
                .font(AppTypography.caption)
                .foregroundStyle(AppColors.Text.secondary)
        }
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
        )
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
        descriptor.fetchLimit = 8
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
        descriptor.fetchLimit = 5
        return descriptor
    }
}
