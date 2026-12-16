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

    func testCyrillicAndSpacedArchiveImageNamesAreAccepted() {
        let sampleNames = [
            "ru-9-Ь Э Ю Я--white-bold.png",
            "ru-2-А Б В Г--white-bold.png",
            "ru-9-W X Y Z--white-bold.png",
            "ru-5-М Н О П--white-bold.png",
            "ru-0-+--white-bold.png"
        ]

        for name in sampleNames {
            XCTAssertEqual(PasscodeThemeInstaller.targetFileName(forArchiveImage: name), "PasscodeKey-\(name)")
            XCTAssertTrue(PasscodeThemeInstaller.isPasscodeKeyCacheFile("PasscodeKey-\(name)"))
        }
    }

    func testPasscodeTargetNameRejectsTraversalAndUnexpectedCharacters() {
        XCTAssertNil(PasscodeThemeInstaller.targetFileName(forArchiveImage: "../escape.png"))
        XCTAssertNil(PasscodeThemeInstaller.targetFileName(forArchiveImage: "en-1-😀.png"))
        XCTAssertNil(PasscodeThemeInstaller.targetFileName(forArchiveImage: "PasscodeKey-en-1.png"))
        XCTAssertNil(PasscodeThemeInstaller.targetFileName(forArchiveImage: "en-1.png/../../escape"))
        XCTAssertNil(PasscodeThemeInstaller.targetFileName(forArchiveImage: "ru-1-А/Б.png"))
        XCTAssertNil(PasscodeThemeInstaller.targetFileName(forArchiveImage: "ru-1-А..Б.png"))
        XCTAssertNil(PasscodeThemeInstaller.targetFileName(forArchiveImage: "ru-1-А Б--white-bold.jpg"))
        XCTAssertFalse(PasscodeThemeInstaller.isPasscodeKeyCacheFile("PasscodeKey-ru-1-А/Б.png"))
        XCTAssertFalse(PasscodeThemeInstaller.isPasscodeKeyCacheFile("PasscodeKey-ru-1-А..Б.png"))
    }

    func testArchiveLocationAcceptsRootAndCustomPasscodeThemeLayouts() {
        XCTAssertEqual(PasscodeThemeInstaller.archiveLocation(forRelativePath: "TelephonyUI-8/en-0---white.png")?.version, "8")
        XCTAssertEqual(PasscodeThemeInstaller.archiveLocation(forRelativePath: "TelephonyUI-8/en-0---white.png")?.leaf, "en-0---white.png")
        XCTAssertEqual(PasscodeThemeInstaller.archiveLocation(forRelativePath: "TelephonyUI-9/en-0---white.png")?.version, "9")
        XCTAssertEqual(PasscodeThemeInstaller.archiveLocation(forRelativePath: "TelephonyUI-10/ru-2-А Б В Г--white-bold.png")?.version, "10")
        XCTAssertEqual(PasscodeThemeInstaller.archiveLocation(forRelativePath: "TelephonyUI-10/ru-2-А Б В Г--white-bold.png")?.leaf, "ru-2-А Б В Г--white-bold.png")
        XCTAssertEqual(PasscodeThemeInstaller.archiveLocation(forRelativePath: "CustomPasscodeTheme/TelephonyUI-8/en-0---white.png")?.version, "8")
        XCTAssertEqual(PasscodeThemeInstaller.archiveLocation(forRelativePath: "CustomPasscodeTheme/TelephonyUI-10/_big")?.leaf, "_big")

        XCTAssertNil(PasscodeThemeInstaller.archiveLocation(forRelativePath: "TelephonyUI-11/en-0---white.png"))
        XCTAssertNil(PasscodeThemeInstaller.archiveLocation(forRelativePath: "TelephonyUI-80/en-0---white.png"))
        XCTAssertNil(PasscodeThemeInstaller.archiveLocation(forRelativePath: "Other/TelephonyUI-8/en-0---white.png"))
        XCTAssertNil(PasscodeThemeInstaller.archiveLocation(forRelativePath: "TelephonyUI-8/sub/en-0---white.png"))
        XCTAssertNil(PasscodeThemeInstaller.archiveLocation(forRelativePath: "CustomPasscodeTheme/Other/en-0---white.png"))
        XCTAssertNil(PasscodeThemeInstaller.archiveLocation(forRelativePath: "CustomPasscodeTheme/TelephonyUI-8/sub/en-0---white.png"))
        XCTAssertNil(PasscodeThemeInstaller.archiveLocation(forRelativePath: "en-0---white.png"))
    }

    func testLoadPayloadAcceptsRealRootTelephonyUI8Layout() throws {
        let png = TestZipBuilder.tinyPNG()
        let archive = try TestZipBuilder.make(entries: [
            TestZipBuilder.Entry("TelephonyUI-8/"),
            TestZipBuilder.Entry("TelephonyUI-8/en-0---white.png", png),
            TestZipBuilder.Entry("TelephonyUI-8/en-2-A B C--white.png", png),
            TestZipBuilder.Entry("TelephonyUI-8/en-9-W X Y Z--white.png", png)
        ], fileName: "tck-\(UUID().uuidString).passthm")
        defer { try? FileManager.default.removeItem(at: archive) }

        let payload = try PasscodeThemeInstaller().loadPayload(archive: archive)
        XCTAssertEqual(payload.version, "8")
        XCTAssertEqual(Set(payload.files.keys), [
            "PasscodeKey-en-0---white.png",
            "PasscodeKey-en-2-A B C--white.png",
            "PasscodeKey-en-9-W X Y Z--white.png"
        ])
    }

    func testLoadPayloadAcceptsRealTelephonyUI10LayoutWithCyrillicAndBigMarker() throws {
        let png = TestZipBuilder.tinyPNG()
        let archive = try TestZipBuilder.make(entries: [
            TestZipBuilder.Entry("TelephonyUI-10/_big"),
            TestZipBuilder.Entry("TelephonyUI-10/ru-9-Ь Э Ю Я--white-bold.png", png),
            TestZipBuilder.Entry("TelephonyUI-10/ru-2-А Б В Г--white-bold.png", png),
            TestZipBuilder.Entry("TelephonyUI-10/ru-9-W X Y Z--white-bold.png", png),
            TestZipBuilder.Entry("__MACOSX/TelephonyUI-10/._ru-2-А Б В Г--white-bold.png", Data([1, 2, 3]))
        ], fileName: "AniPasscode.passthm")
        defer { try? FileManager.default.removeItem(at: archive) }

        let payload = try PasscodeThemeInstaller().loadPayload(archive: archive)
        XCTAssertEqual(payload.version, "10")
        XCTAssertEqual(Set(payload.files.keys), [
            "PasscodeKey-ru-9-Ь Э Ю Я--white-bold.png",
            "PasscodeKey-ru-2-А Б В Г--white-bold.png",
            "PasscodeKey-ru-9-W X Y Z--white-bold.png"
        ])
    }

    func testLoadPayloadAcceptsCustomPasscodeThemeLayout() throws {
        let png = TestZipBuilder.tinyPNG()
        let archive = try TestZipBuilder.make(entries: [
            TestZipBuilder.Entry("CustomPasscodeTheme/TelephonyUI-9/en-1---white-bold.png", png)
        ])
        defer { try? FileManager.default.removeItem(at: archive) }

        let payload = try PasscodeThemeInstaller().loadPayload(archive: archive)
        XCTAssertEqual(payload.version, "9")
        XCTAssertEqual(Set(payload.files.keys), ["PasscodeKey-en-1---white-bold.png"])
    }

    func testLoadPayloadKeepsOneVersionRuleAndNamesOffendingEntry() throws {
        let png = TestZipBuilder.tinyPNG()
        let mixed = try TestZipBuilder.make(entries: [
            TestZipBuilder.Entry("TelephonyUI-8/en-0---white.png", png),
            TestZipBuilder.Entry("TelephonyUI-9/en-0---white.png", png)
        ], fileName: "mixed.passthm")
        defer { try? FileManager.default.removeItem(at: mixed) }
        XCTAssertThrowsError(try PasscodeThemeInstaller().loadPayload(archive: mixed)) { error in
            XCTAssertTrue(error.localizedDescription.contains("mixed.passthm"), error.localizedDescription)
            XCTAssertTrue(error.localizedDescription.contains("одну версию"), error.localizedDescription)
        }

        let badEntry = try TestZipBuilder.make(entries: [
            TestZipBuilder.Entry("TelephonyUI-8/en-0---white.png", png),
            TestZipBuilder.Entry("Other/secret.png", png)
        ], fileName: "bad-layout.passthm")
        defer { try? FileManager.default.removeItem(at: badEntry) }
        XCTAssertThrowsError(try PasscodeThemeInstaller().loadPayload(archive: badEntry)) { error in
            XCTAssertTrue(error.localizedDescription.contains("bad-layout.passthm"), error.localizedDescription)
            XCTAssertTrue(error.localizedDescription.contains("Other/secret.png"), error.localizedDescription)
        }

        let badName = try TestZipBuilder.make(entries: [
            TestZipBuilder.Entry("TelephonyUI-10/ru-1-А/Б.png", png)
        ], fileName: "bad-name.passthm")
        defer { try? FileManager.default.removeItem(at: badName) }
        XCTAssertThrowsError(try PasscodeThemeInstaller().loadPayload(archive: badName)) { error in
            XCTAssertTrue(error.localizedDescription.contains("bad-name.passthm"), error.localizedDescription)
            XCTAssertTrue(error.localizedDescription.contains("ru-1-А/Б.png"), error.localizedDescription)
        }

        let nonEmptyBig = try TestZipBuilder.make(entries: [
            TestZipBuilder.Entry("TelephonyUI-10/_big", Data([1])),
            TestZipBuilder.Entry("TelephonyUI-10/ru-1---white-bold.png", png)
        ], fileName: "big.passthm")
        defer { try? FileManager.default.removeItem(at: nonEmptyBig) }
        XCTAssertThrowsError(try PasscodeThemeInstaller().loadPayload(archive: nonEmptyBig)) { error in
            XCTAssertTrue(error.localizedDescription.contains("big.passthm"), error.localizedDescription)
            XCTAssertTrue(error.localizedDescription.contains("TelephonyUI-10/_big"), error.localizedDescription)
        }
    }

    func testResolvedPathMustMatchRequestedTelephonyUICacheDirectory() {
        let requested = "/private/var/mobile/Library/Caches/TelephonyUI-10"
        XCTAssertTrue(PasscodeThemeInstaller.samePath(requested, requested))
        XCTAssertTrue(PasscodeThemeInstaller.samePath("/var/mobile/Library/Caches/TelephonyUI-10", requested))
        XCTAssertFalse(PasscodeThemeInstaller.samePath("/private/var/mobile/Library/Caches", requested))
        XCTAssertFalse(PasscodeThemeInstaller.samePath("/private/var/mobile/Library/Caches/TelephonyUI-9", requested))
        XCTAssertFalse(PasscodeThemeInstaller.samePath("/private/var/mobile/Media/TelephonyUI-10", requested))
    }

    func testSwissKnifeLibraryRouteStepsFollowMobileDocumentsThenLibraryThenCache() {
        XCTAssertEqual(PasscodeThemeInstaller.libraryRouteSteps(version: "10"), [
            "/private/var/mobile/Library/Mobile Documents",
            "/private/var/mobile/Library",
            "/private/var/mobile/Library/Caches/TelephonyUI-10"
        ])
        XCTAssertEqual(PasscodeThemeInstaller.libraryRouteSteps(version: "8")?.last,
                       "/private/var/mobile/Library/Caches/TelephonyUI-8")
        XCTAssertNil(PasscodeThemeInstaller.libraryRouteSteps(version: "11"))
        XCTAssertEqual(PasscodeGrantStrategy.automatic.rawValue, "automatic")
        XCTAssertTrue(PasscodeGrantStrategy.automatic.title.contains("Mobile Documents → Library → Caches"))
        XCTAssertEqual(PasscodeGrantStrategy(rawValue: "libraryRoute"), PasscodeGrantStrategy.libraryRoute)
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

    func testTelephonyUIDiscoveryPrefersRequestedAndHighestVersion() {
        let entries = ["TelephonyUI-8", "TelephonyUI-10", "Other"]
        XCTAssertEqual(PasscodeThemeInstaller.telephonyUICacheFolders(in: entries), ["TelephonyUI-8", "TelephonyUI-10"])
        XCTAssertEqual(PasscodeThemeInstaller.discoverTelephonyUICache(in: entries, preferredVersion: "9"), "TelephonyUI-10")
        XCTAssertEqual(PasscodeThemeInstaller.discoverTelephonyUICache(in: entries, preferredVersion: "10"), "TelephonyUI-10")
        XCTAssertEqual(PasscodeThemeInstaller.discoverTelephonyUICache(in: ["TelephonyUI-8", "TelephonyUI-9"]), "TelephonyUI-9")
        XCTAssertNil(PasscodeThemeInstaller.discoverTelephonyUICache(in: ["Other"]))
    }

    func testPasscodeKeyLettersMatchKeypadLabels() {
        let expected = ["+", "", "A B C", "D E F", "G H I", "J K L", "M N O", "P Q R S", "T U V", "W X Y Z"]
        for digit in 0...9 {
            XCTAssertEqual(PasscodeThemeInstaller.passcodeKeyLetters(for: digit), expected[digit])
            XCTAssertEqual(PasscodeThemeInstaller.keypadLabel(for: digit), expected[digit])
            XCTAssertEqual(PasscodeThemeInstaller.letters(for: digit), expected[digit])
        }
    }

    func testPasscodeGrantStrategyIncludesManualRoutes() {
        let rawValues = PasscodeGrantStrategy.allCases.map(\.rawValue)
        XCTAssertTrue(rawValues.contains("bookmarkParent"))
        XCTAssertTrue(rawValues.contains("photos"))
        XCTAssertTrue(rawValues.contains("fidParent"))
        XCTAssertTrue(rawValues.contains("mobilePhoneContainer"))
        XCTAssertTrue(rawValues.contains("icloudDriveCarrier"))
        XCTAssertTrue(rawValues.contains("appGroupContainer"))
        XCTAssertTrue(rawValues.contains("mediaTraversal"))
        XCTAssertTrue(rawValues.contains("mobilePhonePhotos"))
        XCTAssertTrue(rawValues.contains("mobilePhoneContainerCreate"))
        XCTAssertTrue(rawValues.contains("appGroupPhotos"))
        XCTAssertTrue(rawValues.contains("appGroupContainerCreate"))
        XCTAssertTrue(rawValues.contains("swissKnifeGrantChain"))
        XCTAssertTrue(rawValues.contains("mobileDocumentsCarrier"))
        XCTAssertTrue(rawValues.contains("hotd0gInodeSweep"))
        XCTAssertTrue(PasscodeGrantStrategy.automatic.title.contains("bookmark Caches"))
    }

    func testPasscodeGrantStrategyNewRouteTitles() {
        XCTAssertEqual(PasscodeGrantStrategy.mobilePhoneContainer.rawValue, "mobilePhoneContainer")
        XCTAssertEqual(PasscodeGrantStrategy.icloudDriveCarrier.rawValue, "icloudDriveCarrier")
        XCTAssertEqual(PasscodeGrantStrategy.appGroupContainer.rawValue, "appGroupContainer")
        XCTAssertEqual(PasscodeGrantStrategy.mediaTraversal.rawValue, "mediaTraversal")
        XCTAssertTrue(PasscodeGrantStrategy.mobilePhoneContainer.title.localizedCaseInsensitiveContains("mobilephone"))
        XCTAssertTrue(PasscodeGrantStrategy.icloudDriveCarrier.title.contains("iCloud Drive"))
        XCTAssertTrue(PasscodeGrantStrategy.appGroupContainer.title.contains("App Group"))
        XCTAssertTrue(PasscodeGrantStrategy.mediaTraversal.title.contains("Media"))
        XCTAssertTrue(PasscodeGrantStrategy.mobilePhonePhotos.title.localizedCaseInsensitiveContains("mobilephone"))
        XCTAssertTrue(PasscodeGrantStrategy.mobilePhoneContainerCreate.title.contains("mkdir"))
        XCTAssertTrue(PasscodeGrantStrategy.appGroupPhotos.title.contains("App Group"))
        XCTAssertTrue(PasscodeGrantStrategy.appGroupContainerCreate.title.contains("mkdir"))
        XCTAssertEqual(PasscodeGrantStrategy.swissKnifeGrantChain.rawValue, "swissKnifeGrantChain")
        XCTAssertEqual(PasscodeGrantStrategy.mobileDocumentsCarrier.rawValue, "mobileDocumentsCarrier")
        XCTAssertEqual(PasscodeGrantStrategy.hotd0gInodeSweep.rawValue, "hotd0gInodeSweep")
        XCTAssertTrue(PasscodeGrantStrategy.swissKnifeGrantChain.title.contains("MobilePhone"))
        XCTAssertTrue(PasscodeGrantStrategy.mobileDocumentsCarrier.title.contains("Mobile Documents"))
        XCTAssertTrue(PasscodeGrantStrategy.hotd0gInodeSweep.title.contains("inode"))
    }
}

