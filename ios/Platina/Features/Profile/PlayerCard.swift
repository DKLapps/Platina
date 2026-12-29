import SwiftUI
import DesignTokens
import DesignSupport
import DesignComponents
import PSNKit
import PlatinaStore

/// The top of the profile (docs/decisions/2026-12-29-profile-and-path.md): the person on Platina's
/// own colour, the level as a ring round the avatar, and PlayStation's four cups with their counts.
/// Dark in both themes, as the year's story is: the cups are drawn for a dark ground.
struct PlayerCard: View {
    let profile: ProfileRecord
    let earned: TrophyCounts
    let isPlus: Bool

    /// PSN's levels end here.
    private static let lastLevel = 999
    private static let ringWidth: CGFloat = 4
    @ScaledMetric(relativeTo: .body) private var cupSize: CGFloat = 60

    var body: some View {
        VStack(alignment: .leading, spacing: AppSpacing.xl) {
            person
            level
            CupCounts(counts: earned, cupSize: cupSize)
        }
        .padding(AppSpacing.xl)
        .background { PlayerCardGround() }
        .clipShape(.rect(cornerRadius: AppRadius.xl))
        .overlay {
            RoundedRectangle(cornerRadius: AppRadius.xl)
                .strokeBorder(PlatinaColors.Card.edge, lineWidth: 1)
        }
        .environment(\.colorScheme, .dark)
    }

    private var person: some View {
        HStack(spacing: AppSpacing.lg) {
            RemotePhoto(key: "avatar-\(profile.accountId)", url: profile.avatarURL)
                .frame(width: AppIconSize.Tile.xl, height: AppIconSize.Tile.xl)
                .clipShape(Circle())
                .padding(AppSpacing.sm)
                .overlay {
                    ProgressRing(
                        progress: Double(profile.levelProgress) / 100,
                        size: AppIconSize.Tile.xl + AppSpacing.sm * 2 - Self.ringWidth,
                        lineWidth: Self.ringWidth,
                        overrideColor: AppColors.Text.primary,
                        showsTrack: true
                    )
                }
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: AppSpacing.xs) {
                Text(verbatim: profile.onlineId ?? "")
                    .font(AppTypography.h3)
                    .foregroundStyle(AppColors.Text.primary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                Text(verbatim: "\(earned.total.formatted()) \(CounterLabel.trophies(earned.total))")
                    .font(AppTypography.numbers(AppTypography.bodySmall))
                    .foregroundStyle(PlatinaColors.Card.quiet)
                if isPlus { PlusPill() }
            }
            Spacer(minLength: 0)
        }
        .accessibilityElement(children: .combine)
    }

    private var level: some View {
        HStack(alignment: .firstTextBaseline, spacing: AppSpacing.md) {
            Text("profile.level.now \(profile.level)")
                .font(AppTypography.bodySmall.weight(.semibold))
                .foregroundStyle(AppColors.Text.primary)
            Spacer(minLength: 0)
            if profile.level < Self.lastLevel {
                Text("profile.level.next \(PercentText.whole(profile.levelProgress)) \(profile.level + 1)")
                    .font(AppTypography.numbers(AppTypography.bodySmall))
                    .foregroundStyle(PlatinaColors.Card.quiet)
            }
        }
        .accessibilityElement(children: .combine)
    }
}

/// "Platina Plus" on the person's card: the subscription is on.
private struct PlusPill: View {
    var body: some View {
        HStack(spacing: AppSpacing.xs) {
            Icon("crown.fill", size: AppIconSize.xs, tint: .monochrome(AppColors.Text.primary))
            Text(verbatim: "Platina Plus")
                .font(AppTypography.caption.weight(.semibold))
                .foregroundStyle(AppColors.Text.primary)
        }
        .padding(.horizontal, AppSpacing.md)
        .padding(.vertical, AppSpacing.xs)
        .background(AppColors.Background.fillOnDark, in: Capsule())
    }
}

/// PlayStation's four cups with their counts, without the metals' names: the pictures say them (and
/// VoiceOver reads them).
struct CupCounts: View {
    let counts: TrophyCounts
    var cupSize: CGFloat = 56

