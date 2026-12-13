import XCTest

final class ThemeSelectionUITests: XCTestCase {
    @MainActor
    func testFiftySelectionsAndThemeChangesAcrossTabs() throws {
        let app = XCUIApplication()
        app.launch()

        let settingsTab = app.buttons["tab-settings"]
        XCTAssertTrue(settingsTab.waitForExistence(timeout: 10), "Settings tab should be available")
        settingsTab.tap()

        let ids = ["Лёд", "Закат", "Лаванда", "Графит"]
        let segments = app.segmentedControls.buttons
        let ice = segments[ids[0]]
        XCTAssertTrue(ice.waitForExistence(timeout: 5))
        ice.tap()
        XCTAssertTrue(ice.isSelected)

        for interaction in 0..<50 {
            let index = interaction % ids.count
            let option = segments[ids[index]]
            XCTAssertTrue(option.waitForExistence(timeout: 5), "Theme option should exist")
            option.tap()
            XCTAssertTrue(option.isSelected, "Selection did not update at interaction \(interaction + 1)")
            if interaction < ids.count {
                let screenshot = XCTAttachment(screenshot: app.screenshot())
                screenshot.name = "theme-\(ids[index])"
                screenshot.lifetime = .keepAlways
                add(screenshot)
            }
        }

        // Visit every tab, then return to Settings and verify the single selected value persisted.
        for tabID in ["tab-home", "tab-engine", "tab-logs", "tab-settings"] {
            let tab = app.buttons[tabID]
            XCTAssertTrue(tab.waitForExistence(timeout: 5), "Tab \(tabID) should be available")
            tab.tap()
        }
        let finalOption = app.segmentedControls.buttons[ids[(50 - 1) % ids.count]]
        XCTAssertTrue(finalOption.isSelected, "The final selection should survive tab navigation")
        finalOption.tap()
        finalOption.tap()
        XCTAssertTrue(finalOption.isSelected, "Repeated taps on the active theme must remain stable")
    }
}
