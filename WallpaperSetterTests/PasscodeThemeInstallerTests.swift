import XCTest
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
}
