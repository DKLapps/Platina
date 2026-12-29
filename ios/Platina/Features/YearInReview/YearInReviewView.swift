import SwiftUI
import SwiftData
import DesignTokens
import DesignSupport
import DesignComponents
import PSNKit
import PlatinaCore
import PlatinaStore

/// One year of trophies (docs/domains/screens.md §3.7, "Итоги года"): the platinums, the
/// trophies, the games, the hours in new games, the best month, the rarest trophy, the longest
/// game; a picture of it for Stories. Opens from the end of the year's story (`YearStoryView`), which
/// plays again from here, any year of them.
struct YearInReviewView: View {
    @Environment(AppModel.self) private var app
    @Query private var games: [GameRecord]
    @Query private var profiles: [ProfileRecord]
    @State private var year = YearInReviewCalculator.defaultYear()
    @State private var trophies: [EarnedTrophy]?
    @State private var isSharing = false
    @State private var isShowingStory = false
    @State private var openedGame: String?
    @State private var openedTrophy: String?

    /// What the review depends on: the earned trophies of each game and its time.
    private var loadKey: Int {
        var hasher = Hasher()
        for game in games {
            hasher.combine(game.id)
            hasher.combine(game.earned.total)
            hasher.combine(game.playSeconds)
        }
        return hasher.finalize()
    }

    private var review: YearInReview? {
        guard let trophies else { return nil }
        return YearInReviewCalculator.compute(
            year: year,
            games: games.map(\.yearReview),
            trophies: trophies
        )
    }

    private var years: [Int] {
        YearInReviewCalculator.years(trophies: trophies ?? [])
    }

