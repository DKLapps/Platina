import SwiftUI
import DesignTokens

/// Platina's own ground (docs/decisions/2026-12-29-profile-and-path.md): a dark plum with the accent's
/// light on it and a floor that runs away under what stands there. The person's card, Platina Plus.
struct PlatinaGround: View {
    /// Where the light comes from.
    var light: UnitPoint = .topTrailing
    /// How far the light reaches, in shares of the card.
    var reach: CGFloat = 0.75
    /// Where the floor begins, from the top; nil for none.
    var horizon: CGFloat? = 0.56

    /// The floor's lines away from the person, and how wide they stand at the card's lower edge.
    private static let lines = -6...6
    private static let spread: CGFloat = 0.22
    private static let depths: [CGFloat] = [0.12, 0.34, 0.68]

    var body: some View {
        ZStack {
            LinearGradient(colors: [PlatinaColors.Card.top, PlatinaColors.Card.bottom], startPoint: .top, endPoint: .bottom)
            EllipticalGradient(
                colors: [PlatinaColors.Card.glow.opacity(0.8), PlatinaColors.Card.glow.opacity(0)],
                center: light,
                startRadiusFraction: 0,
                endRadiusFraction: reach
            )
            if let horizon { floor(from: horizon) }
        }
        .accessibilityHidden(true)
    }

    private func floor(from horizon: CGFloat) -> some View {
        Canvas { context, size in
            let top = size.height * horizon
            let depth = size.height - top
            var grid = Path()
            for line in Self.lines {
                let x = CGFloat(line) * Self.spread
                grid.move(to: CGPoint(x: size.width * (0.5 + x * 0.3), y: top))
                grid.addLine(to: CGPoint(x: size.width * (0.5 + x), y: size.height))
            }
            for share in Self.depths {
                grid.move(to: CGPoint(x: 0, y: top + depth * share))
                grid.addLine(to: CGPoint(x: size.width, y: top + depth * share))
            }
            context.stroke(grid, with: .color(.white.opacity(0.09)), lineWidth: 1)
        }
        .mask {
            LinearGradient(
                stops: [
                    .init(color: .clear, location: horizon),
                    .init(color: .black, location: (horizon + 1) / 2),
                    .init(color: .black.opacity(0.4), location: 1),
                ],
                startPoint: .top,
                endPoint: .bottom
            )
        }
    }
}

extension View {
    /// A card on `PlatinaGround`: its shape, a thin edge of the accent, and dark in both themes, as the
    /// year's story is: the cups and the white text are made for a dark ground.
    func platinaCardEdge() -> some View {
        clipShape(.rect(cornerRadius: AppRadius.xl))
            .overlay {
                RoundedRectangle(cornerRadius: AppRadius.xl)
                    .strokeBorder(PlatinaColors.Card.edge, lineWidth: 1)
            }
            .environment(\.colorScheme, .dark)
    }
}
