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
        for _ in 0..<2 {
            XCTAssertThrowsError(try installer.install(archive: archive))
        }
        XCTAssertThrowsError(try installer.reset())
    }
}
