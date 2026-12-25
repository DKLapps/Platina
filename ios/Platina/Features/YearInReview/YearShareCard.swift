import SwiftUI
import UIKit
import DesignTokens
import DesignSupport
import DesignComponents
import PSNKit
import PlatinaCore

/// The year in review as a picture for Stories or a post (docs/domains/screens.md §3.7).
struct YearShareSheet: View {
    let review: YearInReview
    let onlineId: String?

    var body: some View {
        let model = YearShareModel(review: review, onlineId: onlineId)
        ShareCardSheet(
            previewTitle: String(localized: "year.title \(String(review.year))"),
            load: { await model.loadingIcon() },
            message: { $0.message },
            card: { model, format in YearShareCard(model: model, format: format) }
        )
        .task { ProductAnalytics.shared.capture(.yearReview(.share)) }
    }
}

@MainActor
struct YearShareModel {
    let year: String
    let onlineId: String?
    let earned: TrophyCounts
    let gameCount: Int
    let newGameHours: TimeInterval
    let bestMonth: String?
    let rarestName: String?
    let rarestGame: String?
    let rarestRate: Double?
    let rarestIconURL: URL?
    let longestName: String?
    let longestTime: TimeInterval?
    var rarestIcon: UIImage?

    init(review: YearInReview, onlineId: String?) {
        year = String(review.year)
        self.onlineId = onlineId
        earned = review.earned
        gameCount = review.gameCount
        newGameHours = review.newGameHours
        bestMonth = review.bestMonth.map { YearText.month($0.month) }
        rarestName = review.rarest?.name
        rarestGame = review.rarest?.gameName
        rarestRate = review.rarest?.earnedRate
        rarestIconURL = review.rarest?.iconURL
        longestName = review.longestGame?.name
        longestTime = review.longestGame?.playTime
    }

    /// The card with the rarest trophy's icon downloaded (a share picture is drawn offline).
    func loadingIcon() async -> YearShareModel? {
        var copy = self
        if let rarestIconURL, let result = try? await URLSession.shared.data(from: rarestIconURL) {
            copy.rarestIcon = UIImage(data: result.0)
        }
        return copy
    }

    var message: String {
        String(localized: "year.share.message \(year)")
    }
}

private struct YearShareCard: View {
    let model: YearShareModel
    let format: ShareCard.Format

    var body: some View {
        ShareCardFrame(format: format, brand: "Platina", brandIcon: UIImage(named: "AppIconImage")) {
            VStack(alignment: .leading, spacing: format == .story ? AppSpacing.xxl : AppSpacing.md) {
                VStack(alignment: .leading, spacing: AppSpacing.xs) {
                    Text("year.title \(model.year)")
                        .font(AppTypography.bodyEmphasis)
                        .foregroundStyle(TrophyType.platinum.color)
                    if let onlineId = model.onlineId {
                        Text(verbatim: onlineId)
                            .font(AppTypography.caption)
                            .foregroundStyle(AppColors.Text.secondaryOnDark)
                    }
                }
                headline
                stats
                if format == .story {
                    rarest
                    longest
                }
                Spacer(minLength: 0)
            }
            .foregroundStyle(AppColors.Text.primaryOnDark)
        }
    }

    private var hasPlatinum: Bool { model.earned.platinum > 0 }

    /// The platinums, big; the trophies in a year without one.
    private var headline: some View {
        HStack(alignment: .firstTextBaseline, spacing: AppSpacing.sm) {
            Text(verbatim: (hasPlatinum ? model.earned.platinum : model.earned.total).formatted())
                .font(AppTypography.display)
                .foregroundStyle(hasPlatinum ? TrophyType.platinum.color : AppColors.Text.primaryOnDark)
                .monospacedDigit()
            Text(verbatim: hasPlatinum ? CounterLabel.platinums(model.earned.platinum) : CounterLabel.trophies(model.earned.total))
                .font(AppTypography.h4)
        }
        .lineLimit(1)
        .minimumScaleFactor(0.6)
    }

    /// Two rows of two: the trophies (when the platinums are the headline), the games, the best
    /// month, the hours in new games.
    private var stats: some View {
        let hours = ShareCardStat(value: PlayTimeText.hours(model.newGameHours), title: String(localized: "year.stat.newHours"))
        return Grid(alignment: .leading, horizontalSpacing: AppSpacing.lg, verticalSpacing: AppSpacing.md) {
            GridRow {
                if hasPlatinum {
                    ShareCardStat(value: model.earned.total.formatted(), title: CounterLabel.trophies(model.earned.total))
                }
                ShareCardStat(value: model.gameCount.formatted(), title: CounterLabel.games(model.gameCount))
                if !hasPlatinum {
                    hours
                }
            }
            GridRow {
                if let bestMonth = model.bestMonth {
                    ShareCardStat(value: bestMonth, title: String(localized: "year.stat.bestMonth"))
                }
                if hasPlatinum {
                    hours
                }
            }
        }
    }

    @ViewBuilder
    private var rarest: some View {
        if let name = model.rarestName {
            HStack(spacing: AppSpacing.md) {
                if let icon = model.rarestIcon {
                    Image(uiImage: icon)
                        .resizable()
                        .scaledToFill()
                        .frame(width: AppIconSize.Tile.xl, height: AppIconSize.Tile.xl)
                        .clipShape(.rect(cornerRadius: AppRadius.md))
                }
                VStack(alignment: .leading, spacing: AppSpacing.xxs) {
                    Text("year.rarest.header")
                        .font(AppTypography.caption2)
                        .foregroundStyle(AppColors.Text.secondaryOnDark)
                    Text(verbatim: name)
                        .font(AppTypography.bodyEmphasis)
                        .lineLimit(2)
                    if let rate = model.rarestRate {
                        Text(verbatim: [model.rarestGame, TrophyMeta.rateText(rate)].compactMap { $0 }.joined(separator: " · "))
                            .font(AppTypography.caption2)
                            .foregroundStyle(AppColors.Text.secondaryOnDark)
                            .lineLimit(1)
                    }
                }
            }
        }
    }

    @ViewBuilder
    private var longest: some View {
        if let name = model.longestName, let time = model.longestTime {
            VStack(alignment: .leading, spacing: AppSpacing.xxs) {
                Text("year.longest.header")
                    .font(AppTypography.caption2)
                    .foregroundStyle(AppColors.Text.secondaryOnDark)
                Text(verbatim: "\(name) · \(PlayTimeText.counter(time))")
                    .font(AppTypography.bodyEmphasis)
                    .lineLimit(2)
            }
        }
    }
}
