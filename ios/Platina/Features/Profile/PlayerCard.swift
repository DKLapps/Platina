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
        .background { PlatinaGround() }
        .platinaCardEdge()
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
            Icon("crown.fill", size: AppIconSize.xs, tint: .monochrome(PlatinaColors.Story.gold))
            Text("pro.name")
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
