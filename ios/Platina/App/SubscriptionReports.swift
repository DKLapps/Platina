import Foundation
import PlatinaCore
import RevenueCat
import StoreKit
import os

/// RevenueCat (docs/domains/analytics.md, «RevenueCat»): Platina Pro's trials, renewals and
/// cancellations in its charts, and from there in PostHog. The only file that imports RevenueCat.
///
/// It only watches. The app sells and finishes the purchases itself (`ProStore`, StoreKit 2), and
/// Plati's server checks Apple's signature itself, so with RevenueCat down, slow or not set up Pro
/// is bought, restored and works the same. A subscription bought before RevenueCat was in the app
/// is found by the SDK on the next opening and reported too.
///
/// The person is RevenueCat's random id. Off while the key in Info.plist (`RevenueCatAPIKey`, the
/// public `appl_…` one) is empty, and in our own runs (`ProductAnalytics.isOwnRun`).
@MainActor
final class SubscriptionReports {
    static let shared = SubscriptionReports()

    nonisolated static let apiKeyPlistKey = "RevenueCatAPIKey"

    private let log = Logger(subsystem: "Platina", category: "SubscriptionReports")
    private var isConfigured = false

    private init() {}

    /// Call once at launch, after `ProductAnalytics.configure()`, whose install id it takes.
    func configure(bundle: Bundle = .main) {
        guard !isConfigured, !ProductAnalytics.isOwnRun || ProductAnalytics.isCheck else { return }
        let key = (bundle.object(forInfoDictionaryKey: Self.apiKeyPlistKey) as? String ?? "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard key.hasPrefix("appl_") else {
            log.notice("RevenueCat key not set: subscriptions are not reported")
            return
        }
        Purchases.logLevel = .warn
        Purchases.configure(
            with: Configuration.Builder(withAPIKey: key)
                .with(purchasesAreCompletedBy: .myApp, storeKitVersion: .storeKit2)
                .build()
        )
        isConfigured = true
        reportAppleAds()
        link(ProductAnalytics.shared.distinctId)
    }

    /// Which Apple Ads campaign brought the install: RevenueCat takes Apple's AdServices token once
    /// and learns the campaign and the keyword from Apple, so trials and purchases show under it
    /// (docs/domains/analytics.md, «Apple Ads»). The token does not name the person and needs no
    /// tracking prompt. Not taken while the anonymous statistics are off.
    private func reportAppleAds() {
        guard ProductAnalytics.isEnabled, !ProductAnalytics.isOwnRun else { return }
        Purchases.shared.attribution.enableAdServicesAttributionTokenCollection()
    }

    /// PostHog's install id, so RevenueCat's events join the same person; nil (the statistics are
    /// off) takes it away.
    func link(_ distinctId: String?) {
        guard isConfigured else { return }
        Purchases.shared.attribution.setPostHogUserID(distinctId)
        ProductAnalytics.shared.linkPurchaseId(Purchases.shared.appUserID)
    }

    /// Platina Pro's screen opened: the purchase that follows carries what opened it.
    func paywallShown(from source: PaywallSource) {
        guard isConfigured else { return }
        Purchases.shared.attribution.setAttributes(["paywall_source": source.rawValue])
    }

    /// Tells RevenueCat of a purchase the app has already handled. A failure is not the person's:
    /// the SDK looks for unreported purchases on every opening.
    func record(_ result: Product.PurchaseResult) {
        guard isConfigured else { return }
        Task {
            do {
                _ = try await Purchases.shared.recordPurchase(result)
            } catch {
                log.error("RevenueCat did not take a purchase: \(String(describing: error), privacy: .public)")
            }
        }
    }
}
