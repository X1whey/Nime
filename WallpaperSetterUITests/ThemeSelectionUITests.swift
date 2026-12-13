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
        let ice = app.buttons["theme-\(ids[0])"]
        XCTAssertTrue(ice.waitForExistence(timeout: 5))
        ice.tap()
        XCTAssertEqual(ice.value as? String, "Выбрана")

        for interaction in 0..<50 {
            let index = interaction % ids.count
            let option = app.buttons["theme-\(ids[index])"]
            XCTAssertTrue(option.waitForExistence(timeout: 5), "Theme option should exist")
            option.tap()
            let selected = NSPredicate(format: "value == %@", "Выбрана")
            let selectionWait = XCTNSPredicateExpectation(predicate: selected, object: option)
            XCTAssertEqual(XCTWaiter.wait(for: [selectionWait], timeout: 3), .completed,
                           "Selection did not update at interaction \(interaction + 1)")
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
        let finalOption = app.buttons["theme-\(ids[(50 - 1) % ids.count])"]
        XCTAssertEqual(finalOption.value as? String, "Выбрана", "The final selection should survive tab navigation")
        finalOption.tap()
        finalOption.tap()
        XCTAssertEqual(finalOption.value as? String, "Выбрана", "Repeated taps on the active theme must remain stable")
    }
}
