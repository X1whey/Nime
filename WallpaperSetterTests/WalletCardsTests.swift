import XCTest
import UIKit
@testable import WallpaperSetter

final class WalletCardsTests: XCTestCase {
    func testArtworkKindDetectsExistingStyleNamesAndSizes() {
        XCTAssertEqual(WalletArtwork.kind(forFileName: "cardBackgroundCombined@3x.png"),
                       WalletArtwork.Kind(format: .png, size: CGSize(width: 1536, height: 969)))
        XCTAssertEqual(WalletArtwork.kind(forFileName: "cardBackgroundCombined@2x.png"),
                       WalletArtwork.Kind(format: .png, size: CGSize(width: 1024, height: 646)))
        XCTAssertEqual(WalletArtwork.kind(forFileName: "background.png"),
                       WalletArtwork.Kind(format: .png, size: CGSize(width: 512, height: 323)))
        XCTAssertEqual(WalletArtwork.kind(forFileName: "strip.pdf"),
                       WalletArtwork.Kind(format: .pdf, size: CGSize(width: 1536, height: 969)))
        XCTAssertNil(WalletArtwork.kind(forFileName: "pass.json"))
        XCTAssertNil(WalletArtwork.kind(forFileName: "logo.png"))
        XCTAssertNil(WalletArtwork.kind(forFileName: "icon@3x.png"))
        XCTAssertNil(WalletArtwork.kind(forFileName: "../cardBackgroundCombined@3x.png"))
    }

    func testPlannedFilesOnlyIncludesExistingArtwork() {
        let existing = ["pass.json", "logo.png", "icon@2x.png", "cardBackgroundCombined@3x.png", "strip@2x.png"]
        XCTAssertEqual(WalletArtwork.plannedFiles(existingFileNames: existing),
                       ["cardBackgroundCombined@3x.png", "strip@2x.png"])
    }

    func testCropRenderingProducesExpectedPNGAndPDF() throws {
        let source = solidImage(color: .red, size: CGSize(width: 400, height: 300))
        let crop = WalletArtwork.CropParameters(zoom: 1.4, offset: CGSize(width: 12, height: -8))
        let viewport = CGSize(width: 320, height: 202)

        let png = try XCTUnwrap(WalletArtwork.renderCroppedPNG(image: source, crop: crop,
                                                               viewportSize: viewport, outputSize: WalletArtwork.size3x))
        XCTAssertEqual(Array(png.prefix(8)), [137, 80, 78, 71, 13, 10, 26, 10])
        let decoded = try XCTUnwrap(UIImage(data: png))
        XCTAssertEqual(Int(decoded.size.width), 1536)
        XCTAssertEqual(Int(decoded.size.height), 969)

        let png2x = try XCTUnwrap(WalletArtwork.renderCroppedPNG(image: source, crop: .init(),
                                                                 viewportSize: viewport, outputSize: WalletArtwork.size2x))
        let decoded2x = try XCTUnwrap(UIImage(data: png2x))
        XCTAssertEqual(Int(decoded2x.size.width), 1024)
        XCTAssertEqual(Int(decoded2x.size.height), 646)

        let pdf = try XCTUnwrap(WalletArtwork.renderCroppedPDF(image: source, crop: crop,
                                                               viewportSize: viewport, outputSize: WalletArtwork.size3x))
        XCTAssertEqual(String(data: pdf.prefix(5), encoding: .ascii), "%PDF-")
        XCTAssertNotNil(WalletArtwork.image(fromArt: pdf))
    }

    func testClampedOffsetKeepsImageCoveringViewport() {
        let imageSize = CGSize(width: 1000, height: 500)
        let viewport = CGSize(width: 200, height: 200)
        // Base aspect-fill: scale = max(0.2, 0.4) = 0.4 -> displayed 400 x 200.
        let clamped = WalletArtwork.clampedOffset(CGSize(width: 500, height: 500),
                                                  imageSize: imageSize, viewportSize: viewport, zoom: 1)
        XCTAssertEqual(clamped.width, 100, accuracy: 0.001)
        XCTAssertEqual(clamped.height, 0, accuracy: 0.001)
        // Zoomed out below 1 is clamped to zero extra pan only by caller; offset remains valid for given zoom.
        let zoomed = WalletArtwork.clampedOffset(CGSize(width: -500, height: 0),
                                                 imageSize: imageSize, viewportSize: viewport, zoom: 2)
        XCTAssertEqual(zoomed.width, -300, accuracy: 0.001)
    }

