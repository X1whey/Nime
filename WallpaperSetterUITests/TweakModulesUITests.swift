import XCTest

final class TweakModulesUITests: XCTestCase {
    @MainActor
    private func launchApp() -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments += ["-AppleLanguages", "(ru)", "-AppleLocale", "ru_RU"]
        app.launch()
        return app
    }

    @MainActor
    private func openTweaks(in app: XCUIApplication) {
        let direct = app.buttons["tool-link-tweaks"]
        let link = direct.exists ? direct : app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@ OR label BEGINSWITH %@", "Твики", "Tweaks")).firstMatch
        XCTAssertTrue(link.waitForExistence(timeout: 10), "Tweaks tool link should exist")
        if !link.isHittable {
            app.scrollViews["tools-scroll-view"].swipeUp()
        }
        link.tap()
        XCTAssertTrue(app.scrollViews["tweaks-scroll-view"].waitForExistence(timeout: 10), "Tweaks scroll view should appear")
    }

    @MainActor
    private func scrollToButton(_ identifier: String, in app: XCUIApplication) -> XCUIElement {
        let button = app.buttons[identifier]
        let scroll = app.scrollViews["tweaks-scroll-view"]
        for _ in 0..<20 {
            if button.exists && button.isHittable { return button }
            scroll.swipeUp()
        }
        return button
    }

    @MainActor
    func testOnlyStatusBarRemainsInTweaks() throws {
        let app = launchApp()
        openTweaks(in: app)

        for removed in ["icons", "badges", "springboard", "sounds", "carplay", "fonts", "cache-cleaner",
                        "mobilegestalt", "lockscreen-color", "lockscreen-clock", "amber"] {
            XCTAssertFalse(app.buttons["tweak-open-\(removed)"].exists, "Removed tweak \(removed) must not exist")
        }
    }

    @MainActor
    func testStatusBarIsEmbeddedInTweaks() throws {
        let app = launchApp()
        openTweaks(in: app)

        XCTAssertTrue(app.scrollViews["tweaks-scroll-view"].waitForExistence(timeout: 10))
        XCTAssertFalse(app.buttons["statusbar-back-button"].exists, "Status bar must not open as a separate page")
    }
}
