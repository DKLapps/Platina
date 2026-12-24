//
//  LookTests.swift — pictures and accessibility facts for the UX audit (2026-12-24). Lives on the
//  audit's branch only, never on main: scripts/look.sh runs it.
//

import XCTest

final class LookLines {
    var items: [String] = []
}

final class LookTests: XCTestCase {
    private var env: [String: String] { ProcessInfo.processInfo.environment }
    private var isEnglish: Bool { env["SCREENSHOT_LANGUAGE"] == "en" }
    private var only: Set<String> {
        Set((env["SCREENSHOT_SCREENS"] ?? "").split(separator: ",").map(String.init))
    }

    override func setUpWithError() throws {
        continueAfterFailure = true
    }

    private func word(_ ru: String, _ en: String) -> String { isEnglish ? en : ru }

    @MainActor
    private func launch(demo: Bool, screen: String? = nil, textSize: String? = nil) -> XCUIApplication {
        let app = XCUIApplication()
        var arguments = [
            "-AppleLanguages", isEnglish ? "(en)" : "(ru)",
            "-AppleLocale", isEnglish ? "en_US" : "ru_RU",
            "-analytics.enabled", "<false/>",
        ]
        if demo { arguments.append("-ScreenshotDemo") }
        if let screen { arguments += ["-ScreenshotScreen", screen] }
        if let textSize { arguments += ["-UIPreferredContentSizeCategoryName", textSize] }
        app.launchArguments = arguments
        app.launch()
        _ = app.wait(for: .runningForeground, timeout: 60)
        return app
    }

