import Foundation
import Observation
import PlatinaCore
import StoreKit
import Synchronization

/// Platina Pro: the subscription through StoreKit 2 (docs/decisions/2026-12-21-platina-pro.md).
/// The app sends the current transaction's signed JWS to Plati's server in `x-platina-pro`
/// (`ProSigner`); the server checks Apple's signature and lifts the free limits.
@MainActor
@Observable
final class ProStore {
    /// The products of the subscription group, the yearly one first.
    static let productIds = ["dakacom.Platina.pro.yearly", "dakacom.Platina.pro.monthly"]

    /// The JWS of the current transaction, read by the server's client off the main actor.
    final class Subscription: Sendable {
        private let jws = Mutex<String?>(nil)

        func get() -> String? { jws.withLock { $0 } }
        fileprivate func set(_ value: String?) { jws.withLock { $0 = value } }
    }

    /// The subscription the person has, for the screen of those who have it.
    struct Plan: Equatable {
        let isYearly: Bool
        let isTrial: Bool
        /// Paid until then.
        let until: Date?
        /// Whether it goes on after that; nil until the App Store told.
        var renews: Bool?
    }

    private(set) var products: [Product] = []
    private(set) var isPro = false
    private(set) var plan: Plan?
    /// The products could not be loaded (no network, or not in App Store Connect yet).
    private(set) var failedToLoad = false
    nonisolated let subscription = Subscription()

    private var updates: Task<Void, Never>?
    private var entitlement = ProEntitlement()

    /// Listens to transactions made outside the app (renewals, Family Sharing, refunds),
    /// then reads what the person has now.
    func start() {
        guard updates == nil else { return }
        updates = Task { [weak self] in
            for await result in Transaction.updates {
                if case .verified(let transaction) = result {
                    self?.receive(transaction, jws: result.jwsRepresentation)
                    await transaction.finish()
                }
                await self?.refresh()
            }
        }
        Task {
            await refresh()
            await loadProducts()
        }
    }

    func loadProducts() async {
        do {
            let loaded = try await Product.products(for: Self.productIds)
            products = Self.productIds.compactMap { id in loaded.first { $0.id == id } }
            failedToLoad = products.isEmpty
        } catch {
            failedToLoad = true
        }
    }

    /// The person's current Pro transaction: its JWS goes to the server. The latest transactions
    /// stand in when iOS 27 leaves the list of current entitlements empty (`ProEntitlement`).
    func refresh() async {
        var listed: [ProTransaction] = []
        for await result in Transaction.currentEntitlements {
            guard case .verified(let transaction) = result,
                  let known = Self.proTransaction(transaction, jws: result.jwsRepresentation) else { continue }
            listed.append(known)
        }
        var latest: [ProTransaction] = []
        if listed.isEmpty {
            for id in Self.productIds {
                guard let result = await Transaction.latest(for: id), case .verified(let transaction) = result,
                      let known = Self.proTransaction(transaction, jws: result.jwsRepresentation) else { continue }
                latest.append(known)
            }
        }
        let current = entitlement.current(listed: listed, latest: latest)
        subscription.set(current?.jws)
        isPro = current != nil
        let renews = plan?.renews
        plan = current.map {
            Plan(isYearly: $0.productId == Self.productIds[0], isTrial: $0.tier == .trial, until: $0.expires, renews: renews)
        }
        ProductAnalytics.shared.setTier(current?.tier ?? .free)
    }

    /// Whether the subscription renews or was cancelled: asked when the person looks at it.
    func loadRenewal() async {
        if products.isEmpty { await loadProducts() }
        guard let subscription = products.first?.subscription, let statuses = try? await subscription.status else { return }
        for status in statuses where status.state != .expired && status.state != .revoked {
            if case .verified(let renewal) = status.renewalInfo { plan?.renews = renewal.willAutoRenew }
        }
    }

    /// The demo's subscriber, for the pictures of their screens.
    func showDemo() {
        isPro = true
        plan = Plan(isYearly: false, isTrial: false, until: Calendar.current.date(byAdding: .day, value: 24, to: .now), renews: true)
    }

    /// The App Store handed this transaction over: it counts even while the list of current
    /// entitlements does not have it yet.
    private func receive(_ transaction: Transaction, jws: String) {
        guard let known = Self.proTransaction(transaction, jws: jws) else { return }
        entitlement.receive(known)
    }

    /// Nil for a transaction that is not Platina Plus.
    private static func proTransaction(_ transaction: Transaction, jws: String) -> ProTransaction? {
        guard productIds.contains(transaction.productID) else { return nil }
        return ProTransaction(
            id: transaction.id,
            jws: jws,
            tier: transaction.offer?.paymentMode == .freeTrial ? .trial : .pro,
            expires: transaction.expirationDate,
            isRevoked: transaction.revocationDate != nil,
            isUpgraded: transaction.isUpgraded,
            productId: transaction.productID
        )
    }

    /// What `purchase(_:)` of SwiftUI returned: a verified transaction becomes Pro at once.
    /// Returns true when the person is Pro now.
    func handle(_ result: Product.PurchaseResult) async -> Bool {
        if case .success(let verification) = result, case .verified(let transaction) = verification {
            receive(transaction, jws: verification.jwsRepresentation)
            await transaction.finish()
        }
        await refresh()
        SubscriptionReports.shared.record(result)
        return isPro
    }

    /// "Restore purchases": asks the App Store for the account's transactions.
    func restore() async {
        try? await AppStore.sync()
        await refresh()
    }

    /// A product's free trial, when it has one and the person can still take it.
    func trial(of product: Product) async -> Product.SubscriptionOffer? {
        guard let subscription = product.subscription,
              let offer = subscription.introductoryOffer,
              offer.paymentMode == .freeTrial,
              await subscription.isEligibleForIntroOffer else { return nil }
        return offer
    }
}
