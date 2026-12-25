import SwiftUI
import UIKit
import DesignTokens
import DesignSupport
import DesignComponents
import PSNKit
import PlatinaStore

/// A game's progress as a picture for Stories or a post (docs/domains/screens.md §3.7): the game's
/// art, and under it the platinum, or how far along the road it is.
struct GameShareSheet: View {
    let game: GameRecord

    var body: some View {
        ShareCardSheet(
            previewTitle: game.name,
            load: { await GameShareModel(game: game) },
            message: { $0.message },
            card: { model, format in GameShareCard(model: model, format: format) }
        )
    }
}

@MainActor
struct GameShareModel {
    let name: String
    let progress: Int
    let isPlatinum: Bool
    let earned: TrophyCounts
    let defined: TrophyCounts
    let hours: Int?
    let cover: ShareCard.Cover

    /// With the game's pictures loaded: the card is drawn at once, offline.
    init(game: GameRecord) async {
        name = game.name
        progress = game.progress
        isPlatinum = game.isPlatinumEarned
        earned = game.earned
        defined = game.defined
        hours = game.playSeconds.map { Int($0 / 3600) }
        cover = await SharePicture.cover(of: game)
    }

    var message: String {
        isPlatinum
            ? String(localized: "share.message.platinum \(name)")
            : String(localized: "share.message.progress \(name) \(PercentText.whole(progress))")
    }

    var headline: String {
        isPlatinum ? String(localized: "share.card.platinum") : PercentText.whole(progress)
    }

    var time: String? {
        guard let hours, hours > 0 else { return nil }
        return String(localized: "share.card.hours \(hours)")
    }

    var types: [TrophyType] { TrophyType.allCases.filter { defined[$0] > 0 } }

    func count(_ type: TrophyType) -> String { "\(earned[type])/\(defined[type])" }
}

private struct GameShareCard: View {
    let model: GameShareModel
    let format: ShareCard.Format

    private var isStory: Bool { format == .story }

    var body: some View {
        ShareCardFrame(
            format: format, brand: SharePicture.brand, brandIcon: SharePicture.brandIcon,
            caption: model.time, cover: model.cover, style: SharePicture.style
        ) {
            Text(verbatim: model.headline)
                .font(ShareCard.font(isStory ? 40 : 36, weight: .bold))
                .lineLimit(1)
            Text(verbatim: model.name)
                .font(ShareCard.font(isStory ? 28 : 24, weight: .semibold))
                .lineLimit(2)
                .minimumScaleFactor(0.64)
                .padding(.top, AppSpacing.xs)
            counters
                .padding(.top, AppSpacing.lg)
        }
    }

    /// Stories: a column a metal, the cup over its count. A post: in a line, as wide as the card,
    /// smaller where the counts are long.
    @ViewBuilder
    private var counters: some View {
        if isStory {
            HStack(spacing: 0) {
                ForEach(model.types, id: \.self) { type in
                    VStack(spacing: AppSpacing.xs) {
                        cup(type, size: 36)
                        Text(verbatim: model.count(type))
                            .font(ShareCard.font(18, weight: .semibold))
                            .lineLimit(1)
                            .minimumScaleFactor(0.7)
                    }
                    .frame(maxWidth: .infinity)
                }
            }
        } else {
            ViewThatFits(in: .horizontal) {
                line(17)
                line(15)
                line(13)
            }
        }
    }

    private func line(_ size: CGFloat) -> some View {
        HStack(spacing: 0) {
            ForEach(model.types, id: \.self) { type in
                if type != model.types.first { Spacer(minLength: AppSpacing.sm) }
                HStack(spacing: AppSpacing.xs) {
                    cup(type, size: size * 1.4)
                    Text(verbatim: model.count(type))
                        .font(ShareCard.font(size, weight: .semibold))
                        .fixedSize()
                }
            }
        }
    }

    private func cup(_ type: TrophyType, size: CGFloat) -> some View {
        Image(symbol: type.systemImage)
            .resizable()
            .interpolation(.high)
            .scaledToFit()
            .frame(width: size, height: size)
    }
}
