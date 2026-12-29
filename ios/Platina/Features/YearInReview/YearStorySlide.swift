import SwiftUI
import DesignTokens
import DesignSupport
import DesignComponents
import PSNKit
import PlatinaCore

/// A slide of the year's story: DesignKit's `StoryStage` in a colour of its own, with the slide's
/// figure over PlayStation's cups, the game's cover or the months standing in its light.
struct YearStorySlide: View {
    let slide: YearStoryView.Slide
    let review: YearInReview
    let onlineId: String?

    /// How many platinums stand on the stage; the caption counts the rest.
    private static let platinumCount = 3

    var body: some View {
        switch slide {
        case .opening:
            StoryStage(headline: .words(String(localized: "year.story.opening")), tint: PlatinaColors.Story.ice) {
                // The best metal of the year.
                StageCup(type: bestType, height: 216)
            } caption: {
                if let onlineId { StoryCaption(onlineId) }
            }
        case .trophies:
            StoryStage(title: String(localized: "year.story.trophies"), headline: .number(Double(review.earned.total)), tint: PlatinaColors.Story.gold) {
                columns(metals, alignment: .bottom) { StageCup(type: $0, height: $0.stageHeight * metalScale) }
            } caption: {
                VStack(spacing: AppSpacing.md) {
                    // One metal's count is the figure over it already.
                    if metals.count > 1 {
                        columns(metals, alignment: .top) { StoryCaption(review.earned[$0].formatted(), size: .column) }
                    }
                    StoryCaption(
                        String(localized: "year.story.games \(review.gameCount)"),
                        detail: String(localized: "year.story.days \(review.activeDays)")
                    )
                }
            }
        case .platinums:
            platinums
        case .bestMonth:
            if let month = review.bestMonth {
                StoryStage(title: String(localized: "year.bestMonth.header"), headline: .words(YearText.month(month.month).localizedCapitalized), tint: PlatinaColors.Story.pink) {
                    StoryBars(
                        values: review.months.map { Double($0.count) },
                        highlighted: review.months.firstIndex(of: month),
                        labels: review.months.map { $0.month.formatted(.dateTime.month(.narrow)) },
                        tint: PlatinaColors.Story.pink
                    )
                } caption: {
                    StoryCaption(String(localized: "year.story.monthTrophies \(month.count)"))
                }
            }
        case .rarest:
            if let rarest = review.rarest {
                StoryStage(title: String(localized: "year.rarest.header"), headline: .figure(PercentText.share(rarest.earnedRate ?? 0)), tint: PlatinaColors.Story.violet) {
                    StageCup(type: rarest.type, height: 200)
                } caption: {
                    StoryCaption(rarest.name, detail: rarest.gameName)
                }
            }
        case .longestGame:
            if let longest = review.longestGame {
                StoryStage(
                    title: String(localized: "year.longest.header"),
                    headline: .number((longest.playTime / 3600).rounded(.down), unit: String(localized: "year.story.hours")),
                    tint: PlatinaColors.Story.red
                ) {
                    Color.clear
                        .aspectRatio(1, contentMode: .fit)
                        .overlay { RemotePhoto(key: "game-\(longest.id)", url: longest.iconURL) }
                        .clipShape(RoundedRectangle(cornerRadius: AppRadius.xl, style: .continuous))
                        .standsOnStage(height: 184)
                        .accessibilityHidden(true)
                } caption: {
                    StoryCaption(longest.name)
                }
            }
        case .streak:
            StoryStage(title: String(localized: "year.story.streak"), tint: PlatinaColors.Story.orange) {
                StoryFigure(review.bestStreak, tint: PlatinaColors.Story.orange)
            } caption: {
                StoryCaption(CounterLabel.daysInARow(review.bestStreak), detail: String(localized: "year.story.streak.message"))
            }
        }
    }

    /// The year's last platinums, the latest first, each in its own light with its game and its day.
    private var platinums: some View {
        let shown = Array(review.platinums.suffix(Self.platinumCount).reversed())
        let rest = review.platinums.count - shown.count
        return StoryStage(
            title: String(localized: "year.platinums.header"),
            headline: .number(Double(review.platinums.count)),
            tint: PlatinaColors.Story.ice,
            lights: shown.indices.map { (CGFloat($0) + 0.5) / CGFloat(max(shown.count, 1)) }
        ) {
            columns(shown, alignment: .bottom) { _ in StageCup(type: .platinum, height: [216, 184, 150][shown.count - 1]) }
        } caption: {
            VStack(spacing: AppSpacing.sm) {
                columns(shown, alignment: .top) { trophy in
                    StoryCaption(
                        trophy.gameName,
                        detail: trophy.earnedAt.formatted(.dateTime.day().month(.wide)),
                        size: shown.count == 1 ? .regular : .column
                    )
                }
                if rest > 0 { StoryCaption(String(localized: "year.story.platinums.more \(rest)"), size: .column) }
            }
        }
    }

    /// The metals earned in the year, as they stand on the stage: the large ones in the middle.
    private var metals: [TrophyType] {
        [TrophyType.silver, .platinum, .gold, .bronze].filter { review.earned[$0] > 0 }
    }

    /// One or two cups stand larger: there is room for them.
    private var metalScale: CGFloat {
        switch metals.count {
        case 1: 1.9
        case 2: 1.35
        default: 1
        }
    }

    private var bestType: TrophyType {
        [TrophyType.platinum, .gold, .silver].first { review.earned[$0] > 0 } ?? .bronze
    }

    /// Things side by side in equal columns: on the stage by their feet, under it by their tops.
    private func columns<Item: Hashable>(
        _ items: [Item], alignment: VerticalAlignment, @ViewBuilder content: @escaping (Item) -> some View
    ) -> some View {
        HStack(alignment: alignment, spacing: AppSpacing.xs) {
            ForEach(items, id: \.self) { item in
                content(item).frame(maxWidth: .infinity)
            }
        }
    }
}

/// PlayStation's cup of a metal standing on the stage's floor.
private struct StageCup: View {
    let type: TrophyType
    let height: CGFloat

    /// The catalog's square picture has this much empty under the cup.
    private static let foot: CGFloat = 1.012

    var body: some View {
        Color.clear
            .aspectRatio(type.stageAspect, contentMode: .fit)
            .overlay(alignment: .top) {
                Image(symbol: type.systemImage)
                    .resizable()
                    .interpolation(.high)
                    .scaledToFill()
                    .scaleEffect(Self.foot, anchor: .top)
            }
            .standsOnStage(height: height)
            .accessibilityHidden(true)
    }
}

private extension TrophyType {
    /// A platinum stands over the rest, as on PlayStation.
    var stageHeight: CGFloat {
        switch self {
        case .platinum: 144
        case .gold: 116
        case .silver, .bronze: 96
        }
    }

    /// The cup's width of its height, as drawn in the catalog's square picture.
    var stageAspect: CGFloat { self == .platinum ? 0.64 : 0.82 }
}
