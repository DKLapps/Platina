import SwiftUI
import DesignTokens
import DesignSupport
import DesignComponents
import PlatinaCore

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
    /// The demo's pictures of Platina Plus: for App Review, and of someone who has it.
    @State private var isShowingDemoPro = [.pro, .plus].contains(ScreenshotDemo.screen)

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
        .proSheet(isPresented: $isShowingDemoPro, from: .settings)
        .sheet(isPresented: $app.isShowingSession) {
            SessionView()
                .platinumShareSheet(on: .session)
        }
        .sheet(item: $app.endedSession) { session in
            SessionSummaryView(session: session)
                .platinumShareSheet(on: .summary)
        }
        .fullScreenCover(item: Binding(
            get: { app.stepsGameId.map(StepsGame.init) },
            set: { app.stepsGameId = $0?.id }
        )) { game in
            StepsView(gameId: game.id)
                .platinumShareSheet(on: .steps)
        }
        .platinumMoment()
        .platinumShareSheet(on: .tabs)
        .asksAboutNotifications()
        .sheet(isPresented: Binding(get: { app.alerts.isShowingReports }, set: { app.alerts.isShowingReports = $0 })) {
            ReportedCommentsView()
        }
        // A tap on a trophy notification: the games tab, where the library opens the game.
        .onChange(of: app.alerts.openRequest, initial: true) { _, request in
            guard let request, request.isFresh else { return }
            clearSheets()
            selection = .games
        }
        // "What's next" in a game with no steps: its path.
        .onChange(of: app.pathRequest, initial: true) { _, request in
            guard let request, request.isFresh else { return }
            clearSheets()
            selection = .path
        }
        .task { await app.opened() }
        .task(id: scenePhase == .active) {
            await runChecks()
        }
        .onChange(of: scenePhase) { _, phase in
            app.isActive = phase == .active
            switch phase {
            case .active:
                Task { await app.opened() }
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

    /// What was asked for from outside shows, not the sheet it would open under.
    private func clearSheets() {
        app.isShowingSession = false
        app.endedSession = nil
        app.stepsGameId = nil
    }

    /// While the app is open: a look at the console every three minutes (the sync keeps the pace),
    /// and while a session runs a look for new trophies every couple of minutes, one light request
    /// when nothing changed. In the background iOS stops it; the next opening looks at once.
    private func runChecks() async {
        guard scenePhase == .active else { return }
        while !Task.isCancelled {
            try? await Task.sleep(for: .seconds(20))
            guard !Task.isCancelled else { return }
            await app.watchConsole()
            if app.sessions.isCheckDue {
                await app.sessions.check()
            }
        }
    }
}

/// The game whose steps are on the full screen, for `fullScreenCover(item:)`.
private struct StepsGame: Identifiable {
    let id: String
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
