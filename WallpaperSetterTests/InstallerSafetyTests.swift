import XCTest
@testable import WallpaperSetter

final class InstallerSafetyTests: XCTestCase {
    func testNamedEnginesAreAvailableAndDescribed() {
        XCTAssertEqual(Set(InstallEngine.allCases.map(\.rawValue)), ["hotd0g"])
        XCTAssertEqual(InstallEngine(rawValue: "class7"), .hotd0g)
        XCTAssertEqual(InstallEngine(rawValue: "legacy"), .hotd0g)
        for engine in InstallEngine.allCases {
            XCTAssertFalse(engine.title.isEmpty)
            XCTAssertFalse(engine.detail.isEmpty)
        }
    }

    func testManagedDescriptorPathIsConfinedToExpectedProviderDirectory() {
        let storeRoot = "/tmp/posterboard-test-store"
        let record = ManagedDescriptorRecord(
            version: "61",
            provider: Posterboard.providers[0].id,
            folderName: "A03F6517-9A62-49DC-A000-9E80DF8E73BD"
        )

        let destination = Installer.managedDestination(for: record, storeRoot: storeRoot)
        XCTAssertEqual(destination?.path,
                       "/tmp/posterboard-test-store/61/Extensions/\(Posterboard.providers[0].id)/descriptors/\(record.folderName)")
    }

    func testManagedDescriptorPathRejectsTraversalAndUnknownProviders() {
        let root = "/tmp/posterboard-test-store"
        let validProvider = Posterboard.providers[0].id
        XCTAssertNil(Installer.managedDestination(
            for: ManagedDescriptorRecord(version: "61", provider: validProvider, folderName: "../escape"),
            storeRoot: root
        ))
        XCTAssertNil(Installer.managedDestination(
            for: ManagedDescriptorRecord(version: "../61", provider: validProvider, folderName: "A03F6517-9A62-49DC-A000-9E80DF8E73BD"),
            storeRoot: root
        ))
        XCTAssertNil(Installer.managedDestination(
            for: ManagedDescriptorRecord(version: "61", provider: "com.example.other", folderName: "A03F6517-9A62-49DC-A000-9E80DF8E73BD"),
            storeRoot: root
        ))
    }

    func testHotd0gStoreCandidatesOnlyKeepKnownContainerStorePaths() {
        let appStore = "/private/var/mobile/Containers/Data/Application/ABC-123/Library/Application Support/PRBPosterExtensionDataStore"
        let paths = [
            appStore + "/61/Extensions/\(Posterboard.providers[0].id)",
            "/private/var/mobile/Library/Application Support/PRBPosterExtensionDataStore/61/Extensions/\(Posterboard.providers[0].id)",
            "/tmp/untrusted/Library/Application Support/PRBPosterExtensionDataStore/61"
        ]
        XCTAssertEqual(Installer.hotd0gStoreCandidates(from: paths), [appStore])
    }

    func testFullClearRecognizesOnlyDirectNonSymlinkDescriptorChildren() throws {
        let fileManager = FileManager.default
        let root = fileManager.temporaryDirectory.appendingPathComponent("full-clear-safety-\(UUID().uuidString)", isDirectory: true)
        let descriptors = root.appendingPathComponent("descriptors", isDirectory: true)
        let valid = descriptors.appendingPathComponent("valid", isDirectory: true)
        let unrelated = descriptors.appendingPathComponent("unrelated", isDirectory: true)
        let outside = root.appendingPathComponent("outside", isDirectory: true)
        defer { try? fileManager.removeItem(at: root) }

        try fileManager.createDirectory(at: valid.appendingPathComponent("versions/1", isDirectory: true), withIntermediateDirectories: true)
        try fileManager.createDirectory(at: unrelated, withIntermediateDirectories: true)
        try fileManager.createDirectory(at: outside, withIntermediateDirectories: true)
        try Data("1".utf8).write(to: valid.appendingPathComponent("com.apple.posterkit.provider.descriptor.identifier"))

        XCTAssertTrue(Installer.isRecognizedDescriptorChild(valid, in: descriptors))
        XCTAssertFalse(Installer.isRecognizedDescriptorChild(unrelated, in: descriptors))
        XCTAssertFalse(Installer.isRecognizedDescriptorChild(outside, in: descriptors))
    }

    func testDescriptorTreeCopyIncludesHiddenAndNestedResources() throws {
        let fileManager = FileManager.default
        let root = fileManager.temporaryDirectory.appendingPathComponent("installer-copy-test-\(UUID().uuidString)", isDirectory: true)
        let source = root.appendingPathComponent("source", isDirectory: true)
        let destination = root.appendingPathComponent("destination", isDirectory: true)
        defer { try? fileManager.removeItem(at: root) }

        try fileManager.createDirectory(at: source.appendingPathComponent("versions/1/contents", isDirectory: true), withIntermediateDirectories: true)
        let marker = Data("19502".utf8)
        let hiddenMetadata = Data("metadata".utf8)
        let nestedAsset = Data([0, 1, 2, 255])
        try marker.write(to: source.appendingPathComponent("com.apple.posterkit.provider.descriptor.identifier"))
        try hiddenMetadata.write(to: source.appendingPathComponent("versions/1/contents/.config.plist"))
        try nestedAsset.write(to: source.appendingPathComponent("versions/1/contents/asset.bin"))

        try Installer.copyDescriptorTree(from: source, to: destination, fileManager: fileManager)

        XCTAssertEqual(try Data(contentsOf: destination.appendingPathComponent("com.apple.posterkit.provider.descriptor.identifier")), marker)
        XCTAssertEqual(try Data(contentsOf: destination.appendingPathComponent("versions/1/contents/.config.plist")), hiddenMetadata)
        XCTAssertEqual(try Data(contentsOf: destination.appendingPathComponent("versions/1/contents/asset.bin")), nestedAsset)
    }

    func testMissingArchiveFailsBeforeAnyPosterBoardAccessAttempt() {
        let installer = Installer(log: { _ in })
        let nonexistent = URL(fileURLWithPath: "/this/path/does/not/exist.tendies")

        for engine in InstallEngine.allCases {
            XCTAssertThrowsError(try installer.install(archive: nonexistent, engine: engine))
        }
    }
}
