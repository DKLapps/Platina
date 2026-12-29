//  Temporary: does a held finger stop the year's story? (branch claude/year-story-look2, never merged)
import XCTest

final class StoryHoldTests: XCTestCase {
    @MainActor
    func testHold() throws {
        try run("still", drift: 0)
    }

    @MainActor
    func testHoldWithADriftingFinger() throws {
        try run("drift", drift: 0.03)
    }

    @MainActor
    private func run(_ name: String, drift: CGFloat) throws {
        let app = XCUIApplication()
        app.launchArguments = ["-ScreenshotDemo", "-ScreenshotScreen", "year", "-AppleLanguages", "(ru)", "-AppleLocale", "ru_RU"]
        app.launch()
        XCTAssertTrue(app.buttons["Поделиться"].waitForExistence(timeout: 60))
        sleep(1)
        let middle = app.coordinate(withNormalizedOffset: CGVector(dx: 0.6, dy: 0.5))
        let near = app.coordinate(withNormalizedOffset: CGVector(dx: 0.6 + drift, dy: 0.5))
        log(name, "before", app)
        if drift == 0 {
            middle.press(forDuration: 12)
        } else {
            middle.press(forDuration: 1, thenDragTo: near, withVelocity: 20, thenHoldForDuration: 10)
        }
        log(name, "released", app)
        sleep(6)
        log(name, "6 s later", app)
        middle.tap()
        sleep(1)
        log(name, "tapped", app)
        app.terminate()
    }

    @MainActor
    private func log(_ name: String, _ when: String, _ app: XCUIApplication) {
        let labels = app.staticTexts.allElementsBoundByIndex.prefix(8).map(\.label)
        print("PROBE \(name) | \(when) | \(Date().timeIntervalSince1970) | \(labels)")
    }
}
