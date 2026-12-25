//
//  AnalyticsCheckTests.swift
//  PlatinaUITests
//
//  Sends the app's statistics to PostHog from a simulator, to see that each event arrives and the
//  funnels count it (Actions → Analytics check; docs/domains/analytics.md, «Проверка»). The app
//  runs with `-AnalyticsCheck`: its events carry `is_check` and `$is_emulator`, so the project's
//  test filter keeps them out of the charts. First the real app up to Sony's page, then its demo
//  screen by screen, and Platina Pro bought from a StoreKit test store (Products.storekit): no PSN,
//  no money, no App Store.
//

import StoreKitTest
import XCTest

final class AnalyticsCheckTests: XCTestCase {
    override func setUpWithError() throws {
        continueAfterFailure = true
    }

    /// The sign-in, Sony's page opened and closed.
    @MainActor
    func test1FirstLaunch() throws {
        let app = launch([])
        tap(app.buttons["Sign in with PlayStation Network"], "Sign in")
        tap(app.buttons["Cancel"], "Cancel")
        leave(app)
    }

    /// The main screens of the demo: a game, its guide, a trophy, a chapter, the year; Plati's
    /// scripted question and answer come with each.
    @MainActor
    func test2Screens() throws {
        let game = launch(["-ScreenshotDemo", "-ScreenshotScreen", "game"])
        sleep(8)
        // The chip starts under the glass tab bar: XCTest calls it hittable there, and the tap goes
        // to the bar. So it is scrolled up first, and the tap has to pick it.
        let guide = game.buttons["Guide"].firstMatch
        XCTAssertTrue(guide.waitForExistence(timeout: 30), "Guide: not on the screen")
        for _ in 0..<4 where guide.frame.maxY > game.frame.height * 0.6 { game.swipeUp(velocity: .slow) }
        guide.tap()
        let picked = expectation(for: NSPredicate(format: "isSelected == true"), evaluatedWith: guide)
        XCTAssertEqual(
            XCTWaiter.wait(for: [picked], timeout: 5), .completed,
            "Guide: the tap at \(guide.frame) of \(game.frame) did not pick it"
        )
        sleep(2)
        leave(game)
        for screen in ["trophy", "chapter", "year"] {
            let app = launch(["-ScreenshotDemo", "-ScreenshotScreen", screen])
            sleep(8)
            leave(app)
        }
    }

    /// Platina Pro's screen, closed; then the yearly plan with its trial, bought.
    @MainActor
    func test3Pro() throws {
        let store = try SKTestSession(configurationFileNamed: "Products")
        store.resetToDefaultState()
        store.clearTransactions()
        store.disableDialogs = true

        let looked = launch(["-ScreenshotDemo", "-ScreenshotScreen", "pro"])
        tap(looked.buttons["Close"], "Close")
        leave(looked)

        let bought = launch(["-ScreenshotDemo", "-ScreenshotScreen", "pro"])
        // The year is picked; the button names its trial once the store's prices are on the screen.
        tap(bought.buttons["Try 7 days free"], "The yearly plan's button")
        sleep(8)
        XCTAssertEqual(store.allTransactions().map(\.productIdentifier), ["dakacom.Platina.pro.yearly"])
        // Bought: the screen closes by itself. A test that only looked at the store passed with the
        // app stuck or gone after the purchase.
        XCTAssertEqual(bought.state, .runningForeground, "The app is gone after the purchase")
        XCTAssertTrue(
            bought.buttons["Close"].waitForNonExistence(timeout: 15),
            "Pro's screen did not close after the purchase: \(bought.staticTexts.allElementsBoundByIndex.prefix(20).map(\.label))"
        )
        leave(bought)

        // Once more, plain: what the last run could not send goes out now, a crash's report too.
        let after = launch(["-ScreenshotDemo", "-ScreenshotScreen", "profile"])
        sleep(10)
        leave(after)
    }

    @MainActor
    private func launch(_ arguments: [String]) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-AnalyticsCheck", "-AppleLanguages", "(en)", "-AppleLocale", "en_US"] + arguments
        app.launch()
        XCTAssertTrue(app.wait(for: .runningForeground, timeout: 60), "the app did not start")
        return app
    }

    @MainActor
    private func tap(_ element: XCUIElement, _ name: String) {
        guard element.waitForExistence(timeout: 30) else { return XCTFail("\(name): not on the screen") }
        element.tap()
    }

    /// To the background, where the SDK sends what is left, then out.
    @MainActor
    private func leave(_ app: XCUIApplication) {
        XCUIDevice.shared.press(.home)
        sleep(4)
        app.terminate()
    }
}
