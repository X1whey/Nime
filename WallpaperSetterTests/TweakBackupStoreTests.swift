import XCTest
@testable import WallpaperSetter

final class TweakBackupStoreTests: XCTestCase {
    private var rootURL: URL!
    private var systemDir: URL!
    private var store: TweakBackupStore!

    override func setUpWithError() throws {
        rootURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("nime-backup-tests-\(UUID().uuidString)", isDirectory: true)
        systemDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("nime-backup-target-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: rootURL, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: systemDir, withIntermediateDirectories: true)
        store = TweakBackupStore(rootURL: rootURL)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: rootURL)
        try? FileManager.default.removeItem(at: systemDir)
    }

    func testItemDirectoryNameIsSafeAndDeterministic() {
        let id = "com.apple.Passbook/card 1"
        let name = TweakBackupStore.itemDirectoryName(for: id)
        XCTAssertEqual(name, TweakBackupStore.itemDirectoryName(for: id))
        XCTAssertFalse(name.isEmpty)
        XCTAssertTrue(name.allSatisfy { $0.isHexDigit })
    }

    func testCaptureDoesNotOverwriteOriginalOnSecondChangeAndRestoresByteIdentical() throws {
        let target = systemDir.appendingPathComponent("art.png")
        let original = Data([0x89, 0x50, 0x4E, 0x47, 0x00, 0xFF, 0x10, 0x20])
        try original.write(to: target)

        try store.captureIfNeeded(tweakID: "wallet", itemID: "card-1", targetPath: target.path, original: original)
        // First app write.
        try TweakSystemFile.writeVerified(Data("first".utf8), toPath: target.path)
        // Second change must not replace the saved original.
        try store.captureIfNeeded(tweakID: "wallet", itemID: "card-1",
                                  targetPath: target.path, original: Data("first".utf8))
        try TweakSystemFile.writeVerified(Data("second".utf8), toPath: target.path)

        let entries = try store.entries(tweakID: "wallet", itemID: "card-1")
        XCTAssertEqual(entries.count, 1)
        XCTAssertEqual(entries.first?.existed, true)

        let restored = try store.restore(tweakID: "wallet", itemID: "card-1")
        XCTAssertEqual(restored, 1)
        XCTAssertEqual(try Data(contentsOf: target), original)
        XCTAssertFalse(store.hasBackup(tweakID: "wallet", itemID: "card-1"))
    }

    func testBackupSurvivesNewStoreInstanceAndRestoresAbsentFileByDeletingIt() throws {
        let existing = systemDir.appendingPathComponent("existing.bin")
        let absent = systemDir.appendingPathComponent("absent.bin")
        let original = Data((0..<512).map { UInt8($0 % 251) })
        try original.write(to: existing)

        try store.captureIfNeeded(tweakID: "wallet", itemID: "card-2", targetPath: existing.path, original: original)
        try store.captureIfNeeded(tweakID: "wallet", itemID: "card-2", targetPath: absent.path, original: nil)
        try TweakSystemFile.writeVerified(Data("changed".utf8), toPath: existing.path)
        try TweakSystemFile.writeVerified(Data("created".utf8), toPath: absent.path)

        // Recreate the store to simulate a relaunch.
        let relaunched = TweakBackupStore(rootURL: rootURL)
        XCTAssertTrue(relaunched.hasBackup(tweakID: "wallet", itemID: "card-2"))
        XCTAssertEqual(relaunched.backedUpItemIDs(tweakID: "wallet"), ["card-2"])

        let restored = try relaunched.restore(tweakID: "wallet", itemID: "card-2")
        XCTAssertEqual(restored, 2)
        XCTAssertEqual(try Data(contentsOf: existing), original)
        XCTAssertFalse(FileManager.default.fileExists(atPath: absent.path))
    }

    func testRestoreWithoutBackupThrowsRussianError() {
        XCTAssertThrowsError(try store.restore(tweakID: "wallet", itemID: "missing")) { error in
            XCTAssertTrue(error.localizedDescription.contains("нет сохранённой"))
        }
    }

    func testCorruptManifestIsRejectedInsteadOfOverwritten() throws {
        let target = systemDir.appendingPathComponent("file.bin")
        try Data("one".utf8).write(to: target)
        try store.captureIfNeeded(tweakID: "wallet", itemID: "card-3", targetPath: target.path, original: Data("one".utf8))
        let manifestDir = rootURL
            .appendingPathComponent("wallet", isDirectory: true)
            .appendingPathComponent(TweakBackupStore.itemDirectoryName(for: "card-3"), isDirectory: true)
        try Data("not json".utf8).write(to: manifestDir.appendingPathComponent("manifest.json"))

        XCTAssertThrowsError(try store.captureIfNeeded(tweakID: "wallet", itemID: "card-3",
                                                       targetPath: target.path, original: Data("two".utf8)))
        XCTAssertThrowsError(try store.restore(tweakID: "wallet", itemID: "card-3"))
    }

    func testRestoreAllRestoresMultipleItems() throws {
        let first = systemDir.appendingPathComponent("a.bin")
        let second = systemDir.appendingPathComponent("b.bin")
        let originalA = Data("original-a".utf8)
        let originalB = Data("original-b".utf8)
        try originalA.write(to: first)
        try originalB.write(to: second)
        try store.captureIfNeeded(tweakID: "wallet", itemID: "card-a", targetPath: first.path, original: originalA)
        try store.captureIfNeeded(tweakID: "wallet", itemID: "card-b", targetPath: second.path, original: originalB)
        try TweakSystemFile.writeVerified(Data("new-a".utf8), toPath: first.path)
        try TweakSystemFile.writeVerified(Data("new-b".utf8), toPath: second.path)

        let restored = try store.restoreAll(tweakID: "wallet")
        XCTAssertEqual(restored, 2)
        XCTAssertEqual(try Data(contentsOf: first), originalA)
        XCTAssertEqual(try Data(contentsOf: second), originalB)
        XCTAssertTrue(store.backedUpItemIDs(tweakID: "wallet").isEmpty)
    }

    func testSystemFileWriteRejectsDirectory() throws {
        let directory = systemDir.appendingPathComponent("folder")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        XCTAssertThrowsError(try TweakSystemFile.writeVerified(Data("x".utf8), toPath: directory.path)) { error in
            XCTAssertTrue(error.localizedDescription.contains("обычным файлом"))
        }
    }
}
