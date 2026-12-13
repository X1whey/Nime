import XCTest
@testable import WallpaperSetter

@MainActor
final class ThemeManagerTests: XCTestCase {
    func testFiftyConsecutiveSelectionsAndPersistence() {
        let suiteName = "ThemeManagerTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let manager = ThemeManager(defaults: defaults)
        let expectedCycle: [NIMETheme] = [.sunset, .lavender, .graphite, .ice]
        var successfulSelections = 0

        for interaction in 0..<50 {
            let expected = expectedCycle[interaction % expectedCycle.count]
            manager.select(expected)
            XCTAssertEqual(manager.theme, expected, "Missed theme selection at interaction \(interaction + 1)")
            XCTAssertEqual(defaults.string(forKey: "accentPalette"), expected.rawValue)
            successfulSelections += 1
        }

        XCTAssertEqual(successfulSelections, 50)
        // Repeated selection of the active theme is an idempotent no-op, not a reset.
        let active = manager.theme
        manager.select(active)
        XCTAssertEqual(manager.theme, active)
        XCTAssertEqual(ThemeManager(defaults: defaults).theme, active)
    }

    func testEveryThemeCanBeSelectedInOrder() {
        let suiteName = "ThemeManagerTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let manager = ThemeManager(defaults: defaults)
        for theme in NIMETheme.allCases {
            manager.select(theme)
            XCTAssertEqual(manager.theme, theme)
        }
    }
}
