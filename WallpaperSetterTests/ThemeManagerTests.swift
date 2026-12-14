import XCTest
import SwiftUI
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

    func testCustomAccentAndBrightnessPersistAcrossLaunches() {
        let suiteName = "ThemeManagerTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let manager = ThemeManager(defaults: defaults)
        manager.setCustomAccent(Color(red: 1.0, green: 0.2, blue: 0.4))
        manager.setCustomAccentBrightness(0.62)

        XCTAssertEqual(manager.theme, .custom)
        XCTAssertEqual(manager.customAccentHex, "#FF3366")
        XCTAssertEqual(manager.customAccentBrightness, 0.62, accuracy: 0.001)
        XCTAssertEqual(defaults.string(forKey: "accentPalette"), NIMETheme.custom.rawValue)

        let restored = ThemeManager(defaults: defaults)
        XCTAssertEqual(restored.theme, .custom)
        XCTAssertEqual(restored.customAccentHex, "#FF3366")
        XCTAssertEqual(restored.customAccentBrightness, 0.62, accuracy: 0.001)
    }

    func testSelectingPresetClearsCustomAccent() {
        let suiteName = "ThemeManagerTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let manager = ThemeManager(defaults: defaults)
        manager.setCustomAccent(Color(red: 0.12, green: 0.68, blue: 0.40))
        manager.select(.sunset)

        XCTAssertEqual(manager.theme, .sunset)
        XCTAssertFalse(manager.hasCustomAccent)
        XCTAssertNil(defaults.string(forKey: "customAccentHex"))
        XCTAssertEqual(defaults.string(forKey: "accentPalette"), NIMETheme.sunset.rawValue)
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
