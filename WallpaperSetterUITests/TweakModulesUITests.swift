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
    private func assertSubpageOpens(buttonIdentifier: String, pageIdentifier: String, backIdentifier: String,
                                    in app: XCUIApplication, file: StaticString = #filePath, line: UInt = #line) {
        let button = scrollToButton(buttonIdentifier, in: app)
        XCTAssertTrue(button.waitForExistence(timeout: 5), "Button \(buttonIdentifier) should exist", file: file, line: line)
        button.tap()
        let page = app.scrollViews[pageIdentifier]
        XCTAssertTrue(page.waitForExistence(timeout: 10), "Page \(pageIdentifier) should open as a full page", file: file, line: line)
        // It must not be presented as a sheet: the tweaks list is replaced, not covered.
        XCTAssertFalse(app.scrollViews["tweaks-scroll-view"].exists, "Subpage must replace the tweaks list, not open as a sheet", file: file, line: line)
        let back = app.buttons[backIdentifier]
        XCTAssertTrue(back.waitForExistence(timeout: 5), "Back button \(backIdentifier) should exist", file: file, line: line)
        back.tap()
        XCTAssertTrue(app.scrollViews["tweaks-scroll-view"].waitForExistence(timeout: 8), "Tweaks list should return after back", file: file, line: line)
    }

    @MainActor
    func testOnlyStatusBarAndAmberRemainInTweaks() throws {
        let app = launchApp()
        openTweaks(in: app)

        XCTAssertTrue(app.otherElements["tweak-section-status-bar"].exists || app.buttons["tweak-open-status-bar"].exists,
                      "Status bar section should exist")
        XCTAssertTrue(app.buttons["tweak-open-amber"].waitForExistence(timeout: 5), "Amber section should exist")
        for removed in ["icons", "badges", "springboard", "sounds", "carplay", "fonts", "cache-cleaner",
                        "mobilegestalt", "lockscreen-color", "lockscreen-clock"] {
            XCTAssertFalse(app.buttons["tweak-open-\(removed)"].exists, "Removed tweak \(removed) must not exist")
        }
    }

    @MainActor
    func testStatusBarAndAmberOpenAsPages() throws {
        let app = launchApp()
        openTweaks(in: app)

        assertSubpageOpens(buttonIdentifier: "tweak-open-status-bar",
                           pageIdentifier: "statusbar-scroll-view",
                           backIdentifier: "statusbar-back-button",
                           in: app)
        assertSubpageOpens(buttonIdentifier: "tweak-open-amber",
                           pageIdentifier: "amber-scroll-view",
                           backIdentifier: "amber-back-button",
                           in: app)
    }

    @MainActor
    func testAmberPageExposesControls() throws {
        let app = launchApp()
        openTweaks(in: app)
        let button = scrollToButton("tweak-open-amber", in: app)
        XCTAssertTrue(button.waitForExistence(timeout: 5))
        button.tap()
        XCTAssertTrue(app.scrollViews["amber-scroll-view"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.sliders["amber-white-slider"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.sliders["amber-amber-slider"].exists)
        XCTAssertTrue(app.sliders["amber-white-balance-slider"].exists)
        XCTAssertTrue(app.sliders["amber-amber-balance-slider"].exists)
        XCTAssertTrue(app.buttons["amber-diagnostics-button"].exists)
        let off = app.buttons["amber-off-button"]
        for _ in 0..<10 where !off.isHittable {
            app.scrollViews["amber-scroll-view"].swipeUp()
        }
        XCTAssertTrue(off.exists, "Turn off button should exist")
    }
}
