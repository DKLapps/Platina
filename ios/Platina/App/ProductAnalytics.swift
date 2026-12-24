import Foundation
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
///   texts, no game or trophy names.
/// - Off with Settings › "Anonymous usage statistics" (`isEnabledKey`, on by default), silent in
///   the screenshot demo and UI tests, and off while the key in Info.plist (`PostHogAPIKey`) is
///   empty.
@MainActor
final class ProductAnalytics {
    static let shared = ProductAnalytics()

    /// UserDefaults key of the Settings switch.
    nonisolated static let isEnabledKey = "analytics.enabled"
    /// Info.plist keys: the project's public key (`phc_…`, made to ship inside apps) and its host.
    nonisolated static let apiKeyPlistKey = "PostHogAPIKey"
    nonisolated static let hostPlistKey = "PostHogHost"

    private let log = Logger(subsystem: "Platina", category: "ProductAnalytics")
    private(set) var isConfigured = false

    private init() {}

    /// The Settings switch: on unless the person turned it off.
    static var isEnabled: Bool {
        UserDefaults.standard.object(forKey: isEnabledKey) as? Bool ?? true
    }

    /// Call once at launch, before any event.
    func configure(bundle: Bundle = .main) {
        guard !isConfigured, !ScreenshotDemo.isOn else { return }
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
        config.disableGeoIp = true
        // Crashes come back as `$exception` on the next launch: stack and type, no data.
        config.errorTrackingConfig.autoCapture = true
        config.sessionReplay = false
        config.surveys = false
        config.optOut = !Self.isEnabled
        PostHogSDK.shared.setup(config)
        isConfigured = true
    }

    /// The Settings switch moved.
    func setEnabled(_ on: Bool) {
        UserDefaults.standard.set(on, forKey: Self.isEnabledKey)
        guard isConfigured else { return }
        if on {
            PostHogSDK.shared.optIn()
        } else {
            PostHogSDK.shared.optOut()
        }
    }

    /// A step of the person's way through the app.
    func capture(_ event: ProductEvent) {
        guard isConfigured, Self.isEnabled else { return }
        PostHogSDK.shared.capture(event.rawValue)
    }

    /// Something failed where the person was: the area, and the error's type and code. Never
    /// the message, which can quote the person's data.
    func error(_ area: AppErrorArea, _ error: (any Error)? = nil) {
        guard isConfigured, Self.isEnabled else { return }
        var properties: [String: Any] = ["area": area.rawValue]
        if let error {
            let nsError = error as NSError
            properties["error_domain"] = Self.safeToken(nsError.domain)
            properties["error_code"] = nsError.code
            properties["error_type"] = Self.safeToken(String(describing: type(of: error)))
        }
        PostHogSDK.shared.capture("app_error", properties: properties)
    }

    /// A type name or an error domain: ASCII letters, digits and `._-:`, at most 80, so nothing
    /// the person typed can ride along.
    nonisolated static func safeToken(_ raw: String) -> String {
        let allowed = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789._-:")
        let kept: String.UnicodeScalarView = raw.unicodeScalars.filter { allowed.contains($0) }
        return String(String(kept).prefix(80))
    }
}

/// The steps counted, a fixed list. The names are the standard of the owner's apps (Warehouse,
/// docs/setup.md, «PostHog»): `onboarding_done` is its funnel's second step.
enum ProductEvent: String, Sendable {
    /// The first launch is over: signed in, the first library loaded, notifications asked about
    /// (`NotificationQuestion`). Once an install.
    case onboardingDone = "onboarding_done"
    /// Signed in to PSN.
    case signedIn = "psn_signed_in"
    /// A play session started.
    case sessionStarted = "session_started"
    /// A message to Plati.
    case platiMessage = "plati_message"
    /// Platina Pro bought (a trial counts).
    case proPurchased = "pro_purchased"
}

/// Where an error happened, from a fixed list.
enum AppErrorArea: String, Sendable {
    /// Signing in to PSN failed.
    case signIn = "sign_in"
    /// PSN ended the session: the person was sent back to sign in.
    case sessionExpired = "session_expired"
    /// Plati's answer failed (network, server, limits).
    case plati
}
