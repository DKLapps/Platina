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
    private static let extras = ["pro", "plus", "settings", "shelf", "statistics", "journal", "day", "profileEnd", "statisticsEnd", "settingsEnd", "trophy", "platinum", "year", "yearOne", "yearTwo", "yearLong", "yearMany", "yearSmall", "bare", "crown", "hat", "taqiya", "dressed", "wardrobe", "closet", "pathPlain", "steps", "chapterFailed", "gameLight", "share", "consent", "aisettings", "aiguide", "platinumRated", "rating", "ratingFew", "rateDeck", "ratingOpen", "commentsEmpty", "commentRules", "reports", "comments"]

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

        for (index, screen) in Self.screens.enumerated() where only?.contains(screen) ?? !Self.extras.contains(screen) {
            let app = XCUIApplication()
            app.launchArguments = [
                "-ScreenshotDemo",
                // "profileEnd": the profile, scrolled to its end.
                "-ScreenshotScreen", screen.hasSuffix("End") ? String(screen.dropLast(3)) : screen,
                "-AppleLanguages", "(\(language))",
                "-AppleLocale", locale,
            ]
            // Once in 36 (2026-11-25, the iPhone's English Path) the picture caught the app signed out:
            // an instance not in the demo. Such a launch goes again.
            for attempt in 1...3 {
                app.launch()
                XCTAssertTrue(app.wait(for: .runningForeground, timeout: 60), "\(screen): the app did not start")
                // The demo syncs its library and seeds the person's side in memory, then the
                // screen draws its art and settles its entrances.
                // The wardrobe opens over the chat and draws nine still Platis, slow without a GPU.
                sleep(["wardrobe", "closet"].contains(screen) ? 20 : screen == "plati" || screen == "session" ? 10 : 8)
                let signIn = app.descendants(matching: .any).matching(identifier: "signIn").firstMatch
                guard signIn.exists, attempt < 3 else { break }
                print("\(screen): the sign-in, not the demo; launching again")
                app.terminate()
            }
            // The guide scrolls to its chips by itself (`GameView`), the walkthrough is its own
            // screen; the chat opens at its end: back a little, to the reply's first line.
            if screen == "plati" {
                drag(app, from: 0.35, to: 0.55)
                sleep(2)
            }

            if screen.hasSuffix("End") {
                for _ in 0..<4 { app.swipeUp() }
                sleep(2)
            }

            // Every slide of the year's story, from the first, each once it has come in.
            if screen.hasPrefix("year") {
                for _ in 0..<7 { app.coordinate(withNormalizedOffset: CGVector(dx: 0.1, dy: 0.5)).tap() }
                for slide in 1...7 {
                    usleep(2_200_000)
                    let picture = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
                    picture.name = String(format: "%02d-%@-%d", index + 1, screen, slide)
                    picture.lifetime = .keepAlways
                    add(picture)
                    app.coordinate(withNormalizedOffset: CGVector(dx: 0.8, dy: 0.5)).tap()
                }
                app.terminate()
                continue
            }

            let shot = XCUIScreen.main.screenshot()
            let attachment = XCTAttachment(screenshot: shot)
            attachment.name = String(format: "%02d-%@", index + 1, screen)
            attachment.lifetime = .keepAlways
            add(attachment)
            // The same picture as a post.
            if screen == "share" {
                app.segmentedControls.buttons.element(boundBy: 1).tap()
                sleep(2)
                let post = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
                post.name = String(format: "%02d-post", index + 1)
                post.lifetime = .keepAlways
                add(post)
            }
            app.terminate()
        }
    }

    /// A slow drag down the middle of the screen, between two heights (0 the top, 1 the bottom).
    private func drag(_ app: XCUIApplication, from start: CGFloat, to end: CGFloat) {
        let from = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: start))
        let to = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: end))
        from.press(forDuration: 0.05, thenDragTo: to, withVelocity: .slow, thenHoldForDuration: 0.3)
    }
}
