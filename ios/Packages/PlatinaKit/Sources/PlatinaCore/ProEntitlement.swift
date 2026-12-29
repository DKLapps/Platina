import Foundation

/// What a StoreKit transaction says about Platina Plus.
public struct ProTransaction: Equatable, Sendable {
    public let id: UInt64
    /// Apple's signed transaction, for Plati's server.
    public let jws: String
    public let tier: ProTier
    public let expires: Date?
    public let isRevoked: Bool
    /// The person moved to the other plan: that plan's transaction counts, not this one.
    public let isUpgraded: Bool
    /// The plan bought: "….yearly" or "….monthly".
    public let productId: String

    public init(id: UInt64, jws: String, tier: ProTier, expires: Date?, isRevoked: Bool, isUpgraded: Bool, productId: String = "") {
        self.id = id
        self.jws = jws
        self.tier = tier
        self.expires = expires
        self.isRevoked = isRevoked
        self.isUpgraded = isUpgraded
        self.productId = productId
    }
}

/// Which transaction gives the person Platina Plus now.
///
/// On iOS 27 StoreKit's list of current entitlements can stay empty for a live subscription, right
/// after the purchase and after a relaunch too (TestFlight 1.3 (57) on iOS 27.3, 2026-12-29): the
/// person had paid and stayed on the free plan. When the list has nothing, the latest transaction
/// of each product and the one the App Store has just handed over count, unless they are over,
/// refunded or replaced by another plan.
public struct ProEntitlement: Sendable {
    private var received: ProTransaction?

    public init() {}

    /// A transaction from a purchase or from `Transaction.updates` (a renewal, a refund).
    public mutating func receive(_ transaction: ProTransaction) {
        if !transaction.isRevoked {
            received = transaction
        } else if received?.id == transaction.id {
            received = nil
        }
    }

    /// `listed`: StoreKit's current entitlements; `latest`: the latest transaction of each product.
    public mutating func current(listed: [ProTransaction], latest: [ProTransaction], at now: Date = .now) -> ProTransaction? {
        if let refunded = received, latest.contains(where: { $0.id == refunded.id && $0.isRevoked }) {
            received = nil
        }
        if let known = listed.last(where: { !$0.isRevoked }) { return known }
        return (latest + [received].compactMap { $0 })
            .filter { !$0.isRevoked && !$0.isUpgraded && ($0.expires.map { $0 > now } ?? false) }
            .max { ($0.expires ?? .distantPast) < ($1.expires ?? .distantPast) }
    }
}
