import SwiftUI
import DesignTokens
import DesignSupport
import DesignComponents

struct RootView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        Group {
            switch model.phase {
            case .launching:
                AppColors.Background.page.ignoresSafeArea()
            case .signedOut:
                SignInView()
                    .transition(.opacity)
            case .signedIn:
                MainTabView()
                    .transition(.opacity)
            }
        }
        .animation(AppAnimation.gentleSpring, value: model.phase)
    }
}

enum AppTab: Hashable {
    case path
    case games
    case plati
    case profile
}

/// The tabs (docs/domains/screens.md): the path, the games, Plati, the profile.
struct MainTabView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.scenePhase) private var scenePhase
    @State private var selection: AppTab = ScreenshotDemo.screen?.tab ?? .path
    /// The demo's picture of Platina Pro for App Review.
    @State private var isShowingDemoPro = ScreenshotDemo.screen == .pro

    var body: some View {
        @Bindable var app = app
        TabView(selection: $selection) {
            Tab(String(localized: "tab.path"), symbol: "point.topleft.down.to.point.bottomright.curvepath.fill", value: AppTab.path) {
                PathView()
            }
            Tab(String(localized: "tab.games"), symbol: "square.stack.fill", value: AppTab.games) {
                LibraryView()
            }
            Tab(value: AppTab.plati) {
                PlatiView()
            } label: {
                CreatureTabLabel(title: String(localized: "tab.plati"))
            }
            Tab(String(localized: "tab.profile"), symbol: "person.crop.circle.fill", value: AppTab.profile) {
                ProfileView()
            }
        }
        // A tab bar on iPhone, a sidebar on iPad, tabs at the top on a Mac.
        .platinaTabStyle()
        .liveSessionAccessory(isEnabled: app.sessions.current != nil) {
            if let session = app.sessions.current {
                LiveSessionBar(
                    startedAt: session.clockStart,
                    isPaused: session.isPaused,
                    detail: session.gameName,
                    accessibilityLabel: String(localized: "session.bar.accessibility \(session.gameName)")
                ) {
                    app.isShowingSession = true
                }
                // One line, as the bar is one line high: a long name ends in dots. The type stops
                // growing where the clock would lose its seconds, as the tab bar's does.
                .lineLimit(1)
                .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
            }
        }
        .proSheet(isPresented: $isShowingDemoPro)
        .sheet(isPresented: .constant(ScreenshotDemo.screen == .settings)) { NavigationStack { SettingsView() } }
        .sheet(isPresented: .constant(ScreenshotDemo.screen == .names)) {
            ScrollView {
                VStack(spacing: AppSpacing.xl) {
                    FreeLimitCard {}
                    BuildFailureBanner(text: "", code: "pro") {}
                    StatusBanner(String(localized: "pro.active"), status: .positive, systemImage: "checkmark.seal")
                    DSButton(String(localized: "pro.buy"), fullWidth: true) {}
                    ProComparison(isPro: true)
                }
                .padding(AppSpacing.lg)
            }
        }
        .sheet(isPresented: $app.isShowingSession) {
            SessionView()
                .platinumShareSheet(on: .session)
        }
        .sheet(item: $app.endedSession) { session in
            SessionSummaryView(session: session)
                .platinumShareSheet(on: .summary)
        }
        .alert(
            Text("session.switch.title"),
            isPresented: Binding(get: { app.sessionSwitch != nil }, set: { if !$0 { app.sessionSwitch = nil } }),
            presenting: app.sessionSwitch
        ) { request in
            Button(String(localized: "session.switch.confirm")) {
                Task { await app.startSession(gameId: request.gameId) }
            }
            Button(String(localized: "session.switch.keep"), role: .cancel) {}
        } message: { request in
            Text("session.switch.message \(request.runningGame)")
        }
        .platinumMoment()
        .platinumShareSheet(on: .tabs)
        .asksAboutNotifications()
        // A tap on a trophy notification: the games tab, where the library opens the game.
        .onChange(of: app.alerts.openRequest, initial: true) { _, request in
            if let request, request.isFresh { selection = .games }
        }
        .task { await app.sync.sync() }
        .task(id: checkLoopKey) {
            await runChecks()
        }
        .onChange(of: scenePhase) { _, phase in
            app.isActive = phase == .active
            switch phase {
            case .active:
                Task { await app.sync.sync() }
            case .background:
                BackgroundRefresh.schedule()
            default:
                break
            }
        }
        // Larger type on an iPad and a Mac (a phone's sizes read small there). Last, so the
        // sheets above get it as well as the tabs and the screens they push.
        .largeScreenTypeSize()
    }

    /// The loop restarts when the session or the app's state changes.
    private var checkLoopKey: String {
        "\(app.sessions.current?.sessionId ?? "none")-\(scenePhase == .active)"
    }

    /// While a session runs and the app is open: a look for new trophies every couple of
    /// minutes (one light request when nothing changed). In the background iOS stops it; the
    /// next opening checks at once.
    private func runChecks() async {
        guard scenePhase == .active, app.sessions.current != nil else { return }
        while !Task.isCancelled, app.sessions.current != nil {
            if app.sessions.isCheckDue {
                await app.sessions.check()
            }
            try? await Task.sleep(for: .seconds(20))
        }
    }
}

private extension View {
    /// On a Mac the iPad app's sidebar, hidden or shown, turns into the tab bar and back through a
    /// system transition that leaves an empty panel and misplaced tabs for two or three seconds
    /// (seen on Platina 1.3, macOS 27). The owner chose tabs at the top there, with no sidebar
    /// to hide (2026-12-15).
    @ViewBuilder
    func platinaTabStyle() -> some View {
        if ProcessInfo.processInfo.isiOSAppOnMac {
            tabViewStyle(.tabBarOnly)
        } else {
            tabViewStyle(.sidebarAdaptable)
        }
    }
}
