import SwiftUI
import SwiftData
import DesignTokens
import DesignSupport
import DesignComponents
import PlatinaCore
import PlatinaAssistant
import PlatinaStore
import PSNKit

/// Settings, from the gear on the profile, the most used first (docs/domains/screens.md §3.7): who is
/// signed in and Platina Plus; trophy notifications from Plati's server (`TrophyAlerts`) and whether
/// hidden trophies and the walkthrough's spoilers show at once (`DisplaySettings`); the permission to
/// send data to Anthropic, which Plati works on (`AIConsent`), and the anonymous statistics
/// (`ProductAnalytics`); the app; signing out last.
struct SettingsView: View {
    /// Opened for the permission: scrolled to it.
    var opensAtPrivacy = false
    @Environment(AppModel.self) private var app
    @Query private var profiles: [ProfileRecord]
    @AppStorage(DisplaySettings.hiddenTrophiesKey) private var showsHiddenTrophies = false
    @AppStorage(DisplaySettings.spoilersKey) private var showsSpoilers = false
    @AppStorage(AIConsent.key) private var sendsDataToAI = false
    @AppStorage(ProductAnalytics.isEnabledKey) private var sendsStatistics = true
    @Environment(\.openURL) private var openURL
    @State private var isConfirmingSignOut = false
    @State private var isConfirmingRatings = false
    @State private var ratingsError: String?
    @State private var isShowingReports = false
    /// Turning trophy notifications on: Sony's sign-in once more, for the server's own code.
    @State private var isShowingAlertsSignIn = false
    @State private var isShowingPro = false

    /// The policy names this group: «Настройки › Конфиденциальность».
    private static let privacyId = "privacy"
    private static let supportURL = URL(string: "https://dklapps.github.io/Platina/support.html")!

    var body: some View {
        ScrollViewReader { proxy in
            settings
                .onAppear {
                    if opensAtPrivacy { proxy.scrollTo(Self.privacyId, anchor: .top) }
                }
        }
    }

