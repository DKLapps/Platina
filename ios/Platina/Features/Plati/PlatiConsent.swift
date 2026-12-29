import SwiftUI
import DesignTokens
import DesignComponents
import PlatinaAssistant
import PlatinaCore
import PlatinaStore

/// Plati needs the person's permission to send their data to Anthropic (`AIConsent`): a switch in
/// Settings, off at first. Here is what the screens show until it is on, and the way to it.

/// The empty chat's and the conversation's card: Plati is off, and where to turn it on.
struct PlatiConsentCard: View {
    let openSettings: () -> Void

    var body: some View {
        NoticeCard(
            title: String(localized: "plati.consent.title"),
            message: String(localized: "plati.consent.message"),
            actionTitle: String(localized: "plati.consent.action"),
            action: openSettings
        )
    }
}

/// In place of a build the person has not allowed: a tap opens the switch, and the build starts
/// once it is on.
struct PlatiConsentBanner: View {
    /// What was being built, so the line can name it.
    let source: PaywallSource
    let build: () -> Void
    @AppStorage(AIConsent.key) private var sendsData = false
    @State private var isShowingSettings = false

    var body: some View {
        StatusBanner(
            sendsData ? String(localized: "plati.consent.ready") : request,
            status: .info,
            systemImage: "sparkles"
        ) {
            if sendsData { build() } else { isShowingSettings = true }
        }
        .aiSettings(isPresented: $isShowingSettings) {
            if sendsData { build() }
        }
    }

    private var request: String {
        switch source {
        case .walkthrough: String(localized: "plati.consent.build.walkthrough")
        case .chapter: String(localized: "plati.consent.build.chapter")
        default: String(localized: "plati.consent.build.guide")
        }
    }
}

extension View {
    /// Settings over the screen that needs the permission, at its switch.
    func aiSettings(isPresented: Binding<Bool>, onDismiss: (() -> Void)? = nil) -> some View {
        sheet(isPresented: isPresented, onDismiss: onDismiss) { AISettingsSheet() }
    }
}

private struct AISettingsSheet: View {
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            SettingsView(opensAtPrivacy: true)
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) {
                        Button(String(localized: "session.summary.done")) { dismiss() }
                    }
                }
        }
    }
}
