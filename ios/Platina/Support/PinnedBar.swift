import SwiftUI
import DesignTokens

/// What stays at the bottom of a scrolling screen whatever the text size: its main button and the
/// small print under it, on the page's own colour. Goes into `.safeAreaInset(edge: .bottom)`.
struct PinnedBar<Content: View>: View {
    var showsDivider = true
    @ViewBuilder let content: Content

    var body: some View {
        VStack(spacing: 0) {
            if showsDivider { Divider() }
            VStack(spacing: AppSpacing.sm) {
                content
            }
            .screenPadding()
            .readableWidth()
            .padding(.top, AppSpacing.md)
            .padding(.bottom, AppSpacing.sm)
        }
        .background(AppColors.Background.page)
    }
}
