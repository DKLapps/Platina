import SwiftUI
import SwiftData
import DesignTokens
import DesignSupport
import DesignComponents
import PSNKit
import PlatinaCore
import PlatinaStore

/// The person and their numbers (docs/domains/screens.md §3.7): level, the line of
/// all the trophies, platinums, months, activity, the shelf of platinum cups, the rarest trophies. Friends are behind the people button; the account and the
/// rest are in Settings (the gear).
struct ProfileView: View {
    @Environment(AppModel.self) private var app
    @Query private var profiles: [ProfileRecord]
    @Query private var games: [GameRecord]
    @Query private var plans: [GamePlanRecord]
    @State private var route: Route?
    @State private var isShowingYear = false
    /// The numbers, worked out when what they count changes, not on every pass of the screen:
    /// they read every earned trophy.
    @State private var stats: LibraryStats?
    @State private var growth: [TrophyGrowth.Period: [TrophyGrowth.Point]] = [:]

    /// The screens the profile opens.
    private enum Route: Hashable {
        case game(String)
        case trophy(String)
        case platinums
        case year
    }

    /// The latest platinums on the profile; all of them are behind the shelf's button.
    private static let shelfCount = 6

    /// What the numbers depend on: each game's earned trophies, progress and time, and the plans.
    /// A sync that changes none of them leaves the numbers as they are.
    private var statsKey: Int {
        var hasher = Hasher()
        for game in games {
            hasher.combine(game.id)
            hasher.combine(game.earned.total)
            hasher.combine(game.progress)
            hasher.combine(game.playSeconds)
        }
        for plan in plans {
            hasher.combine(plan.gameId)
            hasher.combine(plan.statusRaw)
        }
        return hasher.finalize()
    }

