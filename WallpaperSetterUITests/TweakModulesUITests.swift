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
        let link = direct.exists ? direct : app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@ OR label BEGINSWITH %@", "Твики и тюнинг", "Tweaks & Tuning")).firstMatch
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
    private func assertModuleOpens(buttonIdentifier: String, sheetIdentifier: String, in app: XCUIApplication,
                                   file: StaticString = #filePath, line: UInt = #line) {
        let button = scrollToButton(buttonIdentifier, in: app)
        XCTAssertTrue(button.waitForExistence(timeout: 5), "Button \(buttonIdentifier) should exist", file: file, line: line)
        button.tap()
        let sheet = app.descendants(matching: .any).matching(identifier: sheetIdentifier).firstMatch
        XCTAssertTrue(sheet.waitForExistence(timeout: 10), "Sheet \(sheetIdentifier) should open", file: file, line: line)
        let close = app.buttons["\(sheetIdentifier)-close-button"]
        XCTAssertTrue(close.waitForExistence(timeout: 5), "Close button for \(sheetIdentifier) should exist", file: file, line: line)
        close.tap()
        let gone = NSPredicate(format: "exists == false")
        expectation(for: gone, evaluatedWith: sheet)
        waitForExpectations(timeout: 8)
    }

    @MainActor
    func testAllTweakModulesOpenAndClose() throws {
        let app = launchApp()
        openTweaks(in: app)

        let modules: [(String, String)] = [
            ("tweak-open-icons", "icons-editor"),
            ("tweak-open-badges", "badges-editor"),
            ("tweak-open-springboard", "springboard-editor"),
            ("tweak-open-sounds", "sounds-editor"),
            ("tweak-open-carplay", "carplay-editor"),
            ("tweak-open-fonts", "fonts-editor"),
            ("tweak-open-video-wallpapers", "video-wallpapers-editor"),
            ("tweak-open-cache-cleaner", "cache-cleaner-editor"),
            ("tweak-open-resolution", "resolution-editor"),
            ("tweak-open-mobilegestalt", "mobilegestalt-editor")
        ]
        for (buttonID, sheetID) in modules {
            assertModuleOpens(buttonIdentifier: buttonID, sheetIdentifier: sheetID, in: app)
        }
    }

    @MainActor
    func testStatusBarLocalPanelsOpenAndClose() throws {
        let app = launchApp()
        openTweaks(in: app)

        let panels: [(String, String)] = [
            ("statusbar-open-wifi-speed", "wifi-speed-panel"),
            ("statusbar-open-battery-percent", "battery-percent-panel"),
            ("statusbar-open-clock-seconds", "clock-seconds-panel")
        ]
        for (buttonID, sheetID) in panels {
            let button = scrollToButton(buttonID, in: app)
            XCTAssertTrue(button.waitForExistence(timeout: 5), "Button \(buttonID) should exist")
            button.tap()
            let sheet = app.descendants(matching: .any).matching(identifier: sheetID).firstMatch
            XCTAssertTrue(sheet.waitForExistence(timeout: 10), "Panel \(sheetID) should open")
            let close = app.buttons["\(sheetID)-close-button"]
            XCTAssertTrue(close.waitForExistence(timeout: 5), "Close button for \(sheetID) should exist")
            close.tap()
            let gone = NSPredicate(format: "exists == false")
            expectation(for: gone, evaluatedWith: sheet)
            waitForExpectations(timeout: 8)
        }
    }
}
