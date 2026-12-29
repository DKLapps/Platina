import SwiftUI
import DesignTokens
import DesignSupport
import DesignComponents
import PSNKit
import PlatinaCore

/// PlayStation's own cup of a trophy's metal, large, in a soft light of that metal: the trophy's
/// screen, a new platinum (the owner's decision,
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
