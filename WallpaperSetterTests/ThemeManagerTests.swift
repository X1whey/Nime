import XCTest
import SwiftUI
@testable import WallpaperSetter

@MainActor
final class ThemeManagerTests: XCTestCase {
    func testArbitraryColorAndBrightnessPersistAcrossLaunches() {
        let suiteName = "ThemeManagerTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let manager = ThemeManager(defaults: defaults)
        XCTAssertFalse(manager.hasCustomAccent)

        manager.setAccent(Color(red: 1.0, green: 0.2, blue: 0.4))
        manager.setAccentBrightness(0.62)

        XCTAssertTrue(manager.hasCustomAccent)
        XCTAssertEqual(manager.customAccentHex, "#FF3366")
        XCTAssertEqual(manager.customAccentBrightness, 0.62, accuracy: 0.001)
        XCTAssertEqual(defaults.string(forKey: "accentPalette"), "Свой цвет")
        XCTAssertEqual(defaults.string(forKey: "customAccentHex"), "#FF3366")

        let restored = ThemeManager(defaults: defaults)
        XCTAssertTrue(restored.hasCustomAccent)
        XCTAssertEqual(restored.customAccentHex, "#FF3366")
        XCTAssertEqual(restored.customAccentBrightness, 0.62, accuracy: 0.001)
        XCTAssertEqual(restored.accentColor, manager.accentColor)
    }

    func testRepeatedAccentSelectionIsStable() {
        let suiteName = "ThemeManagerTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let manager = ThemeManager(defaults: defaults)
        for index in 0..<50 {
            let color = Color(hue: Double(index % 12) / 12.0, saturation: 0.72, brightness: 0.88)
            manager.setAccent(color)
            XCTAssertNotNil(manager.customAccentHex)
            XCTAssertTrue(manager.hasCustomAccent)
        }
        let restored = ThemeManager(defaults: defaults)
        XCTAssertEqual(restored.customAccentHex, manager.customAccentHex)
        XCTAssertEqual(restored.accentColor, manager.accentColor)
    }

    func testResetClearsCustomColorAndReturnsSystemDefault() {
        let suiteName = "ThemeManagerTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let manager = ThemeManager(defaults: defaults)
        manager.setAccent(Color(red: 0.12, green: 0.68, blue: 0.40))
        manager.setAccentBrightness(0.7)
        manager.resetAccent()

        XCTAssertFalse(manager.hasCustomAccent)
        XCTAssertNil(manager.customAccentHex)
        XCTAssertEqual(manager.customAccentBrightness, 1.0, accuracy: 0.001)
        XCTAssertNil(defaults.string(forKey: "customAccentHex"))
        XCTAssertEqual(manager.accentColor, ThemeManager.defaultAccent)
    }

    func testLegacyPresetMigratesToSystemColor() {
        let suiteName = "ThemeManagerTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }

        for legacy in ["Лёд", "Закат", "Лаванда", "Графит"] {
            defaults.set(legacy, forKey: "accentPalette")
            defaults.removeObject(forKey: "customAccentHex")
            let manager = ThemeManager(defaults: defaults)
            XCTAssertTrue(manager.hasCustomAccent, "Legacy preset \(legacy) should migrate to a color")
            XCTAssertNotNil(defaults.string(forKey: "customAccentHex"))
        }
    }
}
