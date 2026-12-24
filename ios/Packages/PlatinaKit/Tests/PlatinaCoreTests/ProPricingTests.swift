import Foundation
import Testing
@testable import PlatinaCore

@Suite("Pro pricing")
struct ProPricingTests {
    @Test("The year against twelve months, rounded down")
    func savings() throws {
        let yearly = try #require(Decimal(string: "34.99"))
        let monthly = try #require(Decimal(string: "4.99"))
        #expect(ProPricing.savingsPercent(yearly: yearly, monthly: monthly) == 41)
        #expect(ProPricing.savingsPercent(yearly: 60, monthly: 10) == 50)
        #expect(ProPricing.savingsPercent(yearly: 17_990, monthly: 2_490) == 39)
    }

    @Test("A year that is not cheaper says nothing")
    func noSavings() {
        #expect(ProPricing.savingsPercent(yearly: 120, monthly: 10) == nil)
        #expect(ProPricing.savingsPercent(yearly: 130, monthly: 10) == nil)
        #expect(ProPricing.savingsPercent(yearly: 119.9, monthly: 10) == nil)
        #expect(ProPricing.savingsPercent(yearly: 0, monthly: 0) == nil)
    }
}
