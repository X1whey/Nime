import XCTest
@testable import WallpaperSetter

final class ImportedArchivePersistenceTests: XCTestCase {
    func testLastValidArchiveCanBeRestoredAfterModelRecreation() throws {
        let (defaults, suiteName) = makeDefaults()
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let documents = try makeDirectory()
        defer { try? FileManager.default.removeItem(at: documents) }
        let archive = documents.appendingPathComponent(".nime-import-123.tendies")
        try Data("test archive".utf8).write(to: archive)

        ImportedArchivePersistence.remember(archive, displayName: "winter-wallpapers.tendies", in: defaults)
        let restored = ImportedArchivePersistence.restore(from: defaults, documentsDirectory: documents)

        XCTAssertEqual(restored?.fileURL, archive)
        XCTAssertEqual(restored?.displayName, "winter-wallpapers.tendies")
    }

    func testMissingOrTraversingArchiveIsNotRestored() throws {
        let (defaults, suiteName) = makeDefaults()
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let documents = try makeDirectory()
        defer { try? FileManager.default.removeItem(at: documents) }

        defaults.set("../outside.tendies", forKey: ImportedArchivePersistence.fileNameKey)
        defaults.set("outside.tendies", forKey: ImportedArchivePersistence.displayNameKey)
        XCTAssertNil(ImportedArchivePersistence.restore(from: defaults, documentsDirectory: documents))

        defaults.set("missing.tendies", forKey: ImportedArchivePersistence.fileNameKey)
        XCTAssertNil(ImportedArchivePersistence.restore(from: defaults, documentsDirectory: documents))
    }

    func testSymlinkEscapingDocumentsIsNotRestored() throws {
        let (defaults, suiteName) = makeDefaults()
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let documents = try makeDirectory()
        defer { try? FileManager.default.removeItem(at: documents) }
        let outside = FileManager.default.temporaryDirectory.appendingPathComponent("outside-\(UUID().uuidString).tendies")
        defer { try? FileManager.default.removeItem(at: outside) }
        try Data("outside".utf8).write(to: outside)
        let link = documents.appendingPathComponent("linked.tendies")
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: outside)

        ImportedArchivePersistence.remember(link, displayName: "linked.tendies", in: defaults)
        XCTAssertNil(ImportedArchivePersistence.restore(from: defaults, documentsDirectory: documents))
    }

    func testClearRemovesStoredReference() {
        let (defaults, suiteName) = makeDefaults()
        defer { defaults.removePersistentDomain(forName: suiteName) }
        defaults.set("archive.tendies", forKey: ImportedArchivePersistence.fileNameKey)
        defaults.set("archive.tendies", forKey: ImportedArchivePersistence.displayNameKey)

        ImportedArchivePersistence.clear(from: defaults)

        XCTAssertNil(defaults.string(forKey: ImportedArchivePersistence.fileNameKey))
        XCTAssertNil(defaults.string(forKey: ImportedArchivePersistence.displayNameKey))
    }

    private func makeDefaults() -> (UserDefaults, String) {
        let suiteName = "ImportedArchivePersistenceTests.\(UUID().uuidString)"
        return (UserDefaults(suiteName: suiteName)!, suiteName)
    }

    private func makeDirectory() throws -> URL {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        return directory
    }
}