    func testParsePassJSONExtractsTitleOrganizationAndNetwork() throws {
        let json: [String: Any] = [
            "organizationName": "Example Bank",
            "logoText": "Example Card",
            "description": "Payment card",
            "passTypeIdentifier": "pass.com.example.card",
            "paymentInformation": ["network": "Visa"]
        ]
        let data = try JSONSerialization.data(withJSONObject: json)
        let meta = WalletCardStore.parsePassJSON(data)
        XCTAssertEqual(meta.organization, "Example Bank")
        XCTAssertEqual(meta.title, "Example Card")
        XCTAssertEqual(meta.network, "Visa")
        XCTAssertEqual(meta.passType, "pass.com.example.card")
    }

    func testPathValidationRejectsTraversalAndOutsidePaths() {
        XCTAssertTrue(WalletCardStore.isSafeCardID("pass.com.example-123"))
        XCTAssertFalse(WalletCardStore.isSafeCardID("../evil"))
        XCTAssertFalse(WalletCardStore.isSafeCardID("a/b"))
        XCTAssertFalse(WalletCardStore.isSafeCardID(""))
        XCTAssertTrue(WalletCardStore.isAllowedCardsRoot(WalletCardStore.cardsRoot))
        XCTAssertTrue(WalletCardStore.isAllowedCardsRoot("/var/mobile/Library/Passes/Cards"))
        XCTAssertFalse(WalletCardStore.isAllowedCardsRoot("/private/var/mobile/Library/Preferences"))
        XCTAssertEqual(WalletCardStore.passDirectory(cardID: "abc", root: WalletCardStore.cardsRoot),
                       WalletCardStore.cardsRoot + "/abc.pkpass")
        XCTAssertNil(WalletCardStore.passDirectory(cardID: "../abc", root: WalletCardStore.cardsRoot))

        let root = WalletCardStore.cardsRoot
        XCTAssertTrue(WalletCardStore.isAllowedTweakPath(root + "/abc.cache/FrontFace", cardID: "abc", root: root))
        XCTAssertFalse(WalletCardStore.isAllowedTweakPath(root + "/abc.cache/Other", cardID: "abc", root: root))
        XCTAssertFalse(WalletCardStore.isAllowedTweakPath(root + "/other.pkpass/background.png", cardID: "abc", root: root))
        XCTAssertTrue(WalletCardStore.isAllowedTweakPath(root + "/abc.pkpass/cardBackgroundCombined@3x.png",
                                                         cardID: "abc", root: root))
    }

    func testThumbnailFromArtProducesDecodablePNG() throws {
        let art = try XCTUnwrap(solidImage(color: .blue, size: CGSize(width: 600, height: 400)).pngData())
        let thumb = try XCTUnwrap(WalletArtwork.thumbnail(fromArt: art))
        let image = try XCTUnwrap(UIImage(data: thumb))
        XCTAssertLessThanOrEqual(max(image.size.width, image.size.height), 480)
        XCTAssertEqual(image.size.width / image.size.height, 1.5, accuracy: 0.02)
    }

    func testDuplicateBackupCaptureForSameTargetKeepsFirstOriginal() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("nime-wallet-backup-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let store = TweakBackupStore(rootURL: root)
        let target = root.appendingPathComponent("target.bin")
        try Data("original".utf8).write(to: target)
        try store.captureIfNeeded(tweakID: "wallet", itemID: "card", targetPath: target.path, original: Data("original".utf8))
        try store.captureIfNeeded(tweakID: "wallet", itemID: "card", targetPath: target.path, original: Data("modified".utf8))
        XCTAssertEqual(try store.entries(tweakID: "wallet", itemID: "card").count, 1)
        try store.restore(tweakID: "wallet", itemID: "card")
        XCTAssertEqual(try Data(contentsOf: target), Data("original".utf8))
    }

    private func solidImage(color: UIColor, size: CGSize) -> UIImage {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        return UIGraphicsImageRenderer(size: size, format: format).image { context in
            color.setFill()
            context.fill(CGRect(origin: .zero, size: size))
        }
    }
}
