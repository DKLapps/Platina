import Foundation
import Testing
import PSNKit
@testable import PlatinaCore

/// The anonymous statistics carry only fixed words (docs/domains/analytics.md): the privacy policy
/// promises it.
@Suite struct ProductEventTests {
    @Test func namesTheOwnersAppsShare() {
        #expect(ProductEvent.onboardingDone.name == "onboarding_done")
        #expect(ProductEvent.signedIn(.sony).name == "psn_signed_in")
        #expect(ProductEvent.sessionStarted.name == "session_started")
        #expect(ProductEvent.platiMessage(.game, hasPhoto: false).name == "plati_message")
        #expect(ProductEvent.proPurchased(.annual, isTrial: true).name == "pro_purchased")
    }

    @Test func paywallCarriesTenrasProperties() {
        let event = ProductEvent.paywall(.purchaseStarted, source: .plati, plan: .annual)
        #expect(event.name == "paywall")
        #expect(event.properties == ["paywall_step": "purchase_started", "paywall_source": "plati", "paywall_plan": "annual"])
        #expect(ProductEvent.paywall(.shown, source: .settings, plan: nil).properties["paywall_plan"] == "none")
    }

    @Test func freeTextNeverRidesAlong() {
        let typed = "Как пройти Эльдена? me@example.com 100%"
        for event in [
            ProductEvent.platiAnswer(.general, result: typed), .guideFailed(.guide, reason: typed), .onboardingStep(typed),
        ] {
            for value in event.properties.values {
                let isPlain = value.utf8.allSatisfy { $0 > 32 && $0 < 127 } && !value.contains("@") && value.count <= 80
                #expect(isPlain, "\(value)")
            }
        }
    }

    @Test func plansByProduct() {
        #expect(ProPlan(productId: "dakacom.Platina.pro.monthly") == .monthly)
        #expect(ProPlan(productId: "dakacom.Platina.pro.yearly") == .annual)
    }

    @Test func psnErrorsWithoutTheirMessages() {
        #expect(PSNError.http(status: 403, code: 2_240_526, message: "Denied for NightRider").analyticsReason == "http_403")
        #expect(PSNError.transport("GET /users/12345 timed out").analyticsReason == "transport")
        #expect(PSNError.decoding("NightRider").analyticsReason == "decoding")
    }
}