    var body: some View {
        let review = review
        ScrollView {
            VStack(alignment: .leading, spacing: AppSpacing.xl) {
                if let review {
                    if review.isEmpty {
                        EmptyState(
                            icon: "sparkles",
                            title: String(localized: "year.empty.title \(String(review.year))"),
                            description: String(localized: "year.empty.message")
                        )
                    } else {
                        content(review)
                    }
                } else {
                    StatsStripSkeleton(count: 4)
                    StatsStripSkeleton(count: 4)
                    ThumbnailRowSkeleton()
                }
            }
            .screenPadding()
            .readableWidth()
            .padding(.bottom, AppSpacing.xxl)
        }
        .background(AppColors.Background.page)
        .navigationTitle(Text("year.title \(String(year))"))
        .task(id: loadKey) { trophies = try? app.store.earnedTrophies() }
        .navigationDestination(item: $openedTrophy) { key in
            TrophyView(trophyKey: key)
        }
        .navigationDestination(item: $openedGame) { gameId in
            GameView(gameId: gameId)
        }
        .toolbar {
            if years.count > 1 {
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        Picker(String(localized: "year.picker"), selection: $year) {
                            ForEach(years, id: \.self) { year in
                                Text(verbatim: String(year)).tag(year)
                            }
                        }
                    } label: {
                        Label(String(localized: "year.picker"), symbol: "calendar")
                    }
                }
            }
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    isSharing = true
                } label: {
                    Label(String(localized: "game.share"), symbol: "square.and.arrow.up")
                }
                .disabled(review?.isEmpty ?? true)
            }
        }
        .sheet(isPresented: $isSharing) {
            if let review {
                YearShareSheet(review: review, onlineId: profiles.first?.onlineId, games: games)
            }
        }
        .fullScreenCover(isPresented: $isShowingStory) {
            YearStoryView(year: year)
        }
    }

    @ViewBuilder
    private func content(_ review: YearInReview) -> some View {
        DSButton(String(localized: "year.story.play"), systemImage: "play.fill", appearance: .secondary, fullWidth: true) {
            isShowingStory = true
        }
        StatsStrip(items: [
            .init(value: review.earned.platinum.formatted(), title: CounterLabel.platinums(review.earned.platinum)),
            .init(value: review.earned.total.formatted(), title: CounterLabel.trophies(review.earned.total)),
            .init(value: review.gameCount.formatted(), title: CounterLabel.games(review.gameCount)),
            .init(
                value: PlayTimeText.hours(review.newGameHours),
                title: String(localized: "year.stat.newHours"),
                info: String(localized: "year.stat.newHours.info"),
                infoTitle: String(localized: "year.stat.newHours.infoTitle")
            ),
        ])
        StatsStrip(items: TrophyType.allCases.map { type in
            .init(value: review.earned[type].formatted(), title: type.metalTitle)
        })

        if let month = review.bestMonth {
            VStack(alignment: .leading, spacing: AppSpacing.md) {
                SectionHeader(String(localized: "year.bestMonth.header"), systemImage: "chart.bar.fill")
                VStack(alignment: .leading, spacing: AppSpacing.md) {
                    Text("year.bestMonth.value \(YearText.month(month.month)) \(month.count)")
                        .font(AppTypography.bodyEmphasis)
                        .foregroundStyle(AppColors.Text.primary)
                    BarChart(
                        dataPoints: review.months.map(YearText.point),
                        series: .keyed("trophies", name: String(localized: "profile.months.series"), coloring: .solid(AppColors.accent)),
                        valueFormat: .custom { Int($0).formatted() }
                    )
                }
                .padding(AppSpacing.lg)
                .cardStyle()
            }
        }

        if let rarest = review.rarest {
            VStack(alignment: .leading, spacing: AppSpacing.md) {
                SectionHeader(String(localized: "year.rarest.header"), systemImage: "sparkles")
                    .infoTip(TrophyMeta.rateInfoMessage, title: TrophyMeta.rateInfoTitle)
                CardList([rarest], layout: .section, onOpen: { openedTrophy = $0.id }) { (trophy: EarnedTrophy) in
                    ThumbnailRow(title: trophy.name) {
                        RemotePhoto(key: "trophy-row-\(trophy.id)", url: trophy.iconURL)
                    } details: {
                        Text(verbatim: "\(trophy.gameName) · \(TrophyMeta.rateText(trophy.earnedRate ?? 0))")
                            .lineLimit(2)
                    }
                    .padding(.vertical, AppSpacing.md)
                    .opensScreen()
                }
            }
        }

        if let longest = review.longestGame {
            VStack(alignment: .leading, spacing: AppSpacing.md) {
                SectionHeader(String(localized: "year.longest.header"), systemImage: "clock.fill")
                CardList([longest], layout: .section, onOpen: { openedGame = $0.id }) { (game: YearInReview.LongestGame) in
                    ThumbnailRow(title: game.name) {
                        RemotePhoto(key: "game-\(game.id)", url: game.iconURL)
                    } details: {
                        Text("year.longest.detail \(PlayTimeText.counter(game.playTime))")
                            .lineLimit(1)
                    }
                    .padding(.vertical, AppSpacing.md)
                    .opensScreen()
                }
            }
        }

        if !review.platinums.isEmpty {
            VStack(alignment: .leading, spacing: AppSpacing.md) {
                SectionHeader(String(localized: "year.platinums.header"), systemImage: TrophyType.platinum.systemImage, tint: TrophyType.platinum.color)
                CardList(review.platinums, layout: .section, onOpen: { openedTrophy = $0.id }) { (trophy: EarnedTrophy) in
                    ThumbnailRow(title: trophy.gameName) {
                        RemotePhoto(key: "trophy-row-\(trophy.id)", url: trophy.iconURL)
                    } details: {
                        Text(verbatim: trophy.earnedAt.formatted(date: .long, time: .omitted))
                            .lineLimit(1)
                    }
                    .padding(.vertical, AppSpacing.md)
                    .opensScreen(dividerInset: TrophyRow.dividerInset)
                }
            }
        }

        StatsStrip(items: [
            .init(value: review.activeDays.formatted(), title: CounterLabel.trophyDays(review.activeDays)),
            .init(value: review.bestStreak.formatted(), title: CounterLabel.daysInARow(review.bestStreak)),
        ])
    }
}

enum YearText {
    /// "March".
    static func month(_ date: Date) -> String {
        date.formatted(.dateTime.month(.wide))
    }

    /// A month of the year as a bar of the chart.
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