    private var settings: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: AppSpacing.xl) {
                SyncStatusBanner()
                VStack(spacing: AppSpacing.md) {
                    SettingsAccountCard(profile: profiles.first)
                    PlusCard(isActive: app.pro.isPro) { isShowingPro = true }
                }
                trophiesSection
                aiSection
                    .id(Self.privacyId)
                FormSection {
                    UniversalRow(
                        String(localized: "settings.analytics"),
                        icon: "chart.bar",
                        hint: String(localized: "settings.analytics.hint"),
                        accessory: .toggle(Binding(
                            get: { sendsStatistics },
                            set: { ProductAnalytics.shared.setEnabled($0); sendsStatistics = $0 }
                        ))
                    )
                    if !app.comments.blocked.isEmpty {
                        UniversalRow(
                            String(localized: "comments.blocked.title"),
                            icon: "person.slash",
                            value: app.comments.blocked.count.formatted(),
                            accessory: .navigation { BlockedAuthorsView() }
                        )
                    }
                    if app.comments.standing?.moderator == true {
                        UniversalRow(
                            String(localized: "comments.reports.title"),
                            icon: "flag",
                            value: (app.comments.standing?.waiting ?? 0).formatted(),
                            accessory: .action { isShowingReports = true }
                        )
                    }
                    if app.ratings.isAvailable {
                        UniversalRow(
                            String(localized: "settings.ratings.delete"),
                            icon: "trash",
                            hint: String(localized: "settings.ratings.delete.hint"),
                            accessory: .action { isConfirmingRatings = true }
                        )
                    }
                    UniversalRow(
                        String(localized: "settings.privacyPolicy"),
                        icon: "lock",
                        accessory: .action { openURL(ProView.privacyURL) }
                    )
                }
                FormSection(header: String(localized: "settings.about.header")) {
                    UniversalRow(
                        String(localized: "settings.support"),
                        icon: "questionmark.circle",
                        accessory: .action { openURL(Self.supportURL) }
                    )
                    UniversalRow(String(localized: "settings.version"), icon: "info.circle", value: Self.version)
                }
                DSButton(String(localized: "library.signOut"), appearance: .secondary, role: .destructive, fullWidth: true) {
                    isConfirmingSignOut = true
                }
            }
            .screenPadding()
            .readableWidth()
            .padding(.vertical, AppSpacing.lg)
        }
        .background(AppColors.Background.page)
        .navigationTitle(Text("settings.title"))
        .navigationBarTitleDisplayMode(.inline)
        .proSheet(isPresented: $isShowingPro, from: .settings)
        .sheet(isPresented: $isShowingReports) { ReportedCommentsView() }
        .task { await app.comments.refreshStanding() }
        .sheet(isPresented: $isShowingAlertsSignIn) {
            SonyLoginSheet { result in
                isShowingAlertsSignIn = false
                guard case .npsso(let token) = result else {
                    app.alerts.errorMessage = String(localized: "error.signInFailed")
                    return
                }
                Task { await app.alerts.turnOn(npsso: token, psn: app.client) }
            }
        }
        .messageBanner($ratingsError, type: .error)
        .confirmationDialog(
            Text("settings.ratings.delete.confirm"),
            isPresented: $isConfirmingRatings,
            titleVisibility: .visible
        ) {
            Button(String(localized: "settings.ratings.delete"), role: .destructive) {
                Task { await deleteRatings() }
            }
        }
        .confirmationDialog(
            Text("library.signOut.confirm"),
            isPresented: $isConfirmingSignOut,
            titleVisibility: .visible
        ) {
            Button(String(localized: "library.signOut"), role: .destructive) {
                Task { await app.signOut() }
            }
        }
    }

    private func deleteRatings() async {
        do {
            try await app.ratings.removeAll()
            try await app.comments.eraseAll()
        } catch {
            ratingsError = String(localized: "settings.ratings.delete.error")
        }
    }

    /// The permission App Review 5.1.2(i) asks for, off until the person turns it on: the footer
    /// says who gets the data and what it is, so the switch is the row right above it.
    private var aiSection: some View {
        FormSection(
            header: String(localized: "settings.privacy.header"),
            footer: [
                String(localized: "settings.ai.footer.who"),
                String(localized: "settings.ai.footer.what"),
                String(localized: "settings.ai.footer.more"),
                String(localized: "settings.ai.footer.off"),
            ].joined(separator: " ")
        ) {
            UniversalRow(
                String(localized: "settings.ai"),
                icon: "sparkles",
                hint: String(localized: "settings.ai.hint"),
                accessory: .toggle($sendsDataToAI)
            )
        }
    }

    /// A push for every trophy, the app closed or not (docs/assistant.md §9), and what of the trophies
    /// and the story shows at once.
    private var trophiesSection: some View {
        VStack(alignment: .leading, spacing: AppSpacing.md) {
            if let message = app.alerts.errorMessage {
                MessageBanner(message: message, type: .error)
            }
            FormSection(header: String(localized: "settings.trophies.header")) {
                if app.alerts.isAvailable {
                    UniversalRow(
                        String(localized: "settings.alerts"),
                        icon: "bell.badge",
                        hint: alertsHint,
                        accessory: .toggle(alertsSwitch)
                    )
                }
                UniversalRow(
                    String(localized: "settings.hiddenTrophies"),
                    icon: "eye",
                    hint: String(localized: "settings.hiddenTrophies.hint"),
                    accessory: .toggle($showsHiddenTrophies)
                )
                UniversalRow(
                    String(localized: "settings.spoilers"),
                    icon: "text.book.closed",
                    hint: String(localized: "settings.spoilers.hint"),
                    accessory: .toggle($showsSpoilers)
                )
            }
        }
    }

    private var alertsHint: String {
        if app.alerts.isWorking { return String(localized: "settings.alerts.working") }
        if app.alerts.state == .paused { return String(localized: "settings.alerts.paused") }
        return app.alerts.isOn ? String(localized: "settings.alerts.on") : String(localized: "settings.alerts.hint")
    }

    /// On asks Sony's sign-in once more: the server gets a code of its own, never the app's tokens.
    private var alertsSwitch: Binding<Bool> {
        Binding(
            get: { app.alerts.isOn || app.alerts.isWorking },
            set: { isOn in
                if isOn {
                    app.alerts.errorMessage = nil
                    isShowingAlertsSignIn = true
                } else {
                    Task { await app.alerts.turnOff() }
                }
            }
        )
    }

    /// "1.0 (18)": the version and the build, as TestFlight shows them.
    private static var version: String {
        let info = Bundle.main.infoDictionary
        let version = info?["CFBundleShortVersionString"] as? String ?? "?"
        let build = info?["CFBundleVersion"] as? String ?? "?"
        return "\(version) (\(build))"
    }
}

