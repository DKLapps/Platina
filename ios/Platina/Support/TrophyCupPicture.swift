import SwiftUI
import DesignTokens
import DesignSupport
import DesignComponents
import PSNKit
import PlatinaCore

/// PlayStation's own cup of a trophy's metal, large, in a soft light of that metal: the trophy's
/// screen, a new platinum, the year's first slide (the owner's decision,
/// docs/decisions/2026-12-24-psn-cups-everywhere.md). Decorative for VoiceOver: the words next to
/// it say the metal.
struct TrophyCupPicture: View {
    let type: TrophyType
    var size: CGFloat = Self.heroSize

    /// The catalog's pictures are 192 px: at this size, twice that on a 3x screen, they still look
    /// clean; bigger they blur.
    static let heroSize: CGFloat = 132
    /// The light reaches this far past the cup, and never takes room in the layout.
    private static let glowScale: CGFloat = 1.9
    private static let glowOpacity: Double = 0.4

    var body: some View {
        Image(symbol: type.systemImage)
            .resizable()
            .interpolation(.high)
            .scaledToFit()
            .frame(width: size, height: size)
            .background {
                Circle()
                    .fill(RadialGradient(
                        colors: [type.color.opacity(Self.glowOpacity), type.color.opacity(0)],
                        center: .center,
                        startRadius: 0,
                        endRadius: size * Self.glowScale / 2
                    ))
                    .frame(width: size * Self.glowScale, height: size * Self.glowScale)
            }
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}

/// The platinums as cups in rows, each with its game and the day it was earned: the profile's
/// shelf and the year's slide.
struct PlatinumShelf: View {
    let platinums: [EarnedTrophy]
    var onOpen: ((EarnedTrophy) -> Void)?

    private static let columns = Array(
        repeating: GridItem(.flexible(), spacing: AppSpacing.md, alignment: .top),
        count: 3
    )
    @ScaledMetric(relativeTo: .body) private var cupSize: CGFloat = 76

    var body: some View {
        LazyVGrid(columns: Self.columns, spacing: AppSpacing.xl) {
            ForEach(platinums) { trophy in
                if let onOpen {
                    Button { onOpen(trophy) } label: { cell(trophy) }
                        .buttonStyle(.bounce)
                } else {
                    cell(trophy)
                }
            }
        }
    }

    private func cell(_ trophy: EarnedTrophy) -> some View {
        VStack(spacing: AppSpacing.sm) {
            TrophyCupPicture(type: .platinum, size: cupSize)
            VStack(spacing: AppSpacing.xxs) {
                Text(verbatim: trophy.gameName)
                    .font(AppTypography.caption.weight(.semibold))
                    .foregroundStyle(AppColors.Text.primary)
                    .lineLimit(2)
                Text(trophy.earnedAt, format: .dateTime.day().month(.abbreviated).year())
                    .font(AppTypography.caption2)
                    .foregroundStyle(AppColors.Text.tertiary)
                    .lineLimit(2)
            }
            .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}
