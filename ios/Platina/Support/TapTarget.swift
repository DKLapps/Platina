import SwiftUI
import DesignTokens

/// Room for a finger round a small control: 44 pt to tap, with nothing moved on the screen.
extension View {
    /// Inside the label of a button or a link with no container: the label takes taps 44 pt high
    /// (its line is about 18 pt) and keeps its place.
    func tapTarget() -> some View {
        padding(.vertical, TapTargetMetrics.textOutset)
            .contentShape(Rectangle())
            .padding(.vertical, -TapTargetMetrics.textOutset)
    }

    /// Round a small button with a container of its own (28 pt high), which a bigger label would
    /// make bigger: a tap just beside it does the same. VoiceOver sees the button alone.
    func tapTarget(perform action: @escaping () -> Void) -> some View {
        background {
            Button(action: action) {
                Color.clear.contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .padding(-AppSpacing.sm)
            .accessibilityHidden(true)
        }
    }
}

private enum TapTargetMetrics {
    static let textOutset: CGFloat = (AppIconSize.Tile.sm - AppIconSize.sm) / 2
}
