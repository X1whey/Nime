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
        defer { defaults.removePersistentDomain(forName: suite) }

        // Real NIM\œ›Üˆ[ÙHÈ™]\›ˆÕ˜Z[
•[™^XİY
\œ›ÜŠHŠHBˆBˆÕ\ÜÙ\˜[ÙJİÜ™Kš\Ğ˜XÚİ\

JBˆÕ\ÜÙ\\]X[
H]JÛÛ[ÓÙˆ\İT“
KÜšYÚ[˜[]JB‚ˆ][HHHİÜ™K\]QšY[
Ù^Nˆ[Øš[QÙ\İ[Ù^\Ëœ™YÚ[ÛÛÙK˜[YNˆÒŠBˆÕ\ÜÙ\\]X[
[K›Û^•TÈŠBˆÕ\ÜÙ\\]X[
[K›™]Õ^ÒŠBˆÕ\ÜÙ\YJİÜ™Kš\Ğ˜XÚİ\

JBˆÕ\ÜÙ\\]X[
İÜ™K›ØY›İ\›˜[

K˜Ûİ[JBˆ˜\ˆİ\œ™[HHİÜ™K›ØYØXÚQ^˜J
BˆÕ\ÜÙ\\]X[
İ\œ™[Ó[Øš[QÙ\İ[Ù^\Ëœ™YÚ[ÛÛÙWH\ÏÈİš[™ËÒŠBˆÕ\ÜÙ\\]X[
İ\œ™[Ù[™Ù\›İ\ÒÙ^WH\ÏÈİš[™ËšTÛ™NKÈŠBˆÕ\ÜÙ\\]X[
İ\œ™[È[šÛ›İÛ•[š\]YRÙ^H—H\ÏÈ[LŒÊB‚ˆÈHHİÜ™K\]QšY[
Ù^Nˆ[Øš[QÙ\İ[Ù^\Ëœ\˜[^˜[YNˆ”Ó[X™\Š˜[YNˆ
JBˆÕ\ÜÙ\\]X[
İÜ™K›ØY›İ\›˜[

K˜Ûİ[ŠBˆËÈH˜XÚİ\İ[ÙY\ÈHš\œİÜšYÚ[˜[‚ˆÕ\ÜÙ\\]X[
HİÜ™K˜˜XÚİ\İÜ™K›ÜšYÚ[˜[]JÙXZÒQˆ[Øš[QÙ\İ[İÜ™KÙXZÒQ][RQˆ[Øš[QÙ\İ[İÜ™Kš][RQˆ\™Ù]]ˆ\İT“œ]
KÜšYÚ[˜[]JBˆ]ÜšYÚ[˜[^˜HHHÕ[Ü˜\
İÜ™K›ÜšYÚ[˜[ØXÚQ^˜J
JBˆÕ\ÜÙ\\]X[
ÜšYÚ[˜[^˜VÓ[Øš[QÙ\İ[Ù^\Ëœ™YÚ[ÛÛÙWH\ÏÈİš[™Ë•TÈŠB‚ˆHİÜ™Kœ›Û˜XÚÑšY[
Ù^Nˆ[Øš[QÙ\İ[Ù^\Ëœ™YÚ[ÛÛÙJBˆİ\œ™[HHİÜ™K›ØYØXÚQ^˜J
BˆÕ\ÜÙ\\]X[
İ\œ™[Ó[Øš[QÙ\İ[Ù^\Ëœ™YÚ[ÛÛÙWH\ÏÈİš[™Ë•TÈŠBˆÕ\ÜÙ\\]X[

İ\œ™[Ó[Øš[QÙ\İ[Ù^\Ëœ\˜[^H\ÏÈ”Ó[X™\ŠOË˜›ÛÛ˜[YK˜[ÙJBˆÕ\ÜÙ\\]X[
İÜ™K›ØY›İ\›˜[

K˜Ûİ[ÊB‚ˆÕ\ÜÙ\›İÜÑ\œ›ÜŠHİÜ™Kœ›Û˜XÚÑšY[
Ù^Nˆ[™Ù\›İ\ÒÙ^JJHÈ\œ›Üˆ[‚ˆİX\™Ø\ÙH[Øš[QÙ\İ[\œ›Ü‹[œØY™QšY[H\œ›Üˆ[ÙHÈ™]\›ˆÕ˜Z[
•[™^XİY
\œ›ÜŠHŠHBˆB‚ˆ]™\İÜ™YÛİ[HHİÜ™Kœ›Û˜XÚĞ[

BˆÕ\ÜÙ\Ü™X]\•[Š™\İÜ™YÛİ[
BˆÕ\ÜÙ\\]X[
H]JÛÛ[ÓÙˆ\İT“
KÜšYÚ[˜[]JBˆÕ\ÜÙ\YJİÜ™K›ØY›İ\›˜[

Kš\Ñ[\JBˆİ\œ™[HHİÜ™K›ØYØXÚQ^˜J
BˆÕ\ÜÙ\\]X[

İ\œ™[Ó[Øš[QÙ\İ[Ù^\Ëœ\˜[^H\ÏÈ”Ó[X™\ŠOË˜›ÛÛ˜[YKYJBˆÕ\ÜÙ\\]X[
H™XY\İ
\İT“
VÈ“İ\’Ù^H—H\ÏÈİš[™ËšÙY\ŠBˆÕ\ÜÙ\›İÜÑ\œ›ÜŠHİÜ™Kœ›Û˜XÚĞ[

JHÈ\œ›Üˆ[‚ˆİX\™Ø\ÙH[Øš[QÙ\İ[\œ›Ü‹››Ğ˜XÚİ\H\œ›Üˆ[ÙHÈ™]\›ˆÕ˜Z[
•[™^XİY
\œ›ÜŠHŠHBˆBˆBŸB