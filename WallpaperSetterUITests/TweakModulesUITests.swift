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
                        "mobilegestalt", "lockscreen-color", "lockscreen-clock"] {
            XCTAssertFalse(app.buttons["tweak-open-\(removed)"].exists, "Removed tweak \(removed) must not exist")
        }
    }

    @MainActor
    func testStatusBarOpensAsTabFromTweaks() throws {
        let app = launchApp()
        openTweaks(in: app)

        XCTAssertTrue(app.scrollViews["tweaks-scroll-view"].waitForExistence(timeout: 10))
        let tab = app.buttons["tweaks-tab-status-bar"]
        XCTAssertTrue(tab.waitForExistence(timeout: 10), "Status bar tab should exist")
        tab.tap()
        XCTAssertTrue(app.scrollViews["statusbar-scroll-view"].waitForExistence(timeout: 10), "Status bar should open as a separate page")
    }

    @MainActor
    func testInspectorOpensAsTabFromTweaks() throws {
        let app = launchApp()
        openTweaks(in: app)

        XCTAssertTrue(app.scrollViews["tweaks-scroll-view"].waitForExistence(timeout: 10))
        let tab = app.buttons["tweaks-tab-inspector"]
        XCTAssertTrue(tab.waitForExistence(timeout: 10), "Inspector tab should exist")
        tab.tap()
        XCTAssertTrue(app.scrollViews["ipa-inspector-scroll-view"].waitForExistence(timeout: 10), "Inspector should open as a separate page")
    }

    @MainActor
    func testWiFiShareOpensAsTabFromTweaks() throws {
        let app = launchApp()
        openTweaks(in: app)

        XCTAssertTrue(app.scrollViews["tweaks-scroll-view"].waitForExistence(timeout: 10))
        let tab = app.buttons["tweaks-tab-wifi-share"]
        XCTAssertTrue(tab.waitForExistence(timeout: 10), "Wi-Fi share tab should exist")
        tab.tap()
        XCTAssertTrue(app.scrollViews["wifi-share-scroll-view"].waitForExistence(timeout: 10), "Wi-Fi share should open as a separate page")
    }
}
