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

    private(set) var products: [Product] = []
    private(set) var isPro = false
    /// The products could not be loaded (no network, or not in App Store Connect yet).
    private(set) var failedToLoad = false
    nonisolated let subscription = Subscription()

    private var updates: Task<Void, Never>?

    /// Listens to transactions made outside the app (renewals, Family Sharing, refunds),
    /// then reads what the person has now.
    func start() {
        guard updates == nil else { return }
        updates = Task { [weak self] in
            for await result in Transaction.updates {
                if case .verified(let transaction) = result {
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

    /// The person's current Pro transaction: its JWS goes to the server.
    func refresh() async {
        var current: String?
        var tier = ProTier.free
        for await result in Transaction.currentEntitlements {
            guard case .verified(let transaction) = result,
                  Self.productIds.contains(transaction.productID),
                  transaction.revocationDate == nil else { continue }
            current = result.jwsRepresentation
            tier = transaction.offer?.paymentMode == .freeTrial ? .trial : .pro
        }
        subscription.set(current)
        isPro = current != nil
        ProductAnalytics.shared.setTier(tier)
    }

    /// What `purchase(_:)` of SwiftUI returned: a verified transaction becomes Pro at once.
    /// Returns true when the person is Pro now.
    func handle(_ result: Product.PurchaseResult) async -> Bool {
        if case .success(let verification) = result, case .verified(let transaction) = verification {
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
