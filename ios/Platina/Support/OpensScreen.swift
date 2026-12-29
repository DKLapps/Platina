import SwiftUI
import DesignTokens
import DesignSupport
import DesignComponents

extension View {
    /// A row that opens a screen: the chevron at its trailing edge, so it reads apart from a row
    /// that only says something. `CardList(onOpen:)` makes a row a button and draws none.
    func opensScreen(dividerInset: CGFloat = 0) -> some View {
        HStack(spacing: AppSpacing.sm) {
            frame(maxWidth: .infinity, alignment: .leading)
            DisclosureChevron()
        }
        .contentShape(Rectangle())
        .rowDividerInset(dividerInset)
    }
}