    /// The light on the floor under a cup, in shares of the cup.
    private static let lightWidth: CGFloat = 1.5
    private static let lightHeight: CGFloat = 0.55

    var body: some View {
        HStack(alignment: .bottom, spacing: AppSpacing.xs) {
            ForEach(TrophyType.allCases, id: \.self) { type in
                VStack(spacing: AppSpacing.sm) {
                    Image(symbol: type.systemImage)
                        .resizable()
                        .interpolation(.high)
                        .scaledToFit()
                        .frame(width: cupSize, height: cupSize)
                        .background(alignment: .bottom) {
                            light(type.color)
                                .frame(width: cupSize * Self.lightWidth, height: cupSize * Self.lightHeight)
                                .offset(y: cupSize * Self.lightHeight / 2)
                        }
                    Text(verbatim: counts[type].formatted())
                        .font(AppTypography.numbers(AppTypography.h4))
                        .foregroundStyle(AppColors.Text.primary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.6)
                }
                .frame(maxWidth: .infinity)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(Text(verbatim: "\(type.title), \(counts[type].formatted())"))
            }
        }
    }

    private func light(_ color: Color) -> some View {
        EllipticalGradient(colors: [color.opacity(0.7), color.opacity(0)], center: .center)
    }
}

/// The card's ground: a dark plum with the accent's light in the corner and a floor that runs away
/// under the cups.
private struct PlayerCardGround: View {
    var body: some View {
        ZStack {
            LinearGradient(colors: [PlatinaColors.Card.top, PlatinaColors.Card.bottom], startPoint: .top, endPoint: .bottom)
            EllipticalGradient(
                colors: [PlatinaColors.Card.glow.opacity(0.8), PlatinaColors.Card.glow.opacity(0)],
                center: .topTrailing,
                startRadiusFraction: 0,
                endRadiusFraction: 0.75
            )
            floor
        }
        .accessibilityHidden(true)
    }

    /// Where the floor begins, and how wide its lines stand at the card's lower edge.
    private static let horizon: CGFloat = 0.56
    private static let lines = -6...6
    private static let spread: CGFloat = 0.22

    private var floor: some View {
        Canvas { context, size in
            let top = size.height * Self.horizon
            let depth = size.height - top
            var grid = Path()
            for line in Self.lines {
                let x = CGFloat(line)
                grid.move(to: CGPoint(x: size.width * (0.5 + x * Self.spread * 0.3), y: top))
                grid.addLine(to: CGPoint(x: size.width * (0.5 + x * Self.spread), y: size.height))
            }
            for share in [0.12, 0.34, 0.68] as [CGFloat] {
                grid.move(to: CGPoint(x: 0, y: top + depth * share))
                grid.addLine(to: CGPoint(x: size.width, y: top + depth * share))
            }
            context.stroke(grid, with: .color(.white.opacity(0.09)), lineWidth: 1)
        }
        .mask {
            LinearGradient(
                stops: [
                    .init(color: .clear, location: Self.horizon),
                    .init(color: .black, location: 0.85),
                    .init(color: .black.opacity(0.4), location: 1),
                ],
                startPoint: .top,
                endPoint: .bottom
            )
        }
    }
}

/// The card while the numbers are counted.
struct PlayerCardSkeleton: View {
    var body: some View {
        VStack(alignment: .leading, spacing: AppSpacing.xl) {
            HStack(spacing: AppSpacing.lg) {
                Skeleton.circle(AppIconSize.Tile.xl + AppSpacing.lg)
                VStack(alignment: .leading, spacing: AppSpacing.sm) {
                    SkeletonText(AppTypography.h3, width: 160)
                    SkeletonText(AppTypography.bodySmall, width: 100)
                }
            }
            SkeletonText(AppTypography.bodySmall, width: 120)
            HStack(spacing: AppSpacing.xs) {
                ForEach(TrophyType.allCases, id: \.self) { _ in
                    Skeleton(height: AppIconSize.Tile.xxxl, width: AppIconSize.Tile.sm)
                        .frame(maxWidth: .infinity)
                }
            }
        }
        .padding(AppSpacing.xl)
        .cardStyle()
        .skeletonLoadingLabel()
    }
}
