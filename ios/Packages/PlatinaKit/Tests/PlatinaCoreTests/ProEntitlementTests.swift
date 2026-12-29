import Foundation
import Testing
@testable import PlatinaCore

@Suite struct ProEntitlementTests {
    private let now = Date(timeIntervalSince1970: 1_798_520_000)

    private func transaction(_ id: UInt64, tier: ProTier = .trial, endsIn: TimeInterval = 86_400, isRevoked: Bool = false) -> ProTransaction {
        ProTransaction(id: id, jws: "jws-\(id)", tier: tier, expires: now.addingTimeInterval(endsIn), isRevoked: isRevoked)
    }

    @Test func aPurchaseCountsBeforeTheStoreListsIt() {
        var entitlement = ProEntitlement()
        entitlement.receive(transaction(1))
        let current = entitlement.current(listed: [], at: now)
        #expect(current == transaction(1))
    }

    @Test func nothingBoughtIsFree() {
        var entitlement = ProEntitlement()
        let current = entitlement.current(listed: [], at: now)
        #expect(current == nil)
    }

    @Test func theStoresListWinsAndThenDecidesAlone() {
        var entitlement = ProEntitlement()
        entitlement.receive(transaction(1))
        let listed = entitlement.current(listed: [transaction(2, tier: .pro)], at: now)
        #expect(listed == transaction(2, tier: .pro))
        let after = entitlement.current(listed: [], at: now)
        #expect(after == nil)
    }

    @Test func anExpiredPurchaseDoesNotCount() {
        var entitlement = ProEntitlement()
        entitlement.receive(transaction(1, endsIn: -1))
        let current = entitlement.current(listed: [], at: now)
        #expect(current == nil)
    }

    @Test func aRefundTakesPlusAway() {
        var entitlement = ProEntitlement()
        entitlement.receive(transaction(1))
        entitlement.receive(transaction(1, isRevoked: true))
        let current = entitlement.current(listed: [], at: now)
        #expect(current == nil)
    }

    @Test func anOlderRefundKeepsTheNewPurchase() {
        var entitlement = ProEntitlement()
        entitlement.receive(transaction(2))
        entitlement.receive(transaction(1, isRevoked: true))
        let current = entitlement.current(listed: [], at: now)
        #expect(current == transaction(2))
    }
}
