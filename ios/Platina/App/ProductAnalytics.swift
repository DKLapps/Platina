import Foundation
import PSNKit
import PlatinaCore
import PostHog
import os

/// PostHog (docs/domains/analytics.md): how far people get, whether they come back and where they
/// run into errors. The only file that imports PostHog.
///
/// - The person is a random install id the SDK makes: no account, no PSN id, no device or
///   advertising identifier, no GeoIP.
/// - What goes out: the app's lifecycle (installed, opened, backgrounded), a few steps from a
///   fixed list (`ProductEvent`), `app_error` (an area from a fixed list, the error's type and
///   code, never its message) and crashes. No session replay, no screen names, no taps, no
///   texts, no game or trophy names. Each event carries the person's plan (`plan`).
/// - Off with Settings › "Anonymous usage statistics" (`isEnabledKey`, on by default) and while the
///   key in Info.plist (`PostHogAPIKey`) is empty. Silent in a Debug build, on a simulator (CI) and
///   in the screenshot demo, unless launched with `-AnalyticsCheck`.
@MainActor
final class ProductAnalytics {
    static let shared = ProductAnalytics()

    /// UserDefaults key of the Settings switch.
    nonisolated static let isEnabledKey = "analytics.enabled"
    /// Info.plist keys: the project's public key (`phc_…`, made to ship inside apps) and its host.
    nonisolated static let apiKeyPlistKey = "PostHogAPIKey"
    nonisolated static let hostPlistKey = "PostHogHost"

    /// A run of our own that must not count: a Debug build, a simulator (CI's installs were most of
    /// the project's people on 2026-12-24) or the screenshot demo.
    nonisolated static let isOwnRun: Bool = {
        #if DEBUG || targetEnvironment(simulator)
        return true
        #else
        return ScreenshotDemo.isOn
        #endif
    }()
    /// `-AnalyticsCheck`: such a run sends its events after all, marked `is_check`, to see them in
    /// PostHog (docs/domains/analytics.md, «Проверка»).
    nonisolated static let isCheck = isOwnRun && ProcessInfo.processInfo.arguments.contains("-AnalyticsCheck")

    private let log = Logger(subsystem: "Platina", category: "ProductAnalytics")
    private(set) var isConfigured = false

    private init() {}

    /// The Settings switch: on unless the person turned it off.
    static var isEnabled: Bool {
        UserDefaults.standard.object(forKey: isEnabledKey) as? Bool ?? true
    }

    /// Call once at launch, before any event.
    func configure(bundle: Bundle = .main) {
        guard !isConfigured, !Self.isOwnRun || Self.isCheck else { return }
        let key = (bundle.object(forInfoDictionaryKey: Self.apiKeyPlistKey) as? String ?? "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard key.hasPrefix("phc_") else {
            log.notice("PostHog key not set: product analytics off")
            return
        }
        let host = bundle.object(forInfoDictionaryKey: Self.hostPlistKey) as? String ?? ""

        let config = PostHogConfig(projectToken: key, host: host)
        // Anonymous people get profiles: retention and funnels by person without identify().
        config.personProfiles = .always
        // "Application Installed / Opened / Backgrounded": retention by person.
        config.captureApplicationLifecycleEvents = true
        // UIKit controller names say nothing in a SwiftUI app.
        config.captureScreenViews = false
        // On by default in the SDK: quick taps in one place would go out with the view under the
        // finger and its text. The policy promises no taps.
        config.rageClickConfig.enabled = false
        config.captureAutocaptureElementText = false
        config.disableGeoIp = true
        // Crashes come back as `$exception` on the next launch: stack and type, no data.
        config.errorTrackingConfig.autoCapture = true
        config.sessionReplay = false
        config.surveys = false
        config.optOut = !Self.isEnabled
        if Self.isCheck { config.flushAt = 1 }
        PostHogSDK.shared.setup(config)
        isConfigured = true
        if Self.isCheck { PostHogSDK.shared.register(["is_check": true]) }
    }

    /// The install id PostHog uses, for RevenueCat's `$posthogUserId`: the subscription's events
    /// land on the same person. Nil when the statistics are off.
    var distinctId: String? {
        guard isConfigured, Self.isEnabled else { return nil }
        return PostHogSDK.shared.getDistinctId()
    }

    /// RevenueCat's app user id joined to this person, once per id: the events RevenueCat sent
    /// under it before it learned `$posthogUserId` move onto the app's person. Both are random.
    func linkPurchaseId(_ appUserID: String) {
        guard let distinctId, !appUserID.isEmpty, appUserID != distinctId,
              UserDefaults.standard.string(forKey: Self.linkedPurchaseIdKey) != appUserID else { return }
        PostHogSDK.shared.alias(appUserID)
        UserDefaults.standard.set(appUserID, forKey: Self.linkedPurchaseIdKey)
    }

    private static let linkedPurchaseIdKey = "analytics.linkedPurchaseId"

    /// The person's plan now: it goes with every event from here on.
    func setTier(_ tier: ProTier) {
        guard isConfigured, tier != lastTier else { return }
        lastTier = tier
        PostHogSDK.shared.register(["plan": tier.rawValue])
    }

    private var lastTier: ProTier?

    /// The Settings switch moved.
    func setEnabled(_ on: Bool) {
        UserDefaults.standard.set(on, forKey: Self.isEnabledKey)
        guard isConfigured else { return }
        if on {
            PostHogSDK.shared.optIn()
        } else {
            PostHogSDK.shared.optOut()
        }
        SubscriptionReports.shared.link(distinctId)
    }

    /// A step of the person's way through the app.
    func capture(_ event: ProductEvent) {
        guard isConfigured, Self.isEnabled else { return }
        PostHogSDK.shared.capture(event.name, properties: event.properties)
    }

    /// A screen opened (`View.countsOpening`): its second copy, built in the same moment, is not
    /// another opening.
    func captureOpening(_ event: ProductEvent) {
        guard openings.counts(event) else { return }
        capture(event)
    }

    private var openings = OpeningFilter()

    /// The same, once per install: what a person passes only the first time.
    func captureOnce(_ event: ProductEvent) {
        guard isConfigured, Self.isEnabled else { return }
        let key = "analytics.once.\(event.name)"
        guard !UserDefaults.standard.bool(forKey: key) else { return }
        UserDefaults.standard.set(true, forKey: key)
        capture(event)
    }

    /// Something failed where the person was: the area, and the error's type and code. Never
    /// the message, which can quote the person's data.
    func error(_ area: AppErrorArea, _ error: (any Error)? = nil, reason: String? = nil) {
        guard isConfigured, Self.isEnabled else { return }
        var properties: [String: Any] = ["area": area.rawValue]
        if let error {
            let nsError = error as NSError
            properties["error_domain"] = ProductEvent.safeToken(nsError.domain)
            properties["error_code"] = nsError.code
            properties["error_type"] = ProductEvent.safeToken(String(describing: type(of: error)))
        }
        if let reason = reason ?? (error as? PSNError)?.analyticsReason {
            properties["reason"] = ProductEvent.safeToken(reason)
        }
        PostHogSDK.shared.capture("app_error", properties: properties)
    }
}

/// Where an error happened, from a fixed list.
enum AppErrorArea: String, Sendable {
    /// Signing in to PSN failed.
    case signIn = "sign_in"
    /// PSN ended the session: the person was sent back to sign in.
    case sessionExpired = "session_expired"
    /// The library could not be loaded from PSN.
    case sync
    /// Plati's answer failed (network, server); the free limit is not an error.
    case plati
    /// A purchase failed on Platina Pro's screen.
    case purchase
}
