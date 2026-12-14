import XCTest
import Darwin
@testable import WallpaperSetter

final class PasscodeThemeInstallerTests: XCTestCase {
    func testSwissKnifeCompatiblePasscodeImageNamesMapToTelephonyUIFileNames() {
        let sampleNames = [
            "en-0---white-bold.png",
            "en-0-+--white-bold.png",
            "en-1---white-bold.png",
            "en-2-A B C--white-bold.png",
            "en-9-W X Y Z--white-bold.png"
        ]

        for name in sampleNames {
            XCTAssertEqual(PasscodeThemeInstaller.targetFileName(forArchiveImage: name), "PasscodeKey-\(name)")
        }
    }

    func testAppleCacheResetMatcherIsLimitedToPasscodeKeyPNGFiles() {
        XCTAssertTrue(PasscodeThemeInstaller.isPasscodeKeyCacheFile("PasscodeKey-en-0---white-bold.png"))
        XCTAssertFalse(PasscodeThemeInstaller.isPasscodeKeyCacheFile("Wallpaper.png"))
        XCTAssertFalse(PasscodeThemeInstaller.isPasscodeKeyCacheFile("../PasscodeKey-en-0.png"))
        XCTAssertFalse(PasscodeThemeInstaller.isPasscodeKeyCacheFile("PasscodeKey-en-0.png/child"))
    }

    func testPasscodeTargetNameRejectsTraversalAndUnexpectedCharacters() {
        XCTAssertNil(PasscodeThemeInstaller.targetFileName(forArchiveImage: "../escape.png"))
        XCTAssertNil(PasscodeThemeInstaller.targetFileName(forArchiveImage: "en-1-😀.png"))
        XCTAssertNil(PasscodeThemeInstaller.targetFileName(forArchiveImage: "PasscodeKey-en-1.png"))
        XCTAssertNil(PasscodeThemeInstaller.targetFileName(forArchiveImage: "en-1.png/../../escape"))
    }

    func testResolvedPathMustMatchRequestedTelephonyUICacheDirectory() {
        let requested = "/private/var/mobile/Library/Caches/TelephonyUI-10"
        XCTAssertTrue(PasscodeThemeInstaller.samePath(requested, requested))
        XCTAssertTrue(PasscodeThemeInstaller.samePath("/var/mobile/Library/Caches/TelephonyUI-10", requested))
        XCTAssertFalse(PasscodeThemeInstaller.samePath("/private/var/mobile/Library/Caches", requested))
        XCTAssertFalse(PasscodeThemeInstaller.samePath("/private/var/mobile/Library/Caches/TelephonyUI-9", requested))
        XCTAssertFalse(PasscodeThemeInstaller.samePath("/private/var/mobile/Media/TelephonyUI-10", requested))
    }

    func testFailedDirectoryInspectionIsNotTreatedAsAnEmptyCache() {
        let denied = DirectoryInspection(
            entries: [], listOK: false, complete: false, listErrno: Int(EPERM), statusErrno: Int(EPERM),
            exists: false, isDirectory: false, readable: false, writable: false
        )
        let empty = DirectoryInspection(
            entries: [], listOK: true, complete: true, listErrno: 0, statusErrno: 0,
            exists: true, isDirectory: true, readable: true, writable: true
        )
        XCTAssertEqual(denied.entryCount, -1)
        XCTAssertEqual(empty.entryCount, 0)
        XCTAssertNotEqual(denied.entryCount, empty.entryCount)
    }
}
