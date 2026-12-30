import SwiftUI
import SwiftData
import DesignTokens
import DesignSupport
import DesignComponents
import PlatinaCore
import PlatinaStore

/// How hard the game's platinum is (docs/domains/screens.md §3.9), on the game's screen: the average
/// and the hours of the players who have it; while they are few, Stratege's numbers; and to someone who
/// has the platinum, the question.
struct PlatinumDifficultySection: View {
    let game: GameRecord

    @Environment(AppModel.self) private var app
    @Environment(\.openURL) private var openURL
    @Environment(\.accessibilityVoiceOverEnabled) private var isVoiceOverOn
    @Query private var records: [PlatinumRatingRecord]
    @Query private var estimates: [PlatinumEstimateRecord]
    /// The person has asked to rate, or to change their rating.
    @State private var isRating = ScreenshotDemo.screen == .ratingOpen
    /// The question closes by itself after the answer.
    @State private var closing: Task<Void, Never>?
    /// The person corrects the hours: the question waits for "Done".
    @State private var isHeld = false
    /// The question was opened over a rating given before: it can be taken back.
    @State private var isChange = false

    init(game: GameRecord) {
        self.game = game
        let id = game.id
        _records = Query(filter: #Predicate<PlatinumRatingRecord> { $0.gameId == id })
        _estimates = Query(filter: #Predicate<PlatinumEstimateRecord> { $0.gameId == id })
    }

    private var record: PlatinumRatingRecord? { records.first }
    private var summary: PlatinumRatingSummary? { record?.summary }
    private var estimate: PlatinumEstimate? { estimates.first?.estimate }
    private var canRate: Bool { game.isPlatinumEarned && app.ratings.isAvailable }

    /// Something to say: the players' average, Stratege's numbers, or the question.
    private var isShown: Bool {
        game.definedPlatinum > 0 && (summary?.average != nil || estimate != nil || canRate)
    }

    var body: some View {
        Group {
            if isShown {
                VStack(alignment: .leading, spacing: AppSpacing.md) {
                    SectionHeader(String(localized: "rating.header"), systemImage: "gauge.with.dots.needle.50percent")
                    VStack(alignment: .leading, spacing: AppSpacing.lg) {
                        if let summary, let average = summary.average {
                            players(summary, average: average)
                        } else {
                            if let count = summary?.count, count > 0 {
                                Text("rating.few \(count)")
                                    .font(AppTypography.bodySmall)
                                    .foregroundStyle(AppColors.Text.secondary)
                            }
                            if let estimate { stratege(estimate) }
                        }
                        if canRate { own }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(AppSpacing.lg)
                    .cardStyle()
                }
            }
        }
        .animation(AppAnimation.gentleSpring, value: isRating)
    }

    // MARK: What the players say

    @ViewBuilder
    private func players(_ summary: PlatinumRatingSummary, average: Double) -> some View {
        Text("rating.count \(summary.count)")
            .font(AppTypography.bodySmall)
            .foregroundStyle(AppColors.Text.secondary)
        numbers(
            (PlatinumDifficulty(average: average).title, String(localized: "rating.outOf \(RatingText.average(average))")),
            summary.hours.map { hours in
                (String(localized: "game.stat.hours \(Int(hours.median.rounded()))"),
                 String(localized: "rating.hours.to") + "\n"
                    + String(localized: "rating.hours.usual \(Int(hours.low.rounded())) \(Int(hours.high.rounded()))"))
            }
        )
        DifficultyBars(levels: summary.levels)
    }

    /// Stratege's estimate, by its name and with its page.
    @ViewBuilder
    private func stratege(_ estimate: PlatinumEstimate) -> some View {
        numbers(
            estimate.difficulty.map { value in
                ("\(value.formatted(.number.precision(.fractionLength(0...1))))/10", String(localized: "rating.stratege.difficulty"))
            },
            estimate.hoursText.map { ($0, String(localized: "rating.stratege.hours")) }
        )
        if let url = estimates.first?.urlString.flatMap(URL.init(string:)) {
            DSButton(String(localized: "catalog.estimate.source"), systemImage: "link", appearance: .flat, size: .small) {
                openURL(url)
            }
        }
    }

    /// Two numbers side by side, one under the other where they do not fit.
    private func numbers(_ first: (value: String, caption: String)?, _ second: (value: String, caption: String)?) -> some View {
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .top, spacing: AppSpacing.md) {
                if let first { number(first).fixedSize().frame(maxWidth: .infinity, alignment: .leading) }
                if let second { number(second).fixedSize().frame(maxWidth: .infinity, alignment: .leading) }
            }
            VStack(alignment: .leading, spacing: AppSpacing.md) {
                if let first { number(first) }
                if let second { number(second) }
            }
        }
    }

    private func number(_ item: (value: String, caption: String)) -> some View {
        VStack(alignment: .leading, spacing: AppSpacing.xxs) {
            Text(verbatim: item.value)
                .font(AppTypography.h3)
                .foregroundStyle(AppColors.Text.primary)
            Text(verbatim: item.caption)
                .font(AppTypography.caption)
                .foregroundStyle(AppColors.Text.secondary)
        }
        .accessibilityElement(children: .combine)
    }

    // MARK: The person's own

    @ViewBuilder
    private var own: some View {
        if isRating {
            VStack(alignment: .leading, spacing: AppSpacing.md) {
                Text("rating.question")
                    .font(AppTypography.bodyEmphasis)
                    .foregroundStyle(AppColors.Text.primary)
                PlatinumRatingForm(game: game, ratings: app.ratings, place: .game) {
                    if !isHeld { closeSoon() }
                } onCorrecting: {
                    isHeld = true
                    closing?.cancel()
                }
                HStack(spacing: AppSpacing.sm) {
                    DSButton(
                        record?.difficulty == nil ? String(localized: "common.cancel") : String(localized: "rating.done"),
                        appearance: .secondary, role: .neutral, size: .small
                    ) { close() }
                    Spacer(minLength: 0)
                    if isChange, record?.difficulty != nil {
                        DSButton(String(localized: "rating.takeBack"), appearance: .flat, role: .destructive, size: .small) {
                            app.ratings.takeBack(gameId: game.id)
                            close()
                        }
                    }
                }
            }
            .onDisappear { closing?.cancel() }
        } else if let own = record?.difficulty {
            HStack(spacing: AppSpacing.md) {
                Text("rating.own \(own.title)")
                    .font(AppTypography.body)
                    .foregroundStyle(AppColors.Text.primary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                DSButton(String(localized: "rating.change"), appearance: .flat, size: .small) {
                    isChange = true
                    isRating = true
                }
            }
        } else {
            DSButton(String(localized: "rating.rate"), appearance: .secondary, fullWidth: true) {
                isRating = true
                // Rated on another phone: that vote comes back.
                Task { await app.ratings.restore() }
                ProductAnalytics.shared.capture(.ratingShown(.game))
            }
        }
    }

    private func close() {
        closing?.cancel()
        isHeld = false
        isChange = false
        isRating = false
    }

    /// Long enough to see the answer taken; with VoiceOver by "Done".
    private func closeSoon() {
        closing?.cancel()
        guard !isVoiceOverOn else { return }
        closing = Task {
            try? await Task.sleep(for: .milliseconds(1500))
            guard !Task.isCancelled else { return }
            close()
        }
    }
}

/// How the votes spread over the levels: a bar, its share of all the votes, and a number each.
private struct DifficultyBars: View {
    let levels: [Int]

    private var total: Int { max(levels.reduce(0, +), 1) }

    var body: some View {
        Grid(alignment: .leading, horizontalSpacing: AppSpacing.md, verticalSpacing: AppSpacing.sm) {
            ForEach(PlatinumDifficulty.allCases) { level in
                let count = levels.indices.contains(level.rawValue - 1) ? levels[level.rawValue - 1] : 0
                GridRow {
                    Text(verbatim: level.title)
                        .foregroundStyle(AppColors.Text.secondary)
                    LinearProgressBar(value: Double(count) / Double(total), animatesOnAppear: false)
                    Text(verbatim: count.formatted())
                        .monospacedDigit()
                        .foregroundStyle(AppColors.Text.primary)
                        .gridColumnAlignment(.trailing)
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(Text(verbatim: "\(level.title): \(count.formatted())"))
            }
        }
        .font(AppTypography.caption)
    }
}
