import XCTest
@testable import WallpaperSetter

final class InstallerSafetyTests: XCTestCase {
    func testUnsupportedSystemAccessFailsClosedBeforeReadingArchive() {
        let installer = Installer(log: { _ in })
        let nonexistent = URL(fileURLWithPath: "/this/path/does/not/exist.tendies")
        XCTAssertThrowsError(try installer.install(archive: nonexistent)) { error in
            XCTAssertEqual(error as? Installer.InstallError, .unsupportedSystemAPI)
        }
        XCTAssertFalse(Engine.connect().ok, "Missing public PosterBoard access must never be reported as success")
    }

    func testRepeatedInstallAndResetRemainNonMutating() {
        let installer = Installer(log: { _ in })
        let archive = URL(fileURLWithPath: "/not-read.tendies")
        for engine in InstallEngine.allCases {
            XCTAssertFalse(engine.detail.isEmpty)
            XCTAssertThrowsError(try installer.install(archive: archive, engine: engine))
            XCTAssertThrowsError(try installer.reset(engine: engine))
        }
        XCTAssertThrowsError(try installer.install(archive: archive))
    }
}
