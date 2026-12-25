//
//  ScreenshotCaptureTests.swift
//  PlatinaUITests
//
//  The App Store's screenshots (scripts/capture_screenshots.sh): the app is launched once per
//  screen in its demo (`-ScreenshotDemo`: a made-up library in memory, art drawn on the device,
//  Plati from a script) and opens that screen itself (`-ScreenshotScreen`), so the test only waits
//  and keeps a full-resolution picture of it as an attachment, named "NN-screen".
//
//  Environment (TEST_RUNNER_ prefix on xcodebuild):
//    SCREENSHOT_LANGUAGE   the app's language: "ru" or "en"
//    SCREENSHOT_LOCALE     its locale: "ru_RU", "en_US"
//    SCREENSHOT_SCREENS    the screens, comma-separated (default: all of them)
//

import XCTest

final class ScreenshotCaptureTests: XCTestCase {
    /// In the store's order: what Platina is first.
    /// The `extras` last and only when asked: Platina Pro's screen for App Review and the screens
    /// the store does not show.
    private static let screens = ["path", "game", "plati", "chapter", "session", "walkthrough", "guide", "profile", "library"] + extras
    private static let extras = ["pro", "trophy", "platinum", "year", "bare", "crown", "hat", "taqiya", "dressed", "wardrobe", "closet", "pathPlain", "steps"]

    override func setUpWithError() throws {
        continueAfterFailure = true
    }

    @MainActor
    func testCaptureStoreScreens() throws {
        let environment = ProcessInfo.processInfo.environment
        let language = environment["SCREENSHOT_LANGUAGE"] ?? "ru"
        let locale = environment["SCREENSHOT_LOCALE"] ?? "ru_RU"
        // Empty (the workflow's default): every screen.
        let only = environment["SCREENSHOT_SCREENS"]
            .map { Set($0.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }) }
            .flatMap { $0.isEmpty ? nil : $0 }

        // Temporary: a flat button before and after, on the screens that have one.
        for look in ["old", "new"] {
            for (screen, shots) in [("chapter", 5), ("profile", 5)] {
                let app = XCUIApplication()
                app.launchArguments = ["-ScreenshotDemo", "-ScreenshotScreen", screen,
                                       "-AppleLanguages", "(\(language))", "-AppleLocale", locale]
                    + (look == "old" ? ["-OldFlat"] : [])
                app.launch()
                sleep(9)
                for shot in 1...shots {
                    let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
                    attachment.name = "0\(shot)-\(screen)\(look)"
                    attachment.lifetime = .keepAlways
                    add(attachment)
                    drag(app, from: 0.8, to: 0.35)
                    sleep(2)
                }
                app.terminate()
            }
        }
    }

    /// A slow drag down the middle of the screen, between two heights (0 the top, 1 the bottom).
    private func drag(_ app: XCUIApplication, from start: CGFloat, to end: CGFloat) {
        let from = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: start))
        let to = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: end))
        from.press(forDuration: 0.05, thenDragTo: to, withVelocity: .slow, thenHoldForDuration: 0.3)
    }
}
