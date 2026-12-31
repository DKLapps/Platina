import SwiftUI
import DesignTokens
import DesignSupport
import DesignComponents
import PlatinaCore
import PlatinaAssistant
import PlatinaStore

/// The players' comments on a game's screen (docs/domains/screens.md §3.10): how many, and the newest in
/// two lines. A tap opens them all.
struct GameCommentsCard: View {
    let game: GameRecord

    @Environment(AppModel.self) private var app
    @State private var isOpen = ScreenshotDemo.screen?.opensComments == true

    private var thread: CommentsService.Conversation { app.comments.thread(game.id) }

    var body: some View {
        if app.comments.isAvailable {
            Button {
                isOpen = true
            } label: {
                HStack(spacing: AppSpacing.md) {
                    VStack(alignment: .leading, spacing: AppSpacing.xs) {
                        HStack(spacing: AppSpacing.sm) {
                            Icon("bubble.left.and.bubble.right", size: AppIconSize.md, tint: .monochrome(AppColors.accent))
                            Text("comments.title")
                                .font(AppTypography.bodyEmphasis)
                                .foregroundStyle(AppColors.Text.primary)
                            if thread.count > 0 {
                                Text(verbatim: thread.count.formatted())
                                    .font(AppTypography.body)
                                    .foregroundStyle(AppColors.Text.secondary)
                            }
                        }
                        preview
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    DisclosureChevron()
                }
                .padding(AppSpacing.lg)
                .contentShape(Rectangle())
                .cardStyle()
                .accessibilityElement(children: .combine)
            }
            .buttonStyle(.bounce)
            .navigationDestination(isPresented: $isOpen) {
                CommentsView(gameId: game.id)
            }
            .task { await app.comments.load(game.id) }
            // A tap on "… replied": straight to the comments.
            .onChange(of: app.alerts.openRequest, initial: true) { _, request in
                guard let request, request.isFresh, request.opensComments, request.gameId == game.id else { return }
                isOpen = true
            }
        }
    }

    /// "Name text", the name stronger.
    private func line(_ comment: GameComment) -> AttributedString {
        var name = AttributedString(comment.name)
        name.inlinePresentationIntent = .stronglyEmphasized
        return name + AttributedString(" " + comment.text.replacing("\n", with: " "))
    }

    @ViewBuilder
    private var preview: some View {
        if let newest = thread.comments.first(where: { !$0.isRemoved }) {
            Text(line(newest))
                .font(AppTypography.bodySmall)
                .foregroundStyle(AppColors.Text.secondary)
                .lineLimit(2)
                .multilineTextAlignment(.leading)
        } else if thread.state == .loading {
            SkeletonText(AppTypography.bodySmall, width: 200)
                .shimmer()
        } else {
            Text(thread.state == .failed ? "comments.card.failed" : "comments.card.empty")
                .font(AppTypography.bodySmall)
                .foregroundStyle(AppColors.Text.secondary)
                .multilineTextAlignment(.leading)
        }
    }
}