/// Who is signed in, when their games were last read, and the button that reads them now.
private struct SettingsAccountCard: View {
    let profile: ProfileRecord?
    @Environment(AppModel.self) private var app

    private var isSyncing: Bool {
        if case .syncing = app.sync.status { true } else { false }
    }

    private var synced: String {
        guard let date = app.sync.lastSyncedAt else { return String(localized: "settings.synced.never") }
        let time = Formatting.relativeTime(date)
        // "Just now" and "Yesterday" stand in a sentence here; an older date keeps its month's capital.
        let isRecent = Date().timeIntervalSince(date) < 86_400
        return String(localized: "settings.synced \(isRecent ? time.prefix(1).lowercased() + time.dropFirst() : time)")
    }

    var body: some View {
        HStack(spacing: AppSpacing.lg) {
            RemotePhoto(key: "avatar-\(profile?.accountId ?? "")", url: profile?.avatarURL)
                .frame(width: AppIconSize.Tile.lg, height: AppIconSize.Tile.lg)
                .clipShape(Circle())
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: AppSpacing.xxs) {
                Text(verbatim: profile?.onlineId ?? "PSN")
                    .font(AppTypography.bodyEmphasis)
                    .foregroundStyle(AppColors.Text.primary)
                    .lineLimit(1)
                Text(verbatim: synced)
                    .font(AppTypography.caption)
                    .foregroundStyle(AppColors.Text.secondary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityElement(children: .combine)
            Button {
                Task { await app.sync.sync(force: true) }
            } label: {
                ZStack {
                    if isSyncing {
                        ProgressView().controlSize(.small)
                    } else {
                        Icon("arrow.triangle.2.circlepath", size: AppIconSize.md, tint: .monochrome(AppColors.accent))
                    }
                }
                .frame(width: AppIconSize.Tile.sm, height: AppIconSize.Tile.sm)
                .background(AppColors.Background.containerStrong, in: Circle())
            }
            .buttonStyle(.bounce)
            .disabled(isSyncing)
            .accessibilityLabel(Text("profile.account.syncNow"))
        }
        .padding(AppSpacing.lg)
        .cardStyle()
    }
}

/// Platina Plus in Settings, on Platina's own ground with Plati on it.
private struct PlusCard: View {
    let isActive: Bool
    let action: () -> Void

    private static let platiSize: CGFloat = 84

    var body: some View {
        Button(action: action) {
            HStack(spacing: AppSpacing.md) {
                VStack(alignment: .leading, spacing: AppSpacing.xs) {
                    HStack(spacing: AppSpacing.sm) {
                        Icon("crown.fill", size: AppIconSize.md, tint: .monochrome(PlatinaColors.Story.gold))
                        Text("pro.name")
                            .font(AppTypography.h4)
                            .foregroundStyle(AppColors.Text.primary)
                    }
                    Text(verbatim: isActive ? String(localized: "pro.status.active") : String(localized: "pro.settings.hint"))
                        .font(AppTypography.caption)
                        .foregroundStyle(PlatinaColors.Card.quiet)
                        .multilineTextAlignment(.leading)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                PlatiCreature(mood: .idle, style: .compact)
                    .frame(width: Self.platiSize, height: Self.platiSize)
                    .accessibilityHidden(true)
            }
            .padding(.leading, AppSpacing.lg)
            .padding(.trailing, AppSpacing.md)
            .padding(.vertical, AppSpacing.sm)
            .background { PlatinaGround(light: .trailing, reach: 0.7, horizon: nil) }
            .platinaCardEdge()
            .accessibilityElement(children: .combine)
        }
        .buttonStyle(.bounce)
    }
}
