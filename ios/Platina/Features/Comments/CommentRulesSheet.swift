import SwiftUI
import DesignTokens
import DesignSupport
import DesignComponents

/// What to know before the first comment: whose name shows, and what is not allowed (App Review 1.2 asks
/// that people agree to it). Later the ⓘ over the comments opens it again.
struct CommentRulesSheet: View {
    /// The person's PSN ID.
    let name: String
    /// On the way to a comment: agreeing sends it.
    let sends: Bool
    let onAgree: () -> Void

    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL

    private var isAgreed: Bool { app.comments.hasAcceptedRules }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: AppSpacing.xl) {
                    FormSection {
                        UniversalRow(String(localized: "comments.rules.name"), icon: "eye", hint: String(localized: "comments.rules.name.hint \(name)"))
                        UniversalRow(String(localized: "comments.rules.respect"), icon: "hand.raised", hint: String(localized: "comments.rules.respect.hint"))
                        UniversalRow(String(localized: "comments.rules.links"), icon: "link", hint: String(localized: "comments.rules.links.hint"))
                        UniversalRow(String(localized: "comments.rules.spoilers"), icon: "eye.slash", hint: String(localized: "comments.rules.spoilers.hint"))
                        UniversalRow(String(localized: "comments.rules.report"), icon: "flag", hint: String(localized: "comments.rules.report.hint"))
                    }
                    FormSection {
                        UniversalRow(String(localized: "settings.privacyPolicy"), icon: "lock", accessory: .action { openURL(ProView.privacyURL) })
                        UniversalRow(String(localized: "settings.support"), icon: "questionmark.circle", accessory: .action { openURL(SettingsView.supportURL) })
                    }
                }
                .screenPadding()
                .readableWidth()
                .padding(.vertical, AppSpacing.lg)
            }
            .scrollEdgeEffectStyle(.soft, for: .bottom)
            .safeAreaBar(edge: .bottom) {
                DSButton(String(localized: isAgreed ? "common.close" : sends ? "comments.rules.agreeAndSend" : "comments.rules.agree"), fullWidth: true) {
                    dismiss()
                    if !isAgreed { onAgree() }
                }
                .screenPadding()
                .readableWidth()
                .padding(.bottom, AppSpacing.sm)
            }
            .background(AppColors.Background.page)
            .navigationTitle(Text("comments.rules.title"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button {
                        dismiss()
                    } label: {
                        Label(String(localized: "common.close"), symbol: "xmark")
                    }
                }
            }
        }
    }
}
