import XCTest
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

    func testPasscodeThemeArchiveUsesDedicatedExtensionValidation() throws {
        let original = try makeArchive(payload: Data("theme image placeholder".utf8))
        defer { try? FileManager.default.removeItem(at: original) }
        let archive = FileManager.default.temporaryDirectory.appendingPathComponent("theme-\(UUID().uuidString).passthm")
        defer { try? FileManager.default.removeItem(at: archive) }
        try FileManager.default.copyItem(at: original, to: archive)

        XCTAssertThrowsError(try ZipExtractor.validate(archive: archive))
        XCTAssertNoThrow(try ZipExtractor.validate(archive: archive, expectedExtension: "passthm"))
        let destination = FileManager.default.temporaryDirectory.appendingPathComponent("theme-extract-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: destination) }
        let result = try ZipExtractor.extract(archive: archive, to: destination, expectedExtension: "passthm")
        XCTAssertEqual(result.extractedCount, 1)
        XCTAssertEqual(result.entryNames, ["descriptor.txt"])
    }

    func testRawDeflateZipEntryValidatesAndExtracts() throws {
        let expected = Data("valid compressed wallpaper descriptor payload used for ZIP method eight test".utf8)
        let rawDeflate = Data([
            21, 202, 49, 14, 128, 48, 8, 5, 208, 171, 252, 235, 184, 57, 187, 145,
            130, 182, 9, 13, 4, 80, 227, 237, 213, 245, 229, 93, 164, 131, 209, 108,
            122, 72, 166, 48, 110, 82, 117, 114, 9, 176, 100, 139, 225, 101, 1, 167,
            71, 141, 24, 231, 63, 246, 15, 182, 101, 197, 148, 234, 198, 144, 113,
            244, 66, 73, 214, 11
        ])
        let archive = try makeArchive(payload: expected, compressionMethod: 8, compressedPayload: rawDeflate)
        defer { try? FileManager.default.removeItem(at: archive) }

        XCTAssertNoThrow(try ZipExtractor.validate(archive: archive))
        let destination = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: destination) }
        let result = try ZipExtractor.extract(archive: archive, to: destination)
        XCTAssertEqual(result.extractedCount, 1)
        XCTAssertEqual(try Data(contentsOf: destination.appendingPathComponent("descriptor.txt")), expected)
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

    func testUTF8NamesWithoutUTF8FlagDecodeAndExtractCyrillicEntries() throws {
        let payload = Data([137, 80, 78, 71, 13, 10, 26, 10, 0, 0])
        let names = [
            "TelephonyUI-10/_big",
            "TelephonyUI-10/ru-9-Ь Э Ю Я--white-bold.png",
            "TelephonyUI-10/ru-2-А Б В Г--white-bold.png",
            "TelephonyUI-10/ru-9-W X Y Z--white-bold.png"
        ]
        for utf8Flag in [false, true] {
            let archive = try TestZipBuilder.make(
                entries: names.map { TestZipBuilder.Entry($0, $0.hasSuffix("_big") ? Data() : payload) },
                fileName: "AniPasscode-\(UUID().uuidString).passthm",
                utf8Flag: utf8Flag
            )
            defer { try? FileManager.default.removeItem(at: archive) }

            XCTAssertNoThrow(try ZipExtractor.validate(archive: archive, expectedExtension: "passthm"))
            let destination = FileManager.default.temporaryDirectory.appendingPathComponent("cyrillic-\(UUID().uuidString)")
            defer { try? FileManager.default.removeItem(at: destination) }
            let result = try ZipExtractor.extract(archive: archive, to: destination, expectedExtension: "passthm")
            XCTAssertEqual(result.entryNames, names)
            for name in names where !name.hasSuffix("_big") {
                XCTAssertEqual(try Data(contentsOf: destination.appendingPathComponent(name)), payload)
            }
        }
    }

    private func makeArchive(
        payload: Data,
        fileName: String = "descriptor.txt",
        compressionMethod: UInt16 = 0,
        compressedPayload: Data? = nil
    ) throws -> URL {
        let name = Data(fileName.utf8)
        let checksum = crc32(payload)
        let archivePayload = compressedPayload ?? payload
        var zip = Data()

        // Local file header, followed by the stored or raw-deflate payload.
        append32(0x0403_4b50, to: &zip)
        append16(20, to: &zip); append16(0, to: &zip); append16(compressionMethod, to: &zip)
        append16(0, to: &zip); append16(0, to: &zip)
        append32(checksum, to: &zip)
        append32(UInt32(archivePayload.count), to: &zip); append32(UInt32(payload.count), to: &zip)
        append16(UInt16(name.count), to: &zip); append16(0, to: &zip)
        zip.append(name); zip.append(archivePayload)

        let directoryOffset = UInt32(zip.count)
        append32(0x0201_4b50, to: &zip)
        append16(20, to: &zip); append16(20, to: &zip)
        append16(0, to: &zip); append16(compressionMethod, to: &zip)
        append16(0, to: &zip); append16(0, to: &zip)
        append32(checksum, to: &zip)
        append32(UInt32(archivePayload.count), to: &zip); append32(UInt32(payload.count), to: &zip)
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

        let url = FileManager.default.temporaryDirectory.appendingPathComponent("valid-\(UUID().uuidString).tendies")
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
