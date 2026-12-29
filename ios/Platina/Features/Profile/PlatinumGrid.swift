import SwiftUI
import DesignTokens
import DesignSupport
import DesignComponents
import PlatinaCore
import PlatinaStore

/// Platinums as tiles in rows of three on a phone, more on a wider screen: the game's cover with the
/// platinum cup standing at its foot, the name and the day. One look on the profile and on the shelf
/// it opens.
struct PlatinumGrid: View {
    let platinums: [EarnedTrophy]
    let games: [String: GameRecord]
    /// The day, without the year where the section says it.
    var showsYear = true
    var showsHours = false
    /// The profile's three stand in one row, whatever its width.
    var isOneRow = false
    let onOpen: (EarnedTrophy) -> Void

    private static let tileMinimum: CGFloat = 100

    private var columns: [GridItem] {
        isOneRow
            ? Array(repeating: GridItem(.flexible(), spacing: AppSpacing.md, alignment: .top), count: 3)
            : [GridItem(.adaptive(minimum: Self.tileMinimum), spacing: AppSpacing.md, alignment: .top)]
    }

    private var dateFormat: Date.FormatStyle {
        let day = Date.FormatStyle.dateTime.day().month(.abbreviated)
        return showsYear ? day.year() : day
    }

    private func hours(of game: GameRecord?) -> String? {
        guard let seconds = game?.playSeconds, seconds > 0 else { return nil }
        return PlayTimeText.counter(seconds)
    }

    var body: some View {
        LazyVGrid(columns: columns, spacing: AppSpacing.xl) {
            ForEach(platinums) { trophy in
                let game = games[trophy.gameId]
                Button { onOpen(trophy) } label: {
                    PlatinumTile(
                        trophy: trophy,
                        art: game?.tileArt ?? GameArt(key: "trophy-row-\(trophy.id)", url: trophy.iconURL),
                        date: trophy.earnedAt.formatted(dateFormat),
                        hours: showsHours ? hours(of: game) : nil
                    )
                }
                .buttonStyle(.bounce)
            }
        }
    }
}

private struct PlatinumTile: View {
    let trophy: EarnedTrophy
    let art: GameArt
    let date: String
    let hours: String?

    @ScaledMetric(relativeTo: .caption) private var cupSize: CGFloat = 54
    /// How much of the cup stands below the cover.
    private static let cupBelow: CGFloat = 0.42

    var body: some View {
        VStack(spacing: AppSpacing.sm) {
            Color.clear
                .aspectRatio(1, contentMode: .fit)
                .overlay { RemotePhoto(art) }
                .clipShape(.rect(cornerRadius: AppRadius.lg))
                .overlay(alignment: .bottom) {
                    TrophyCupPicture(type: .platinum, size: cupSize)
                        .offset(y: cupSize * Self.cupBelow)
                }
                .padding(.bottom, cupSize * Self.cupBelow)
                .accessibilityHidden(true)
            VStack(spacing: AppSpacing.xxs) {
                Text(verbatim: trophy.gameName)
                    .font(AppTypography.caption.weight(.semibold))
                    .foregroundStyle(AppColors.Text.primary)
                    .lineLimit(2)
                Text(verbatim: date)
                    .font(AppTypography.caption2)
                    .foregroundStyle(AppColors.Text.secondary)
                if let hours {
                    Text(verbatim: hours)
                        .font(AppTypography.caption2)
                        .foregroundStyle(AppColors.Text.secondary)
                }
            }
            .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}