    private func computeStats() {
        guard let earned = try? app.store.earnedTrophies() else { return }
        let statuses = Dictionary(plans.map { ($0.gameId, $0.status) }, uniquingKeysWith: { first, _ in first })
        let stats = StatsCalculator.compute(
            games: games.map { $0.summary(status: statuses[$0.id] ?? .none) },
            trophies: earned
        )
        let dates = earned.map(\.earnedAt)
        growth = Dictionary(uniqueKeysWithValues: TrophyGrowth.Period.allCases.map {
            ($0, TrophyGrowth.points(earnedAt: dates, total: stats.earned.total, period: $0))
        })
        self.stats = stats
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: AppSpacing.xl) {
                    SyncStatusBanner()
                    if let profile = profiles.first, let stats {
                        ProfileHeader(profile: profile)
                        if stats.earned.total > 0 {
                            TrophyGrowthCard(growth: growth)
                        }
                        StatsStrip(items: [
                            .init(value: stats.platinumCount.formatted(), title: CounterLabel.platinums(stats.platinumCount)),
                            .init(value: stats.completedCount.formatted(), title: String(localized: "profile.stat.completed")),
                            .init(value: stats.earned.total.formatted(), title: CounterLabel.trophies(stats.earned.total)),
                            .init(value: PlayTimeText.hours(stats.totalPlayTime), title: CounterLabel.hours(PlayTimeText.wholeHours(stats.totalPlayTime))),
                        ])
                        StatsStrip(items: TrophyType.allCases.map { type in
                            .init(value: stats.earned[type].formatted(), title: type.metalTitle)
                        })
                        StreakCard(
                            systemImage: "flame.fill",
                            isActive: stats.currentStreak > 0,
                            title: String(localized: "profile.streak.title"),
                            subtitle: String(localized: "profile.streak.best \(stats.bestStreak)"),
                            value: stats.currentStreak.formatted(),
                            valueCaption: String(localized: "profile.streak.days")
                        )
                        FormSection {
                            UniversalRow(
                                String(localized: "year.title \(String(YearInReviewCalculator.defaultYear()))"),
                                icon: "sparkles",
                                hint: String(localized: "year.row.hint"),
                                accessory: .action { openYear(stats) }
                            )
                        }
                        // Two in a row where they fit (an iPad, a Mac window), one on a phone.
                        LazyVGrid(columns: sectionColumns, alignment: .leading, spacing: AppSpacing.xl) {
                            monthsSection(stats)
                            activitySection(stats)
                            platinumShelf(stats)
                            rarestSection(stats)
                        }
                    } else {
                        StatsStripSkeleton(count: 4)
                        StatsStripSkeleton(count: 4)
                        StreakCardSkeleton()
                    }
                }
                .screenPadding()
                .readableWidth(AppLayout.wideWidth)
                .padding(.bottom, AppSpacing.xxl)
            }
            .background(AppColors.Background.page)
            .navigationTitle(Text("profile.title"))
            .dsRefreshable { await app.sync.sync(force: true) }
            .task(id: statsKey) {
                computeStats()
                openDemoScreen()
            }
            // The cups' meshes and light, worked out before the shelf and a trophy's screen need them.
            .task { await TrophyModels.prepare(systemImages: [TrophyCupStyle.symbol]) }
            .navigationDestination(item: $route) { route in
                switch route {
                case .game(let gameId): GameView(gameId: gameId)
                case .trophy(let key): TrophyView(trophyKey: key)
                case .platinums: PlatinumsView(platinums: stats?.platinums ?? [])
                case .year: YearInReviewView()
                }
            }
            .fullScreenCover(isPresented: $isShowingYear) {
                YearStoryView(year: YearInReviewCalculator.defaultYear()) {
                    isShowingYear = false
                    route = .year
                }
            }
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    NavigationLink {
                        FriendsView()
                    } label: {
                        Label(String(localized: "friends.title"), symbol: "person.2")
                    }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    NavigationLink {
                        SettingsView()
                    } label: {
                        Label(String(localized: "settings.title"), symbol: "gearshape")
                    }
                }
            }
        }
    }

    /// The year as a story; a year with nothing earned goes to its screen, which says so.
    private func openYear(_ stats: LibraryStats) {
        let year = YearInReviewCalculator.defaultYear()
        if stats.days.keys.contains(where: { Calendar.current.component(.year, from: $0) == year }) {
            isShowingYear = true
        } else {
            route = .year
        }
    }

    /// The screenshots' demo opens a trophy or the year by itself.
    private func openDemoScreen() {
        guard let stats, !stats.platinums.isEmpty else { return }
        switch ScreenshotDemo.screen {
        case .trophy: route = stats.platinums.first.map { .trophy($0.id) }
        case .year: isShowingYear = true
        default: break
        }
    }

    // MARK: Sections

    /// The sections' columns: half a readable column at least, so a phone holds one and the wide
    /// column of an iPad or a Mac window two (a chart and its neighbour keep a phone's width).
    private var sectionColumns: [GridItem] { AppLayout.cardColumns(minimum: AppLayout.readableWidth / 2) }

    @ViewBuilder
    private func monthsSection(_ stats: LibraryStats) -> some View {
        VStack(alignment: .leading, spacing: AppSpacing.md) {
            SectionHeader(String(localized: "profile.months.header"))
            BarChart(
                dataPoints: stats.months.map(MonthPoint.point),
                series: .keyed("trophies", name: String(localized: "profile.months.series"), coloring: .solid(AppColors.accent)),
                valueFormat: .custom { Int($0).formatted() }
            )
            .padding(AppSpacing.lg)
            .cardStyle()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder
    private func activitySection(_ stats: LibraryStats) -> some View {
        VStack(alignment: .leading, spacing: AppSpacing.md) {
            SectionHeader(String(localized: "profile.activity.header"))
            CalendarHeatmap(values: stats.days, weeks: 26, color: AppColors.accent, valueFormat: .custom { Int($0).formatted() })
                .padding(AppSpacing.lg)
                .cardStyle()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder
    private func platinumShelf(_ stats: LibraryStats) -> some View {
        VStack(alignment: .leading, spacing: AppSpacing.md) {
            SectionHeader(String(localized: "profile.platinums.header"), systemImage: TrophyType.platinum.systemImage, tint: TrophyType.platinum.color) {
                if !stats.platinums.isEmpty {
                    DSButton(String(localized: "profile.platinums.all \(stats.platinums.count)"), appearance: .flat, size: .small) {
                        route = .platinums
                    }
                }
            }
            if stats.platinums.isEmpty {
                EmptyState(
                    icon: "trophy",
                    title: String(localized: "profile.platinums.empty.title"),
                    description: String(localized: "profile.platinums.empty.message"),
                    style: .compact
                )
            } else {
                TrophyShelf(
                    stats.platinums.prefix(Self.shelfCount).map(TrophyShelf.Item.init(platinum:)),
                    style: .cup,
                    onOpen: { route = .trophy($0.id) }
                )
                .padding(AppSpacing.lg)
                .cardStyle()
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder
    private func rarestSection(_ stats: LibraryStats) -> some View {
        if !stats.rarest.isEmpty {
            VStack(alignment: .leading, spacing: AppSpacing.md) {
                // The rows show each trophy's share of players; the header says once what it is.
                SectionHeader(String(localized: "profile.rarest.header"), systemImage: "sparkles")
                    .infoTip(TrophyMeta.rateInfoMessage, title: TrophyMeta.rateInfoTitle)
                CardList(stats.rarest, layout: .section, onOpen: { route = .game($0.gameId) }) { (trophy: EarnedTrophy) in
                    EarnedTrophyRow(
                        trophy: trophy,
                        title: trophy.name,
                        detail: "\(trophy.gameName) · \(TrophyMeta.rateText(trophy.earnedRate ?? 0))"
                    )
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

/// The avatar, the online id and the level with its progress.
private struct ProfileHeader: View {
    let profile: ProfileRecord

    var body: some View {
        HStack(spacing: AppSpacing.lg) {
            RemotePhoto(key: "avatar-\(profile.accountId)", url: profile.avatarURL)
                .frame(width: AppIconSize.Tile.xl, height: AppIconSize.Tile.xl)
                .clipShape(Circle())
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: AppSpacing.xs) {
                Text(verbatim: profile.onlineId ?? "")
                    .font(AppTypography.h4)
                    .foregroundStyle(AppColors.Text.primary)
                Text("profile.level \(profile.level) \(PercentText.whole(profile.levelProgress))")
                    .font(AppTypography.caption)
                    .foregroundStyle(AppColors.Text.secondary)
                LinearProgressBar(value: Double(profile.levelProgress) / 100, color: AppColors.accent, height: 6)
            }
        }
        .padding(AppSpacing.lg)
        .cardStyle()
        .accessibilityElement(children: .combine)
    }
}

/// An earned trophy in a list: its icon, a title and a line under it (two with a note).
struct EarnedTrophyRow: View {
    let trophy: EarnedTrophy
    let title: String
    let detail: String
    var note: String?

    var body: some View {
        ThumbnailRow(title: title) {
            RemotePhoto(key: "trophy-row-\(trophy.id)", url: trophy.iconURL)
                .accessibilityHidden(true)
        } details: {
            Text(verbatim: detail)
                .lineLimit(2)
            if let note {
                Text(verbatim: note)
                    .lineLimit(2)
            }
        }
        .padding(.vertical, AppSpacing.md)
        .rowDividerInset(64 + AppSpacing.md)
    }
}

/// A month of trophies as a bar of the chart.
private enum MonthPoint {
    static func point(_ month: MonthCount) -> ChartValuePoint {
        ChartValuePoint(
            label: month.month.formatted(.iso8601.year().month()),
            axisLabel: month.month.formatted(.dateTime.month(.abbreviated)),
            title: month.month.formatted(.dateTime.month(.wide).year()),
            date: month.month,
            isPartial: month.isCurrent,
            values: ["trophies": Double(month.count)]
        )
    }
}
