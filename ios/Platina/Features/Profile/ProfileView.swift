import SwiftUI
import SwiftData
import DesignTokens
import DesignSupport
import DesignComponents
import PSNKit
import PlatinaCore
import PlatinaStore

/// What the person has achieved (docs/domains/screens.md §3.7): their card with the level and the four
/// cups, the shelf of platinums, the journal, the friends, and the way to the statistics. Each number
/// is here once; the charts are on the statistics' screen. The account and the rest are in Settings
/// (the gear).
struct ProfileView: View {
    @Environment(AppModel.self) private var app
    @Query private var profiles: [ProfileRecord]
    @Query private var games: [GameRecord]
    @Query private var plans: [GamePlanRecord]
    @Query(sort: \FriendRecord.onlineId) private var friends: [FriendRecord]
    @Query(ProfileQueries.recentSessions) private var recentSessions: [PlaySessionRecord]
    @State private var route: Route?
    @State private var isShowingYear = false
    /// The numbers, worked out when what they count changes, not on every pass of the screen:
    /// they read every earned trophy.
    @State private var stats: LibraryStats?
    /// Platinums to rate, and no set gone through yet: the invitation under the shelf.
    @AppStorage(RatingInvite.doneKey) private var isRatingInviteDone = false
    @State private var hasUnrated = false
    @State private var isRating = false
    /// The journal's latest days.
    @State private var journal: [JournalDay] = []

    /// The screens the profile opens.
    private enum Route: Hashable {
        case trophy(String)
        case platinums
        case day(JournalDay.Key)
        case journal
        case friends
        case statistics
        case settings
    }

    /// The latest platinums and the journal's latest days on the profile; the rest are behind "All".
    private static let shelfCount = 3
    private static let journalCount = 3
    private static let friendsShown = 3

    /// What the numbers depend on: each game's earned trophies, progress and time, the plans and the
    /// latest sessions. A sync that changes none of them leaves the numbers as they are.
    private var statsKey: Int {
        var hasher = Hasher()
        for game in games {
            hasher.combine(game.id)
            hasher.combine(game.earned.total)
            // The trophies come after the counts, some of them syncs later.
            hasher.combine(game.detailsLastUpdated)
            hasher.combine(game.progress)
            hasher.combine(game.playSeconds)
        }
        for plan in plans {
            hasher.combine(plan.gameId)
            hasher.combine(plan.statusRaw)
        }
        for session in recentSessions { hasher.combine(session.journalSession) }
        return hasher.finalize()
    }

