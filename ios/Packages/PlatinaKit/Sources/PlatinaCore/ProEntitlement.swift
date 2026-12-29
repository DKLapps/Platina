import Foundation

/// What a StoreKit transaction says about Platina Plus.
public struct ProTransaction: Equatable, Sendable {
    public let id: UInt64
    /// Apple's signed transaction, for Plati's server.
    public let jws: String
    public let tier: ProTier
    public let expires: Date?
    public let isRevoked: Bool

    public init(id: UInt64, jws: String, tier: ProTier, expires: Date?, isRevoked: Bool) {
        self.id = id
        self.jws = jws
        self.tier = tier
        self.expires = expires
        self.isRevoked = isRevoked
    }
}

/// Which transaction gives the person Platina Plus now. On an iPhone StoreKit's list of current
/// entitlements was still empty right after a purchase (TestFlight 1.3 (57), 2026-12-29), so the
/// person had paid and stayed on the free plan until the next launch. The transaction the App
/// Store has just handed over counts until the list has one.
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

    /// `listed`: StoreKit's current entitlements.
    public mutating func current(listed: [ProTransaction], at now: Date = .now) -> ProTransaction? {
        if let known = listed.last(where: { !$0.isRevoked }) {
            // From here on the list alone tells when Plus ends.
            received = nil
            return known
        }
        guard let received, received.expires.map({ $0 > now }) ?? true else { return nil }
        return received
    }
}
