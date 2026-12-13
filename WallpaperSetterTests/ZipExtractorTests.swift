import XCTest
import UIKit
@testable import WallpaperSetter

final class ZipExtractorTests: XCTestCase {
    func testValidTendiesArchiveValidatesAndExtracts() throws {
        let archive = try makeArchive(payload: Data("wallpaper descriptor".utf8))
        defer { try? FileManager.default.removeItem(at: archive) }

        XCTAssertNoThrow(try ZipExtractor.validate(archive: archive))
        let destination = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: destination) }
        let result = try ZipExtractor.extract(archive: archive, to: destination)
        XCTAssertEqual(result.extractedCount, 1)
        XCTAssertEqual(try Data(contentsOf: destination.appendingPathComponent("descriptor.txt")),
                       Data("wallpaper descriptor".utf8))
    }

    func testPasscodeThemeExtensionMustBeExplicitlyAllowed() throws {
        let passcodeArchive = try makeArchive(payload: Data("keycap".utf8), fileExtension: "passthm")
        defer { try? FileManager.default.removeItem(at: passcodeArchive) }

        XCTAssertThrowsError(try ZipExtractor.validate(archive: passcodeArchive))
        XCTAssertNoThrow(try ZipExtractor.validate(archive: passcodeArchive, allowedExtensions: ["passthm"]))
    }

    @MainActor
    func testPassthmPackageExpandsKeycapsForMultipleLocalesAndBoldStyles() throws {
        let renderer = UIGraphicsImageRenderer(size: CGSize(width: 2, height: 2))
        let png = renderer.image { context in
            context.cgContext.setFillColor(UIColor.systemTeal.cgColor)
            context.cgContext.fill(CGRect(x: 0, y: 0, width: 2, height: 2))
        }.pngData()!
        let archive = try makeArchive(payload: png, fileName: "en-2-A B C--white.png", fileExtension: "passthm")
        defer { try? FileManager.default.removeItem(at: archive) }
        let destination = FileManager.default.temporaryDirectory.appendingPathComponent("passthm-test-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: destination) }

        let assets = try PasscodeThemePackage.read(archive: archive, to: destination)
        let names = Set(assets.map(\.name))
        XCTAssertTrue(names.contains("en-2-A B C--white.png"))
        XCTAssertTrue(names.contains("other-2-A B C--white.png"))
        XCTAssertTrue(names.contains("ru-2-А Б В Г--white.png"))
        XCTAssertTrue(names.contains("ru-2-А Б В Г--white-bold.png"))
        XCTAssertLessThan(assets.count, 2_000)
    }

    func testCorruptPayloadFailsCRCValidation() throws {
        let archive = try makeArchive(payload: Data("wallpaper descriptor".utf8))
        defer { try? FileManager.default.removeItem(at: archive) }
        var bytes = try Data(contentsOf: archive)
        let payloadOffset = 30 + Data("descriptor.txt".utf8).count
        bytes[payloadOffset] ^= 0xff
        try bytes.write(to: archive, options: .atomic)
        XCTAssertThrowsError(try ZipExtractor.validate(archive: archive))

        let destination = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: destination) }
        XCTAssertThrowsError(try ZipExtractor.extract(archive: archive, to: destination))
    }

    func testTruncatedArchiveAndWrongExtensionAreRejected() throws {
        let archive = try makeArchive(payload: Data("x".utf8))
        defer { try? FileManager.default.removeItem(at: archive) }
        let truncated = FileManager.default.temporaryDirectory.appendingPathComponent("broken-\(UUID().uuidString).tendies")
        defer { try? FileManager.default.removeItem(at: truncated) }
        try Data([0x50, 0x4b, 0x03]).write(to: truncated)
        XCTAssertThrowsError(try ZipExtractor.validate(archive: truncated))

        let wrongType = archive.deletingPathExtension().appendingPathExtension("zip")
        try FileManager.default.copyItem(at: archive, to: wrongType)
        defer { try? FileManager.default.removeItem(at: wrongType) }
        XCTAssertThrowsError(try ZipExtractor.validate(archive: wrongType))
    }

    private func makeArchive(payload: Data, fileName: String = "descriptor.txt", fileExtension: String = "tendies") throws -> URL {
        let name = Data(fileName.utf8)
        let checksum = crc32(payload)
        var zip = Data()

        // Local file header, followed by its stored payload.
        append32(0x0403_4b50, to: &zip)
        append16(20, to: &zip); append16(0, to: &zip); append16(0, to: &zip)
        append16(0, to: &zip); append16(0, to: &zip)
        append32(checksum, to: &zip)
        append32(UInt32(payload.count), to: &zip); append32(UInt32(payload.count), to: &zip)
        append16(UInt16(name.count), to: &zip); append16(0, to: &zip)
        zip.append(name); zip.append(payload)

        let directoryOffset = UInt32(zip.count)
        append32(0x0201_4b50, to: &zip)
        append16(20, to: &zip); append16(20, to: &zip)
        append16(0, to: &zip); append16(0, to: &zip)
        append16(0, to: &zip); append16(0, to: &zip)
        append32(checksum, to: &zip)
        append32(UInt32(payload.count), to: &zip); append32(UInt32(payload.count), to: &zip)
        append16(UInt16(name.count), to: &zip)
        append16(0, to: &zip); append16(0, to: &zip); append16(0, to: &zip)
        append16(0, to: &zip); append32(0, to: &zip); append32(0, to: &zip)
        zip.append(name)
        let directorySize = UInt32(zip.count) - directoryOffset

        append32(0x0605_4b50, to: &zip)
        append16(0, to: &zip); append16(0, to: &zip)
        append16(1, to: &zip); append16(1, to: &zip)
        append32(directorySize, to: &zip); append32(directoryOffset, to: &zip)
        append16(0, to: &zip)

        let url = FileManager.default.temporaryDirectory.appendingPathComponent("valid-\(UUID().uuidString).\(fileExtension)")
        try zip.write(to: url, options: .atomic)
        return url
    }

    private func crc32(_ data: Data) -> UInt32 {
        var crc: UInt32 = 0xffff_ffff
        for byte in data {
            crc ^= UInt32(byte)
            for _ in 0..<8 { crc = (crc & 1) == 1 ? (crc >> 1) ^ 0xedb8_8320 : crc >> 1 }
        }
        return crc ^ 0xffff_ffff
    }

    private func append16(_ value: UInt16, to data: inout Data) {
        data.append(UInt8(value & 0xff)); data.append(UInt8((value >> 8) & 0xff))
    }

    private func append32(_ value: UInt32, to data: inout Data) {
        append16(UInt16(value & 0xffff), to: &data)
        append16(UInt16((value >> 16) & 0xffff), to: &data)
    }
}