    private func computeStats() {
        guard let earned = try? app.store.earnedTrophies() else { return }
        let statuses = Dictionary(plans.map { ($0.gameId, $0.status) }, uniquingKeysWith: { first, _ in first })
        let days = (try? app.store.journal(earned: earned)) ?? []
        journal = Array(days.prefix(Self.journalCount))
        hasUnrated = !isRatingInviteDone && !app.ratings.deck().isEmpty
        stats = StatsCalculator.compute(
            games: games.map { $0.summary(status: statuses[$0.id] ?? .none) },
            trophies: earned
        )
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: AppSpacing.xl) {
                    SyncStatusBanner()
                    if let profile = profiles.first, let stats {
                        PlayerCard(profile: profile, earned: stats.earned, isPlus: app.pro.isPro)
                        // On an iPad or a Mac window the cards stand beside the shelf and the journal.
                        // One stack: the main column is a single view, or each one becomes a column.
                        AdaptiveColumns {
                            VStack(alignment: .leading, spacing: AppSpacing.xl) {
                                shelfSection(stats)
                                journalSection
                            }
                        } side: {
                            yearCard
                            friendsCard
                            statisticsCard(stats)
                        } narrow: {
                            VStack(alignment: .leading, spacing: AppSpacing.xl) {
                                yearCard
                                shelfSection(stats)
                                journalSection
                                friendsCard
                                statisticsCard(stats)
                            }
                        }
                    } else {
                        PlayerCardSkeleton()
                        CardListSkeleton(layout: .section, count: Self.journalCount)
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
            .navigationDestination(item: $route) { route in
                switch route {
                case .trophy(let key): TrophyView(trophyKey: key)
                case .platinums: PlatinumsView(platinums: stats?.platinums ?? [])
                case .day(let key): JournalDayView(key: key)
                case .journal: JournalView()
                case .friends: FriendsView()
                case .statistics: StatisticsView(stats: stats ?? .empty)
                case .settings: SettingsView()
                }
            }
            .yearInReview(isPresented: $isShowingYear, stats: stats ?? .empty)
            .sheet(isPresented: $isRating) {
                hasUnrated = !isRatingInviteDone && !app.ratings.deck().isEmpty
            } content: {
                RatePlatinumsView()
            }
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        route = .settings
                    } label: {
                        Label(String(localized: "settings.title"), symbol: "gearshape")
                    }
                }
            }
        }
    }

    /// The screenshots' demo opens a screen of the profile by itself.
    private func openDemoScreen() {
        guard let stats, !stats.platinums.isEmpty else { return }
        switch ScreenshotDemo.screen {
        case .trophy: route = stats.platinums.first.map { .trophy($0.id) }
        case .shelf: route = .platinums
        case .statistics: route = .statistics
        case .journal: route = .journal
        case .settings: route = .settings
        case .rateDeck: isRating = true
        case .day: route = journal.first.map { .day($0.id) }
        case let screen? where screen.isYearStory: isShowingYear = true
        default: break
        }
    }

    // MARK: Sections

    @ViewBuilder
    private var yearCard: some View {
        if YearInReviewCalculator.isSeason() {
            YearReviewCard(year: YearInReviewCalculator.defaultYear()) { isShowingYear = true }
        }
    }

    private func shelfSection(_ stats: LibraryStats) -> some View {
        VStack(alignment: .leading, spacing: AppSpacing.md) {
            SectionHeader(String(localized: "profile.platinums.header")) {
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
                PlatinumGrid(
                    platinums: Array(stats.platinums.prefix(Self.shelfCount)),
                    games: gamesById,
                    isOneRow: true
                ) { route = .trophy($0.id) }
                if hasUnrated, !isRatingInviteDone {
                    RatingInvite { isRating = true }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder
    private var journalSection: some View {
        if !journal.isEmpty {
            let games = gamesById
            VStack(alignment: .leading, spacing: AppSpacing.md) {
                SectionHeader(String(localized: "journal.title")) {
                    DSButton(String(localized: "journal.all"), appearance: .flat, size: .small) { route = .journal }
                }
                CardList(journal, layout: .section, onOpen: { route = .day($0.id) }) { (day: JournalDay) in
                    JournalRow(day: day, art: games[day.gameId]?.tileArt ?? GameArt(key: "game-\(day.gameId)", url: nil))
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private var friendsCard: some View {
        ProfileCard(
            title: String(localized: "friends.title"),
            detail: friends.isEmpty
                ? String(localized: "profile.friends.hint")
                : "\(friends.count.formatted()) \(CounterLabel.friends(friends.count))"
        ) {
            route = .friends
        } leading: {
            if friends.isEmpty {
                Icon("person.2", size: AppIconSize.lg, tint: .monochrome(AppColors.accent))
            } else {
                AvatarGroup(Array(friends.prefix(Self.friendsShown)), maxVisible: Self.friendsShown, size: AppIconSize.xxl) { friend in
                    FriendAvatar(friend: friend)
                }
            }
        }
    }

    private func statisticsCard(_ stats: LibraryStats) -> some View {
        let hours = PlayTimeText.wholeHours(stats.totalPlayTime)
        return ProfileCard(
            title: String(localized: "stats.title"),
            detail: "\(hours.formatted()) \(CounterLabel.hoursInGames(hours))"
        ) {
            route = .statistics
        } leading: {
            EmptyView()
        } trailing: {
            // The trophies by month, the best one in colour.
            MiniBars(values: stats.months.map { Double($0.count) }, height: AppIconSize.Tile.sm)
                .frame(width: Self.barsWidth)
        }
    }

    private static let barsWidth: CGFloat = 128

    private var gamesById: [String: GameRecord] {
        Dictionary(games.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
    }
}

/// Outside the view, as the path's: a `@Query` that names a static member of its own view is a
/// circular reference to newer compilers.
private enum ProfileQueries {
    /// The sessions the journal's latest days can hold.
    static var recentSessions: FetchDescriptor<PlaySessionRecord> {
        var descriptor = FetchDescriptor<PlaySessionRecord>(
            predicate: #Predicate { $0.endedAt != nil },
            sortBy: [SortDescriptor(\.startedAt, order: .reverse)]
        )
        descriptor.fetchLimit = 20
        return descriptor
    }
}
