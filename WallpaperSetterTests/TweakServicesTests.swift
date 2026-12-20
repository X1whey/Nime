import XCTest
import UIKit
import ImageIO
@testable import WallpaperSetter

final class TweakServicesTests: XCTestCase {
    private var tempRoot: URL!

    override func setUpWithError() throws {
        tempRoot = FileManager.default.temporaryDirectory
            .appendingPathComponent("nime-tweak-tests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempRoot, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: tempRoot)
    }

    // MARK: - Helpers

    private func makeTestImage(size: CGSize = CGSize(width: 40, height: 20), opaque: Bool = true) -> UIImage {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = opaque
        return UIGraphicsImageRenderer(size: size, format: format).image { context in
            UIColor.systemPurple.setFill()
            context.fill(CGRect(origin: .zero, size: size))
            UIColor.yellow.setFill()
            context.fill(CGRect(x: size.width / 2, y: 0, width: size.width / 2, height: size.height))
        }
    }

    private func pngDimensions(_ data: Data) -> (width: Int, height: Int)? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let width = properties[kCGImagePropertyPixelWidth] as? Int,
              let height = properties[kCGImagePropertyPixelHeight] as? Int else {
            return nil
        }
        return (width, height)
    }

    private func writePlist(_ dictionary: [String: Any], to url: URL, format: PropertyListSerialization.PropertyListFormat = .binary) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        let data = try PropertyListSerialization.data(fromPropertyList: dictionary, format: format, options: 0)
        try data.write(to: url, options: .atomic)
    }

    private func readPlist(_ url: URL) throws -> [String: Any] {
        let data = try Data(contentsOf: url)
        guard let dictionary = try PropertyListSerialization.propertyList(from: data, options: [], format: nil) as? [String: Any] else {
            XCTFail("Plist is not a dictionary")
            return [:]
        }
        return dictionary
    }

    // MARK: - Icons

    func testIconGeometryClampsOffsetAndRendersSquarePNG() throws {
        let image = makeTestImage(size: CGSize(width: 200, height: 100))
        let target = CGSize(width: 1024, height: 1024)
        let clamped = IconGeometry.clampedOffset(CGSize(width: 9999, height: -9999), imageSize: image.size, target: target, zoom: 1)
        // Image is 2:1, scaled to 2048x1024: horizontal room is (2048-1024)/2 = 512, vertical room is 0.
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

    // MARK: - Badges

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
        defer { defaults.removePersistentDomcYbùÎ7€›∂r´±À≠N≠¢âZñ∑öw*⁄ù:+yßmÖÈ´yßm¢âh∫⁄n∂'eVSÿ_nÒG‚zWlµ⁄.∂áﬂ±ÎzÁm`XCTFail("Unexpected \(error)") }
        }
        XCTAssertFalse(store.hasBackup())
        XCTAssertEqual(try Data(contentsOf: plistURL), originalData)

        let entry = try store.updateField(key: MobileGestaltKeys.regionCode, value: "CH")
        XCTAssertEqual(entry.oldText, "US")
        XCTAssertEqual(entry.newText, "CH")
        XCTAssertTrue(store.hasBackup())
        XCTAssertEqual(store.loadJournal().count, 1)
        var current = try store.loadCacheExtra()
        XCTAssertEqual(current[MobileGestaltKeys.regionCode] as? String, "CH")
        XCTAssertEqual(current[dangerousKey] as? String, "iPhone9,3")
        XCTAssertEqual(current["unknownUniqueKey"] as? Int, 123)

        _ = try store.updateField(key: MobileGestaltKeys.parallax, value: NSNumber(value: 0))
        XCTAssertEqual(store.loadJournal().count, 2)
        // The backup still keeps the first original.
        XCTAssertEqual(try store.backupStore.originalData(tweakID: MobileGestaltStore.tweakID, itemID: MobileGestaltStore.itemID,
                                                         targetPath: plistURL.path), originalData)
        let originalExtra = try XCTUnwrap(store.originalCacheExtra())
        XCTAssertEqual(originalExtra[MobileGestaltKeys.regionCode] as? String, "US")

        try store.rollbackField(key: MobileGestaltKeys.regionCode)
        current = try store.loadCacheExtra()
        XCTAssertEqual(current[MobileGestaltKeys.regionCode] as? String, "US")
        XCTAssertEqual((current[MobileGestaltKeys.parallax] as? NSNumber)?.boolValue, false)
        XCTAssertEqual(store.loadJournal().count, 3)

        XCTAssertThrowsError(try store.rollbackField(key: dangerousKey)) { error in
            guard case MobileGestaltError.unsafeField = error else { return XCTFail("Unexpected \(error)") }
        }

        let restoredCount = try store.rollbackAll()
        XCTAssertGreaterThan(restoredCount, 0)
        XCTAssertEqual(try Data(contentsOf: plistURL), originalData)
        XCTAssertTrue(store.loadJournal().isEmpty)
        current = try store.loadCacheExtra()
        XCTAssertEqual((current[MobileGestaltKeys.parallax] as? NSNumber)?.boolValue, true)
        XCTAssertEqual(try readPlist(plistURL)["OtherKey"] as? String, "keep")
        XCTAssertThrowsError(try store.rollbackAll()) { error in
            guard case MobileGestaltError.noBackup = error else { return XCTFail("Unexpected \(error)") }
        }
    }
}