    @MainActor
    private func shot(_ name: String) {
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    @MainActor
    private func text(_ name: String, _ body: String) {
        let attachment = XCTAttachment(string: body)
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    @MainActor
    private func tree(_ name: String, _ app: XCUIApplication) {
        text(name, app.debugDescription)
    }

    @MainActor
    private func up(_ app: XCUIApplication, by share: CGFloat = 0.55) {
        let from = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.78))
        let to = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.78 - share))
        from.press(forDuration: 0.05, thenDragTo: to, withVelocity: .slow, thenHoldForDuration: 0.3)
        sleep(1)
    }

    /// Taps the first thing with this label; says so in the log when it is not there.
    @MainActor @discardableResult
    private func tap(_ app: XCUIApplication, _ label: String, wait: UInt32 = 2) -> Bool {
        let predicate = NSPredicate(format: "label == %@ OR label BEGINSWITH %@", label, label)
        for query in [app.buttons, app.staticTexts, app.descendants(matching: .any)] {
            let element = query.matching(predicate).firstMatch
            if element.waitForExistence(timeout: 2) {
                if element.isHittable { element.tap() } else {
                    element.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
                }
                sleep(wait)
                return true
            }
        }
        print("LOOK missing: \(label)")
        return false
    }

    @MainActor
    private func back(_ app: XCUIApplication) {
        let button = app.navigationBars.buttons.element(boundBy: 0)
        if button.exists { button.tap() }
        sleep(1)
    }

    // MARK: The screens the demo opens by itself

    @MainActor
    func testScreens() throws {
        let screens = ["path", "library", "game", "guide", "walkthrough", "chapter", "plati", "session", "profile", "pro", "trophy", "platinum", "year", "bare", "wardrobe"]
        let size = env["LOOK_TEXT_SIZE"].flatMap { $0.isEmpty ? nil : $0 }
        for (index, screen) in screens.enumerated() where only.isEmpty || only.contains(screen) {
            let app = launch(demo: true, screen: screen, textSize: size)
            sleep(screen == "wardrobe" ? 18 : 9)
            let number = String(format: "%02d", index + 1)
            shot("s\(number)-\(screen)")
            if env["LOOK_TREES"] == "1" { tree("t\(number)-\(screen)", app) }
            if size != nil, screen != "year", screen != "platinum" {
                up(app)
                shot("s\(number)-\(screen)-2")
            }
            app.terminate()
        }
    }

    // MARK: Xcode's accessibility audit of the same screens

    @MainActor
    func testAudit() throws {
        let screens = ["path", "library", "game", "guide", "chapter", "plati", "session", "profile", "pro", "trophy", "wardrobe"]
        for screen in screens where only.isEmpty || only.contains(screen) {
            let app = launch(demo: true, screen: screen)
            sleep(screen == "wardrobe" ? 18 : 9)
            let lines = LookLines()
            do {
                try app.performAccessibilityAudit(for: .all) { issue in
                    let element = issue.element
                    lines.items.append([
                        "\(issue.auditType.rawValue)",
                        issue.compactDescription,
                        element.map { "\($0.elementType.rawValue)" } ?? "-",
                        element?.label ?? "-",
                        element.map { "\($0.frame)" } ?? "-",
                    ].joined(separator: " | "))
                    return true
                }
            } catch {
                lines.items.append("error: \(error)")
            }
            text("a-\(screen)", lines.items.joined(separator: "\n"))
            app.terminate()
        }
    }

    // MARK: A person's way through the app

    @MainActor
    func testFirstLaunch() throws {
        let app = launch(demo: false)
        sleep(5)
        shot("o1-onboarding")
        tree("o1-onboarding-tree", app)
        for page in 2...4 {
            tap(app, word("Дальше", "Next"))
            shot("o\(page)-onboarding")
        }
        tap(app, word("Не сейчас", "Not now"), wait: 3)
        shot("o5-signin")
        tree("o5-signin-tree", app)
        let npsso = NSPredicate(format: "label CONTAINS[c] %@", "NPSSO")
        let token = app.buttons.matching(npsso).firstMatch
        if token.exists {
            token.tap()
            sleep(2)
            shot("o6-token")
        }
        app.terminate()
    }

    @MainActor
    func testTourPath() throws {
        let app = launch(demo: true)
        sleep(9)
        shot("p1-path")
        for index in 2...5 {
            up(app)
            shot("p\(index)-path")
        }
        app.terminate()
    }

    @MainActor
    func testTourGames() throws {
        let app = launch(demo: true)
        sleep(9)
        tap(app, word("Игры", "Games"), wait: 3)
        shot("g01-library")
        up(app)
        shot("g02-library")
        up(app, by: -0.6 + 0.1)
        tap(app, word("Сортировка", "Sort"))
        shot("g03-sort")
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.1, dy: 0.9)).tap()
        sleep(1)
        tap(app, word("Хочу платину", "Platinum wishlist"))
        shot("g04-wishlist")
        back(app)
        let field = app.searchFields.firstMatch
        if field.waitForExistence(timeout: 3) {
            field.tap()
            field.typeText("Spider")
            sleep(5)
            shot("g05-search")
        } else {
            print("LOOK missing: search field")
        }
        app.terminate()
    }

    @MainActor
    func testTourGame() throws {
        let app = launch(demo: true, screen: "game")
        sleep(9)
        shot("h01-game")
        up(app)
        shot("h02-game")
        up(app)
        shot("h03-game")
        app.terminate()
        for (index, section) in [("Гайд", "Guide"), ("Прохождение", "Walkthrough"), ("Сессии", "Sessions"), ("Друзья", "Friends")].enumerated() {
            let app = launch(demo: true, screen: "game")
            sleep(7)
            up(app, by: 0.45)
            if index > 1 {
                // The chips scroll sideways.
                let chip = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", word("Прохождение", "Walkthrough"))).firstMatch
                if chip.exists { chip.swipeLeft() }
                sleep(1)
            }
            tap(app, word(section.0, section.1))
            shot("h1\(index)-section")
            up(app)
            shot("h1\(index)-section-2")
            app.terminate()
        }
    }

    @MainActor
    func testTourTrophy() throws {
        let app = launch(demo: true, screen: "game")
        sleep(8)
        up(app, by: 0.6)
        tap(app, word("Собиратель углей", "Ember Collector"), wait: 3)
        shot("i1-trophy")
        tree("i1-trophy-tree", app)
        up(app)
        shot("i2-trophy")
        back(app)
        tap(app, word("Спросить Плати", "Ask Plati"), wait: 4)
        shot("i3-gamechat")
        app.terminate()
    }

    @MainActor
    func testTourProfile() throws {
        let app = launch(demo: true)
        sleep(9)
        tap(app, word("Профиль", "Profile"), wait: 4)
        shot("k1-profile")
        for index in 2...5 {
            up(app)
            shot("k\(index)-profile")
        }
        app.terminate()

        let second = launch(demo: true)
        sleep(8)
        tap(second, word("Профиль", "Profile"), wait: 3)
        tap(second, word("Друзья", "Friends"), wait: 4)
        shot("k6-friends")
        tap(second, "mira_lumen", wait: 3)
        shot("k7-friend")
        back(second)
        back(second)
        tap(second, word("Настройки", "Settings"), wait: 2)
        shot("k8-settings")
        up(second)
        shot("k9-settings")
        second.terminate()
    }

    @MainActor
    func testTourSession() throws {
        let app = launch(demo: true, screen: "session")
        sleep(9)
        shot("l1-session")
        up(app)
        shot("l2-session")
        up(app)
        shot("l3-session")
        tap(app, word("Завершить сессию", "End session"), wait: 2)
        shot("l4-end")
        app.terminate()

        let chat = launch(demo: true, screen: "plati")
        sleep(10)
        shot("m1-plati")
        up(chat, by: -0.4)
        shot("m2-plati")
        chat.terminate()
    }
}
