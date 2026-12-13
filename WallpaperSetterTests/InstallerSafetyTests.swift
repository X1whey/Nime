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

    func testMissingArchiveFailsBeforeAnyPosterBoardAccessAttempt() {
        let installer = Installer(log: { _ in })
        let nonexistent = URL(fileURLWithPath: "/this/path/does/not/exist.tendies")

        for engine in InstallEngine.allCases {
            XCTAssertThrowsError(try installer.install(archive: nonexistent, engine: engine))
        }
    }
}
