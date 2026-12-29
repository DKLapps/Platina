import SwiftUI
import DesignTokens
import DesignSupport
import DesignComponents

/// A card of the profile that opens a screen: something before the words, a title, a line under it,
/// something at the end, a chevron.
struct ProfileCard<Leading: View, Trailing: View>: View {
    let title: String
    let detail: String
    let action: () -> Void
    @ViewBuilder let leading: () -> Leading
    @ViewBuilder let trailing: () -> Trailing

    var body: some View {
        Button(action: action) {
            HStack(spacing: AppSpacing.lg) {
                leading()
                VStack(alignment: .leading, spacing: AppSpacing.xxs) {
                    Text(verbatim: title)
                        .font(AppTypography.bodyEmphasis)
                        .foregroundStyle(AppColors.Text.primary)
                    Text(verbatim: detail)
                        .font(AppTypography.caption)
                        .foregroundStyle(AppColors.Text.secondary)
                }
                .multilineTextAlignment(.leading)
                .frame(maxWidth: .infinity, alignment: .leading)
                trailing()
                DisclosureChevron()
            }
            .padding(AppSpacing.lg)
            .cardStyle()
            .accessibilityElement(children: .combine)
        }
        .buttonStyle(.bounce)
    }
}

extension ProfileCard where Trailing == EmptyView {
    init(title: String, detail: String, action: @escaping () -> Void, @ViewBuilder leading: @escaping () -> Leading) {
        self.init(title: title, detail: detail, action: action, leading: leading, trailing: { EmptyView() })
    }
}

/// The year in review on the profile in its season, among the statistics the rest of the year.
struct YearReviewCard: View {
    let year: Int
    let action: () -> Void

    var body: some View {
        ProfileCard(
            title: String(localized: "year.title \(String(year))"),
            detail: String(localized: "year.row.hint"),
            action: action
        ) {
            Icon("play.fill", size: AppIconSize.md, tint: .monochrome(.white))
                .frame(width: AppIconSize.Tile.sm, height: AppIconSize.Tile.sm)
                .background(AppColors.accentFill, in: .rect(cornerRadius: AppRadius.md))
                .accessibilityHidden(true)
        }
    }
}
