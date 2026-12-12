import XCTest

final class NavigationUITests: XCTestCase {
    func testAllTabsTapAndDrag() {
        let app = XCUIApplication()
        app.launch()

        let tabs = ["tab.home", "tab.engine", "tab.settings", "tab.logs"]
        for identifier in tabs {
            let button = app.buttons[identifier]
            XCTAssertTrue(button.waitForExistence(timeout: 5), "Missing tab: \(identifier)")
            XCTAssertEqual(app.buttons.matching(identifier: identifier).count, 1, "Duplicate tab control: \(identifier)")
        }

        app.buttons["tab.engine"].tap()
        XCTAssertTrue(app.staticTexts["Системный доступ"].waitForExistence(timeout: 3))
        app.buttons["tab.settings"].tap()
        XCTAssertTrue(app.staticTexts["Настройки"].waitForExistence(timeout: 3))
        app.buttons["tab.logs"].tap()
        XCTAssertTrue(app.staticTexts["Журнал"].waitForExistence(timeout: 3))
        app.buttons["tab.home"].tap()
        XCTAssertTrue(app.staticTexts["Твои обои"].waitForExistence(timeout: 3))

        let home = app.buttons["tab.home"]
        let logs = app.buttons["tab.logs"]
        home.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
            .press(forDuration: 0.05, thenDragTo: logs.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)))
        XCTAssertTrue(app.staticTexts["Журнал"].waitForExistence(timeout: 3), "Dragging across the tab bar should select the tab under the finger")

        let screenshot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        screenshot.name = "Liquid Glass tab bar after drag"
        screenshot.lifetime = .keepAlways
        add(screenshot)
    }
}
