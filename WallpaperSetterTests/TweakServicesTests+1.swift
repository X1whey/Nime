import XCTest
import UIKit
import ImageIO
@testable import WallpaperSetter

extension TweakServicesTests {
    func testIconGeometryClampsOffsetAndRendersSquarePNG() throws {
        let image = makeTestImage(size: CGSize(width: 200, height: 100))
        let target = CGSize(width: 1024, height: 1024)
        let clamped = IconGeometry.clampedOffset(CGSize(width: 9999, height: -9999), imageSize: image.size, target: target, zoom: 1)
        XCTAssertEqual(clamped.width, 512, accuracy: 0.5)
        XCTAssertEqual(clamped.height, 0, accuracy: 0.5)

        let rendered = IconGeometry.renderCrop(image: image, target: target, zoom: 1, offset: .zero, opaque: true)
        XCTAssertEqual(rendered.size.width, 1024)
        XCTAssertEqual(rendered.size.height, 1024)
        XCTAssertEqual(rendered.cgImage?.width, 1024)
        XCTAssertEqual(rendered.cgImage?.height, 1024)

        let exportDir = tempRoot.appendingPathComponent("icon-export", isDirectory: true)
        try FileManager.default.createDirectory(at: exportDir, withIntermediateDirectories: true)
        let url = try IconService.exportShortcutPNG(image: image, zoom: 1, offset: .zero, directory: exportDir, fileName: "shortcut.png")
        XCTAssertEqual(url.lastPathComponent, "shortcut.png")
        let data = try Data(contentsOf: url)
        XCTAssertEqual(Array(data.prefix(8)), [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A])
        let dimensions = pngDimensions(data)
        XCTAssertEqual(dimensions?.width, 1024)
        XCTAssertEqual(dimensions?.height, 1024)
        XCTAssertNotNil(UIImage(data: data))
        XCTAssertEqual(NimeIconVariant.violet.alternateName, "AppIconViolet")
        XCTAssertNil(NimeIconVariant.standard.alternateName)
    }

    func testBadgeNumberParsingAndLayoutStore() throws {
        XCTAssertEqual(BadgeNumber.parse("0"), 0)
        XCTAssertEqual(BadgeNumber.parse(" 42 "), 42)
        XCTAssertEqual(BadgeNumber.parse("9999"), 9999)
        XCTAssertNil(BadgeNumber.parse(""))
        XCTAssertNil(BadgeNumber.parse("-1"))
        XCTAssertNil(BadgeNumber.parse("12.5"))
        XCTAssertNil(BadgeNumber.parse("abc"))
        XCTAssertNil(BadgeNumber.parse("10000"))
        XCTAssertNil(BadgeNumber.parse("7 8"))

        let suite = "nime.badge.tests.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }

        BadgeService.recordSuccess(7, defaults: defaults)
        let store = LayoutBadgeStore(defaults: defaults)
        store.saveDrafts(["safari": "  ab\ncd  ", "empty": "   "])
        XCTAssertEqual(store.loadDrafts(), ["safari": "ab c"])
        XCTAssertEqual(LayoutBadgeStore.sanitize("1\n2"), "1 2")
        XCTAssertEqual(BadgeService.storedLastValue(defaults: defaults), 7)
        let previousBefore = BadgeService.storedPreviousValue(defaults: defaults)

        store.clearMock()
        XCTAssertTrue(store.loadDrafts().isEmpty)
        XCTAssertTrue(store.hasPreviousMock())
        XCTAssertEqual(BadgeService.storedLastValue(defaults: defaults), 7)
        XCTAssertEqual(BadgeService.storedPreviousValue(defaults: defaults), previousBefore)

        store.restoreMock()
        XCTAssertEqual(store.loadDrafts(), ["safari": "ab c"])
        XCTAssertFalse(store.hasPreviousMock())
    }

    func testSpringBoardStorePersistsAvailableOptionsAndResets() throws {
        XCTAssertEqual(SpringOption.allCases.count, 7)
        XCTAssertEqual(SpringBoardStore.allKeys().count, 7)
        let suite = "nime.spring.tests.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let store = SpringBoardStore(defaults: defaults)

        for option in SpringOption.allCases {
            XCTAssertTrue(option.isAvailable)
            XCTAssertFalse(store.isEnabled(option))
            XCTAssertTrue(store.set(true, for: option))
            XCTAssertTrue(store.isEnabled(option))
        }
        store.resetAll()
        for option in SpringOption.allCases {
            XCTAssertFalse(store.isEnabled(option))
        }
        for key in SpringBoardStore.allKeys() {
            XCTAssertNil(defaults.object(forKey: key))
        }
    }

    func testBatteryLevelFormatter() {
        XCTAssertNil(BatteryLevelFormatter.percent(level: -1))
        XCTAssertEqual(BatteryLevelFormatter.percent(level: 0), 0)
        XCTAssertEqual(BatteryLevelFormatter.percent(level: 0.52), 52)
        XCTAssertEqual(BatteryLevelFormatter.percent(level: 1), 100)
        XCTAssertEqual(BatteryLevelFormatter.text(level: -1), "—")
        XCTAssertTrue(BatteryLevelFormatter.text(level: 0.52).contains("52"))
        XCTAssertTrue(BatteryLevelFormatter.text(level: 1).contains("100"))
    }

}
