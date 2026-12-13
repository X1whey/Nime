import XCTest
@testable import WallpaperSetter

final class InstallerSafetyTests: XCTestCase {
    func testNamedEnginesAreAvailableAndDescribed() {
        XCTAssertEqual(Set(InstallEngine.allCases.map(\.rawValue)), ["automatic", "class7", "legacy"])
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

    func testMissingArchiveFailsBeforeAnyPosterBoardAccessAttempt() {
        let installer = Installer(log: { _ in })
        let nonexistent = URL(fileURLWithPath: "/this/path/does/not/exist.tendies")

        for engine in InstallEngine.allCases {
            XCTAssertThrowsError(try installer.install(archive: nonexistent, engine: engine))
        }
    }
}
