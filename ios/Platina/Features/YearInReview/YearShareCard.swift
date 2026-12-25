import SwiftUI
import UIKit
import DesignTokens
import DesignSupport
import DesignComponents
import PSNKit
import PlatinaCore
import PlatinaStore

/// The year in review as a picture for Stories or a post (docs/domains/screens.md §3.7), led by the
/// art of the year's longest game.
struct YearShareSheet: View {
    let review: YearInReview
    let onlineId: String?
    /// The library, to find that game in.
    let games: [GameRecord]

    var body: some View {
        ShareCardSheet(
            previewTitle: String(localized: "year.title \(String(review.year))"),
            load: { await YearShareModel(review: review, onlineId: onlineId, games: games) },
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
    /// The year's facts in words, the most telling first: what the year lacks has no line.
    let bestMonth: Fact?
    let rarest: Fact?
    let longest: Fact?
    let cover: ShareCard.Cover

    struct Fact {
        let title: String
        let value: String
        /// A number after the value, kept whole when the value is long.
        var detail: String?
    }

    /// With the picture loaded: the card is drawn at once, offline.
    init(review: YearInReview, onlineId: String?, games: [GameRecord]) async {
        year = String(review.year)
        self.onlineId = onlineId
        earned = review.earned
        gameCount = review.gameCount
        newGameHours = review.newGameHours
        bestMonth = review.bestMonth.map {
            Fact(title: String(localized: "year.bestMonth.header"), value: YearText.month($0.month))
        }
        rarest = review.rarest.map { trophy in
            Fact(
                title: String(localized: "year.rarest.header"),
                value: trophy.name,
                detail: trophy.earnedRate.map { PercentText.share($0) }
            )
        }
        longest = review.longestGame.map {
            Fact(title: String(localized: "year.longest.header"), value: $0.name, detail: PlayTimeText.counter($0.playTime))
        }
        let leadId = review.longestGame?.id ?? review.platinums.last?.gameId ?? review.rarest?.gameId
        cover = await SharePicture.cover(of: games.first { $0.id == leadId })
    }

    var message: String {
        String(localized: "year.share.message \(year)")
    }
}

private struct YearShareCard: View {
    let model: YearShareModel
    let format: ShareCard.Format

    private var isStory: Bool { format == .story }

    var body: some View {
        ShareCardFrame(
            format: format, brand: SharePicture.brand, brandIcon: SharePicture.brandIcon,
            caption: model.onlineId, cover: model.cover, style: SharePicture.style
        ) {
            Text("year.title \(model.year)")
                .font(ShareCard.font(20, weight: .semibold))
            headline
            stats
                .padding(.top, AppSpacing.md)
            facts
                .padding(.top, AppSpacing.lg)
        }
    }

    private var hasPlatinum: Bool { model.earned.platinum > 0 }

    /// The platinums, big; the trophies in a year without one.
    private var headline: some View {
        HStack(alignment: .firstTextBaseline, spacing: AppSpacing.sm) {
            Text(verbatim: (hasPlatinum ? model.earned.platinum : model.earned.total).formatted())
                .font(ShareCard.font(isStory ? 60 : 48, weight: .bold))
                .monospacedDigit()
            Text(verbatim: hasPlatinum ? CounterLabel.platinums(model.earned.platinum) : CounterLabel.trophies(model.earned.total))
                .font(ShareCard.font(isStory ? 24 : 20, weight: .semibold))
        }
        .lineLimit(1)
        .minimumScaleFactor(0.6)
    }

    /// The trophies (when the platinums are the headline), the games, the hours in new games.
    private var stats: some View {
        HStack(alignment: .top, spacing: AppSpacing.sm) {
            if hasPlatinum {
                stat(model.earned.total.formatted(), CounterLabel.trophies(model.earned.total))
            }
            stat(model.gameCount.formatted(), CounterLabel.games(model.gameCount))
            stat(PlayTimeText.hours(model.newGameHours), String(localized: "year.stat.newHours"))
        }
    }

    private func stat(_ value: String, _ title: String) -> some View {
        ShareCardStat(value: value, title: title, alignment: .center, typeface: .inter)
    }

    /// A post has room for the month alone.
    private var facts: some View {
        VStack(spacing: AppSpacing.sm) {
            fact(model.bestMonth)
            if isStory {
                fact(model.rarest)
                fact(model.longest)
            }
        }
    }

    @ViewBuilder
    private func fact(_ fact: YearShareModel.Fact?) -> some View {
        if let fact {
            HStack(alignment: .firstTextBaseline, spacing: AppSpacing.md) {
                Text(verbatim: fact.title)
                    .font(ShareCard.font(13, weight: .medium))
                    .opacity(0.78)
                    .fixedSize()
                Spacer(minLength: 0)
                ViewThatFits(in: .horizontal) {
                    value(of: fact, size: 14)
                    value(of: fact, size: 12)
                }
            }
        }
    }

    /// The value and its number on a line: the value is cut where both do not fit.
    private func value(of fact: YearShareModel.Fact, size: CGFloat) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 0) {
            Text(verbatim: fact.value)
                .lineLimit(1)
            if let detail = fact.detail {
                Text(verbatim: " · \(detail)")
                    .fixedSize()
            }
        }
        .font(ShareCard.font(size, weight: .semibold))
    }
}