final class PasscodeContainerDiscoveryTests: XCTestCase {
    func testMobilePhoneContainerPathsFiltersSweep() {
        let sweep: [[String: Any]] = [
            ["path": "/private/var/mobile/Containers/Data/Application/AAA"],
            ["path": "/private/var/mobile/Containers/Shared/AppGroup/BBB"],
            ["path": "/private/var/mobile/Containers/Data/Application/CCC/Library/Caches/com.apple.mobilephone"],
            ["ino": 1]
        ]
        XCTAssertEqual(PasscodeThemeInstaller.mobilePhoneContainerPaths(in: sweep), [
            "/private/var/mobile/Containers/Data/Application/CCC/Library/Caches/com.apple.mobilephone"
        ])
    }

    func testAppGroupContainerPathsFiltersSweep() {
        let sweep: [[String: Any]] = [
            ["path": "/private/var/mobile/Containers/Shared/AppGroup/BBB"],
            ["path": "/private/var/mobile/Containers/Shared/AppGroup/CCC"],
            ["ino": 1]
        ]
        XCTAssertEqual(PasscodeThemeInstaller.appGroupContainerPaths(in: sweep), [
            "/private/var/mobile/Containers/Shared/AppGroup/BBB",
            "/private/var/mobile/Containers/Shared/AppGroup/CCC"
        ])
    }
}
