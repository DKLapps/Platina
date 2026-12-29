import Foundation
import Testing
@testable import PlatinaCore

@Suite struct ProEntitlementTests {
    private let now = Date(timeIntervalSince1970: 1_798_520_000)

    private func transaction(
        _ id: UInt64, tier: ProTier = .trial, endsIn: TimeInterval = 86_400,
        isRevoked: Bool = false, isUpgraded: Bool = false
    ) -> ProTransaction {
        ProTransaction(
            id: id, jws: "jws-\(id)", tier: tier, expires: now.addingTimeInterval(endsIn),
            isRevoked: isRevoked, isUpgraded: isUpgraded
        )
    }

    private func current(
        received: [ProTransaction] = [], listed: [ProTransaction] = [], latest: [ProTransaction] = []
    ) -> ProTransaction? {
        var entitlement = ProEntitlement()
        for transaction in received { entitlement.receive(transaction) }
        return entitlement.current(listed: listed, latest: latest, at: now)
    }

    @Test func nothingBoughtIsFree() {
        #expect(current() == nil)
    }

    @Test func aPurchaseCountsBeforeTheStoreListsIt() {
        #expect(current(received: [transaction(1)]) == transaction(1))
    }

    /// iOS 27 after a relaunch: the list is empty, the latest transaction is there.
    @Test func theLatestTransactionCountsWhenTheListIsEmpty() {
        #expect(current(latest: [transaction(1)]) == transaction(1))
    }

    @Test func theStoresListWins() {
        let listed = transaction(2, tier: .pro)
        #expect(current(received: [transaction(1)], listed: [listed], latest: [transaction(1)]) == listed)
    }

    @Test func whatIsOverDoesNotCount() {
        #expect(current(received: [transaction(1, endsIn: -1)], latest: [transaction(1, endsIn: -1)]) == nil)
    }

    @Test func aRefundTakesPlusAway() {
        #expect(current(received: [transaction(1), transaction(1, isRevoked: true)]) == nil)
        #expect(current(latest: [transaction(1, isRevoked: true)]) == nil)
        #expect(current(received: [transaction(1)], latest: [transaction(1, isRevoked: true)]) == nil)
    }

    @Test func anOlderRefundKeepsTheNewPurchase() {
        #expect(current(received: [transaction(2), transaction(1, isRevoked: true)]) == transaction(2))
    }

    @Test func thePlanTheyMovedToCounts() {
        let old = transaction(1, endsIn: 900_000, isUpgraded: true)
        let new = transaction(2, tier: .pro, endsIn: 800_000)
        #expect(current(latest: [new, old]) == new)
    }

    @Test func aRenewalCountsOverTheTransactionBeforeIt() {
        let renewed = transaction(2, tier: .pro, endsIn: 172_800)
        #expect(current(received: [transaction(1)], latest: [renewed]) == renewed)
    }
}
