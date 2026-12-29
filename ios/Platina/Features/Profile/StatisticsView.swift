import SwiftUI
import SwiftData
import DesignTokens
import DesignSupport
import DesignComponents
import PlatinaCore
import PlatinaStore

/// The person's numbers and charts, one of each (docs/domains/screens.md §3.7): the hours, the finished
/// games, the trophies by month or as they added up, the days with trophies, the rarest ones; out of
/// its season, the year in review. Opens from the profile's card.
struct StatisticsView: View {
    let stats: LibraryStats

    @Environment(AppModel.self) private var app
    @State private var growth: [TrophyGrowth.Period: [TrophyGrowth.Point]] = [:]
    @State private var openedTrophy: String?
    @State private var isShowingYear = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: AppSpacing.xl) {
                counters
                section(String(localized: "stats.trophies.header")) {
                    TrophyChartCard(months: stats.months, growth: growth)
                }
                section(String(localized: "profile.streak.title")) { calendar }
                rarest
                if !YearInReviewCalculator.isSeason() {
                    YearReviewCard(year: YearInReviewCalculator.defaultYear()) { isShowingYear = true }
                }
            }
            .screenPadding()
            .readableWidth()
            .padding(.bottom, AppSpacing.xxl)
        }
        .background(AppColors.Background.page)
        .navigationTitle(Text("stats.title"))
        .task(id: stats.earned.total) {
            guard let earned = try? app.store.earnedTrophies() else { return }
            let dates = earned.map(\.earnedAt)
            growth = Dictionary(uniqueKeysWithValues: TrophyGrowth.Period.allCases.map {
                ($0, TrophyGrowth.points(earnedAt: dates, total: stats.earned.total, period: $0))
            })
        }
        .navigationDestination(item: $openedTrophy) { key in
            TrophyView(trophyKey: key)
        }
        .yearInReview(isPresented: $isShowingYear, stats: stats)
    }

    // MARK: Sections

    private var counters: some View {
        let hours = PlayTimeText.wholeHours(stats.totalPlayTime)
        let days = daysThisYear
        return StatsStrip(items: [
            .init(value: hours.formatted(), title: CounterLabel.hoursInGames(hours)),
            .init(value: stats.completedCount.formatted(), title: CounterLabel.completed(stats.completedCount)),
            .init(value: days.formatted(), title: CounterLabel.trophyDaysAYear(days)),
        ])
    }

    /// Days with a trophy over the last twelve months.
    private var daysThisYear: Int {
        guard let yearAgo = Calendar.current.date(byAdding: .year, value: -1, to: .now) else { return 0 }
        return stats.days.keys.count(where: { $0 > yearAgo })
    }

    private var calendar: some View {
        VStack(alignment: .leading, spacing: AppSpacing.md) {
            CalendarHeatmap(values: stats.days, weeks: 26, color: AppColors.accent, valueFormat: .custom { Int($0).formatted() })
            if stats.bestStreak > 1 {
                Text(verbatim: streak)
                    .font(AppTypography.caption)
                    .foregroundStyle(AppColors.Text.secondary)
            }
        }
        .padding(AppSpacing.lg)
        .cardStyle()
    }

    /// "Best streak: 10 days in a row", with the one that runs now where there is one.
    private var streak: String {
        func words(_ days: Int) -> String { "\(days.formatted()) \(CounterLabel.daysInARow(days))" }
        let best = String(localized: "stats.streak.best \(words(stats.bestStreak))")
        guard stats.currentStreak > 1 else { return best }
        return "\(best) · \(String(localized: "stats.streak.now \(words(stats.currentStreak))"))"
    }

    @ViewBuilder
    private var rarest: some View {
        if !stats.rarest.isEmpty {
            VStack(alignment: .leading, spacing: AppSpacing.md) {
                // The rows show each trophy's share of players; the header says once what it is.
                SectionHeader(String(localized: "profile.rarest.header"))
                    .infoTip(TrophyMeta.rateInfoMessage, title: TrophyMeta.rateInfoTitle)
                CardList(stats.rarest, layout: .section, onOpen: { openedTrophy = $0.id }) { (trophy: EarnedTrophy) in
                    ThumbnailRow(title: trophy.name) {
                        RemotePhoto(key: "trophy-row-\(trophy.id)", url: trophy.iconURL)
                            .accessibilityHidden(true)
                    } details: {
                        MetaLine([
                            .label(PercentText.share(trophy.earnedRate ?? 0), systemImage: trophy.type.systemImage),
                            .text(trophy.gameName),
                        ])
                    }
                    .padding(.vertical, AppSpacing.md)
                    .opensScreen(dividerInset: TrophyRow.dividerInset)
                }
            }
        }
    }

    private func section(_ title: String, @ViewBuilder content: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: AppSpacing.md) {
            SectionHeader(title)
            content()
        }
    }
}

extension View {
    /// The year as a story over the app, and the year's screen after it; a year with nothing earned
    /// goes straight to its screen, which says so.
    func yearInReview(isPresented: Binding<Bool>, stats: LibraryStats) -> some View {
        modifier(YearInReviewPresenter(isPresented: isPresented, stats: stats))
    }
}

private struct YearInReviewPresenter: ViewModifier {
    @Binding var isPresented: Bool
    let stats: LibraryStats
    @State private var isShowingStory = false
    @State private var isShowingReview = false

    func body(content: Content) -> some View {
        content
            .onChange(of: isPresented, initial: true) { _, isAsked in
                guard isAsked else { return }
                isPresented = false
                let year = YearInReviewCalculator.defaultYear()
                let hasTrophies = stats.days.keys.contains { Calendar.current.component(.year, from: $0) == year }
                if hasTrophies { isShowingStory = true } else { isShowingReview = true }
            }
            .fullScreenCover(isPresented: $isShowingStory) {
                YearStoryView(year: YearInReviewCalculator.defaultYear()) {
                    isShowingStory = false
                    isShowingReview = true
                }
            }
            .navigationDestination(isPresented: $isShowingReview) { YearInReviewView() }
    }
}
