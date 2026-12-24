import SwiftUI
import DesignTokens
import DesignComponents
import PlatinaCore

/// The first launch's only question: may the app tell about new trophies. Asked once, when the
/// first library has come and the person sees what the notifications would be about; while a
/// session or its summary is open it waits for them to close.
private struct NotificationQuestion: ViewModifier {
    @Environment(AppModel.self) private var app
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    /// The key of earlier versions' onboarding before the sign-in, whose last page asked the same:
    /// who answered there is not asked again.
    @AppStorage("onboarding.completed") private var isAsked = false
    @State private var isAsking = false

    func body(content: Content) -> some View {
        content
            .sheet(isPresented: $isAsking) {
                PromptSheet(
                    systemImage: "bell.badge.fill",
                    title: String(localized: "notifications.ask.title"),
                    message: String(localized: "notifications.ask.message"),
                    primaryTitle: String(localized: "notifications.ask.allow"),
                    secondaryTitle: String(localized: "notifications.ask.later"),
                    detent: dynamicTypeSize.isAccessibilitySize ? .large : .medium,
                    onPrimary: { _ = await BackgroundRefresh.requestPermission() },
                    onSecondary: { ProductAnalytics.shared.capture(.notifications(.later)) }
                )
                // On the screen: a swipe down is an answer too.
                .onAppear { finish() }
            }
            .task(id: isDue) {
                guard isDue else { return }
                // The library first, then the question.
                try? await Task.sleep(for: .seconds(1))
                guard !Task.isCancelled else { return }
                let canAsk = await BackgroundRefresh.canAskPermission()
                guard !Task.isCancelled else { return }
                if canAsk { isAsking = true } else { finish() }
            }
    }

    private var isDue: Bool {
        !isAsked && !ScreenshotDemo.isOn && scenePhase == .active
            && app.sync.lastSyncedAt != nil
            && !app.isShowingSession && app.endedSession == nil && app.sessionSwitch == nil
            && app.platinumMoment == nil
    }

    /// The first launch is over: signed in, the library loaded, the question asked.
    private func finish() {
        guard !isAsked else { return }
        isAsked = true
        ProductAnalytics.shared.capture(.onboardingDone)
    }
}

extension View {
    /// Asks about notifications once, after the first library (`NotificationQuestion`).
    func asksAboutNotifications() -> some View {
        modifier(NotificationQuestion())
    }
}
