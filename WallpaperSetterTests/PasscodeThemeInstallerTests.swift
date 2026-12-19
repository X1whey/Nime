import XCTest
import Darwin
import UIKit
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
            XCTAssertEqual(PasscodeThemeInstaller.targetFileName(forArchiveImage: name), name)
        }
    }

    func testAppleCacheResetMatcherIsLimitedToPasscodeKeyPNGFiles() {
        XCTAssertTrue(PasscodeThemeInstaller.isPasscodeKeyCacheFile("PasscodeKey-en-0---white-bold.png"))
        XCTAssertTrue(PasscodeThemeInstaller.isPasscodeKeyCacheFile("en-0---white-bold.png"))
        XCTAssertTrue(PasscodeThemeInstaller.isPasscodeKeyCacheFile("other-0-+--white-bold.png"))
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
            XCTAssertEqual(PasscodeThemeInstaller.targetFileName(forArchiveImage: name), name)
            XCTAssertTrue(PasscodeThemeInstaller.isPasscodeKeyCacheFile(name))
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
            "en-0---white.png",
            "en-2-A B C--white.png",
            "en-9-W X Y Z--white.png"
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
            "ru-9-Ь Э Ю Я--white-bold.png",
            "ru-2-А Б В Г--white-bold.png",
            "ru-9-W X Y Z--white-bold.png"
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
        XCTAssertEqual(Set(payload.files.keys), ["en-1---white-bold.png"])
    }

    func testLoadPayloadSelectsHighestVersionAndNamesOffendingEntry() throws {
        let png = TestZipBuilder.tinyPNG()
        let mixed = try TestZipBuilder.make(entries: [
            TestZipBuilder.Entry("TelephonyUI-8/en-0---white.png", png),
            TestZipBuilder.Entry("TelephonyUI-9/en-0---white.png", png)
        ], fileName: "mixed.passthm")
        defer { try? FileManager.default.removeItem(at: mixed) }
        let mixedPayload = try PasscodeThemeInstaller().loadPayload(archive: mixed)
        XCTAssertEqual(mixedPayload.version, "9")
        XCTAssertEqual(Set(mixedPayload.files.keys), ["en-0---white.png"])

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

    func testPasscodeGrantStrategyIsHotd0gOnly() {
        XCTAssertEqual(PasscodeGrantStrategy.hotd0g.rawValue, "hotd0g")
        XCTAssertTrue(PasscodeGrantStrategy.hotd0g.title.contains("Hotd0g"))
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
        XCTAssertTrue(rawValues.contains("hotd0g"))
        XCTAssertTrue(PasscodeGrantStrategy.hotd0g.title.contains("Hotd0g"))
    }

    func testPasscodeGrantStrategyNewRouteTitles() {
        XCTAssertEqual(PasscodeGrantStrategy.hotd0g.rawValue, "hotd0g")
        XCTAssertTrue(PasscodeGrantStrategy.hotd0g.title.contains("LocalStorage"))
        XCTAssertTrue(PasscodeGrantStrategy.hotd0g.title.contains("fid="))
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
        XCTAssertEqual(PasscodeThemeInstaller.mobilePhoneDataContainers(in: sweep), [
            "/private/var/mobile/Containers/Data/Application/CCC"
        ])
    }

    func testMobilePhoneCachesAreDiscoveredFromContainerTelephonyUIPathsOnly() {
        let uuid = "CEDED49C-0A47-4177-BB5F-CFE0550CD9BE"
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0].path
        let sweep: [[String: Any]] = [
            ["path": "/var/mobile"],
            ["path": "/private/var/mobile"],
            ["path": "/private/var/mobile/Library/Caches/TelephonyUI-10"],
            ["path": "/private/var/mobile/Containers/Data/Application/\(uuid)/Library/Caches/TelephonyUI-10"],
            ["path": "/var/mobile/Containers/Data/Application/\(uuid)/Library/Caches/TelephonyUI-9"],
            ["path": "/private/var/mobile/Containers/Data/Application/\(uuid)/Library/Caches/TelephonyUI-8"],
            ["path": "/private/var/mobile/Containers/Data/Application/\(uuid)/Library/Caches/TelephonyUI-11"],
            ["path": "/private/var/mobile/Containers/Data/Application/\(uuid)/Library/Caches/TelephonyUI-10/child"],
            ["path": "\(docs)/mounted/PhoneKeys/Caches"],
            ["path": "/private/var/mobile/Containers/Data/Application/\(uuid)/Documents/mounted/PhoneKeys/Caches"],
            ["path": "/private/var/mobile/Containers/Data/Application/CCC/Library/Caches/com.apple.mobilephone"],
            ["ino": 1]
        ]
        let candidates = PasscodeThemeInstaller.mobilePhoneCacheCandidates(in: sweep)
        XCTAssertEqual(candidates.map(\.version), ["10", "9", "8"])
        XCTAssertTrue(candidates.allSatisfy { $0.container == "/private/var/mobile/Containers/Data/Application/\(uuid)" })
        XCTAssertEqual(Set(candidates.map(\.path)), [
            "/private/var/mobile/Containers/Data/Application/\(uuid)/Library/Caches/TelephonyUI-10",
            "/private/var/mobile/Containers/Data/Application/\(uuid)/Library/Caches/TelephonyUI-9",
            "/private/var/mobile/Containers/Data/Application/\(uuid)/Library/Caches/TelephonyUI-8"
        ])
    }

    func testDataContainerPathsComeFromSweepRootsAndUUIDDirectoriesOnly() {
        let a = "CEDED49C-0A47-4177-BB5F-CFE0550CD9BE"
        let b = "763FFE03-BDDA-4CD0-9550-14F2DACF51D9"
        let sweep: [[String: Any]] = [
            ["path": "/private/var/mobile/Containers/Data/Application/\(a)"],
            ["path": "/var/mobile/Containers/Data/Application/\(a)/Library/Caches/TelephonyUI-10"],
            ["path": "/private/var/mobile/Containers/Data/Application/\(b)/Documents"],
            ["path": "/private/var/mobile/Containers/Data/PluginKitPlugin/\(b)"],
            ["path": "/private/var/mobile/Library/Caches"],
            ["ino": 1]
        ]
        XCTAssertEqual(PasscodeThemeInstaller.dataContainerPaths(in: sweep), [
            "/private/var/mobile/Containers/Data/Application/\(a)",
            "/private/var/mobile/Containers/Data/Application/\(b)"
        ])
    }

    func testPhoneContainerSelectionAcceptsOnlyMobilePhoneBundleIdentifier() {
        let wrong = ContainerIdentity(path: "/private/var/mobile/Containers/Data/Application/AAAAAAAA-AAAA-AAAA-AAAA-AAAAAAAAAAAA",
                                      uuid: "AAAAAAAA-AAAA-AAAA-AAAA-AAAAAAAAAAAA", identifier: "com.example.other",
                                      source: "identity-xattr", detail: "")
        let phone = ContainerIdentity(path: "/private/var/mobile/Containers/Data/Application/763FFE03-BDDA-4CD0-9550-14F2DACF51D9",
                                      uuid: "763FFE03-BDDA-4CD0-9550-14F2DACF51D9", identifier: "com.apple.mobilephone",
                                      source: "identity-xattr", detail: "")
        let empty = ContainerIdentity(path: "/private/var/mobile/Containers/Data/Application/BBBBBBBB-BBBB-BBBB-BBBB-BBBBBBBBBBBB",
                                      uuid: "BBBBBBBB-BBBB-BBBB-BBBB-BBBBBBBBBBBB", identifier: "",
                                      source: "none", detail: "denied")
        XCTAssertEqual(PasscodeThemeInstaller.phoneContainer(from: [wrong, empty, phone])?.uuid, phone.uuid)
        XCTAssertNil(PasscodeThemeInstaller.phoneContainer(from: [wrong, empty]))
    }

    func testMobilePhoneOrderedContainersUsesRememberedContainerFirst() {
        let a = "/private/var/mobile/Containers/Data/Application/AAAAAAAA-AAAA-AAAA-AAAA-AAAAAAAAAAAA"
        let b = "/private/var/mobile/Containers/Data/Application/BBBBBBBB-BBBB-BBBB-BBBB-BBBBBBBBBBBB"
        let candidates = [
            PasscodeThemeInstaller.PhoneCacheCandidate(container: a, version: "10", path: a + "/Library/Caches/TelephonyUI-10"),
            PasscodeThemeInstaller.PhoneCacheCandidate(container: b, version: "10", path: b + "/Library/Caches/TelephonyUI-10")
        ]
        XCTAssertEqual(PasscodeThemeInstaller.orderedPhoneContainers(from: candidates, preferred: b), [b, a])
        XCTAssertEqual(PasscodeThemeInstaller.orderedPhoneContainers(from: candidates, preferred: nil), [a, b])
    }

}

final class PasscodeThemeNormalizerTests: XCTestCase {
    func testNormalizerDetectsPosterGridWithWideZeroAndProduces915x1148Tiles() {
        var keys: [String: UIImage] = [:]
        for d in 1...9 {
            keys[String(d)] = solidImage(width: 305, height: 287, color: .systemBlue)
        }
        keys["0"] = solidImage(width: 915, height: 287, color: .systemBlue)

        let result = PasscodeThemeNormalizer.normalize(keys: keys, hasBigMarker: false)
        XCTAssertEqual(result.format, .posterGrid)
        XCTAssertEqual(result.sliceMode, .posterSlice)
        XCTAssertFalse(result.maskToCircles)
        XCTAssertEqual(result.poster?.size, CGSize(width: 915, height: 1148))
        XCTAssertEqual(result.keys["1"]?.size, CGSize(width: 305, height: 287))
        XCTAssertEqual(result.keys["0"]?.size, CGSize(width: 915, height: 287))
    }

    func testNormalizerDetectsOversizedAsymmetricCompositeFrameAndStitchesWithoutGaps() {
        var keys: [String: UIImage] = [:]
        let layout: [(String, CGRect)] = [
            ("1", CGRect(x: 10, y: 10, width: 100, height: 100)),
            ("2", CGRect(x: 15, y: 12, width: 120, height: 110)),
            ("3", CGRect(x: 20, y: 14, width: 140, height: 90)),
            ("4", CGRect(x: 12, y: 18, width: 110, height: 130)),
            ("5", CGRect(x: 16, y: 22, width: 130, height: 120)),
            ("6", CGRect(x: 18, y: 26, width: 150, height: 100)),
            ("7", CGRect(x: 10, y: 30, width: 120, height: 140)),
            ("8", CGRect(x: 14, y: 34, width: 140, height: 125)),
            ("9", CGRect(x: 20, y: 38, width: 160, height: 110)),
            ("0", CGRect(x: 30, y: 40, width: 130, height: 130))
        ]
        for (digit, rect) in layout {
            keys[digit] = drawRectImage(size: CGSize(width: 700, height: 700), rect: rect, color: .darkGray)
        }

        let result = PasscodeThemeNormalizer.normalize(keys: keys, hasBigMarker: false)
        XCTAssertEqual(result.format, .compositeFrame)
        XCTAssertEqual(result.sliceMode, .posterSlice)
        XCTAssertFalse(result.maskToCircles)
        XCTAssertEqual(result.poster?.size, CGSize(width: 915, height: 1148))
        XCTAssertEqual(result.keys["0"]?.size, CGSize(width: 915, height: 287))
    }

    func testNormalizerKeepsStandardCircularThemesAsIndividualKeys() {
        var keys: [String: UIImage] = [:]
        for d in 0...9 {
            keys[String(d)] = circleImage(size: CGSize(width: 225, height: 225), color: .systemPurple)
        }

        let result = PasscodeThemeNormalizer.normalize(keys: keys, hasBigMarker: true)
        XCTAssertEqual(result.format, .individualKeys)
        XCTAssertEqual(result.sliceMode, .individualKeys)
        XCTAssertTrue(result.maskToCircles)
        XCTAssertNil(result.poster)
    }

    private func solidImage(width: Int, height: Int, color: UIColor) -> UIImage {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1.0
        format.opaque = true
        return UIGraphicsImageRenderer(size: CGSize(width: width, height: height), format: format).image { context in
            color.setFill()
            context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        }
    }

    private func drawRectImage(size: CGSize, rect: CGRect, color: UIColor) -> UIImage {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1.0
        format.opaque = false
        return UIGraphicsImageRenderer(size: size, format: format).image { context in
            color.setFill()
            context.fill(rect)
        }
    }

    private func circleImage(size: CGSize, color: UIColor) -> UIImage {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1.0
        format.opaque = false
        return UIGraphicsImageRenderer(size: size, format: format).image { context in
            color.setFill()
            context.cgContext.fillEllipse(in: CGRect(origin: .zero, size: size))
        }
    }
}

final class PasscodePhoneKeyFileTests: XCTestCase {
    private let digits = ["0", "1", "2", "3", "4", "5", "6", "7", "8", "9", "*", "#"]

    func testErosionKeyFragmentsCoverTwelveDialPadKeys() {
        XCTAssertEqual(PasscodeThemeInstaller.phoneKeyFragment(for: "1"), "-1-")
        XCTAssertEqual(PasscodeThemeInstaller.phoneKeyFragment(for: "2"), "-2-A B C")
        XCTAssertEqual(PasscodeThemeInstaller.phoneKeyFragment(for: "9"), "-9-W X Y Z")
        XCTAssertEqual(PasscodeThemeInstaller.phoneKeyFragment(for: "*"), "-*-")
        XCTAssertEqual(PasscodeThemeInstaller.phoneKeyFragment(for: "0"), "-0-+")
        XCTAssertEqual(PasscodeThemeInstaller.phoneKeyFragment(for: "#"), "-#-")
        for digit in digits {
            XCTAssertNotNil(PasscodeThemeInstaller.phoneKeyFragment(for: digit))
        }
        XCTAssertNil(PasscodeThemeInstaller.phoneKeyFragment(for: "x"))
    }

    func testEveryPhoneKeyWritesAllSixErosionVariants() {
        let suffixes = ["--white.png", "--mask.png", "--white-bold.png", "--mask-bold.png", "-hi-white.png", "-hi-mask.png"]
        XCTAssertEqual(PasscodeThemeInstaller.phoneTargetFileNames(prefix: "other", digit: "1"), [
            "other-1---white.png", "other-1---mask.png", "other-1---white-bold.png",
            "other-1---mask-bold.png", "other-1--hi-white.png", "other-1--hi-mask.png"
        ])
        for digit in digits {
            let names = PasscodeThemeInstaller.phoneTargetFileNames(prefix: "ru", digit: digit)
            XCTAssertEqual(names.count, 6, "digit \(digit)")
            for suffix in suffixes {
                XCTAssertTrue(names.contains { $0.hasSuffix(suffix) }, "digit \(digit) missing \(suffix)")
            }
            for name in names {
                XCTAssertTrue(PasscodeThemeInstaller.isSafePhoneTargetName(name), name)
            }
        }
        let allNames = digits.flatMap { PasscodeThemeInstaller.phoneTargetFileNames(prefix: "ru", digit: $0) }
        XCTAssertEqual(allNames.count, 72)
        XCTAssertEqual(Set(allNames).count, 72)
    }

    func testPhonePrefixUsesExistingCacheNameAndFallsBackByLocale() {
        XCTAssertEqual(PasscodeThemeInstaller.phoneFilePrefix(in: ["ru-2-A B C--white.png", "_big"], fallback: "other"), "ru")
        XCTAssertEqual(PasscodeThemeInstaller.phoneFilePrefix(in: ["other-0-+--white-bold.png"], fallback: "ru"), "other")
        XCTAssertEqual(PasscodeThemeInstaller.phoneFilePrefix(in: ["_big", "ReadMe.txt"], fallback: "other"), "other")
        XCTAssertEqual(PasscodeThemeInstaller.phoneFilePrefix(in: ["_big", "ReadMe.txt"], fallback: "ru"), "ru")
        XCTAssertEqual(PasscodeThemeInstaller.phoneFallbackPrefix(localeIdentifier: "ru_RU", preferredLanguages: ["ru-RU"]), "ru")
        XCTAssertEqual(PasscodeThemeInstaller.phoneFallbackPrefix(localeIdentifier: "en_US", preferredLanguages: ["en-US"]), "other")
        XCTAssertEqual(PasscodeThemeInstaller.phoneFallbackPrefix(localeIdentifier: "ru_RU", preferredLanguages: ["en-US"]), "ru")
    }

    func testPhoneSafetyAcceptsErosionNamesAndRejectsTraversal() {
        XCTAssertTrue(PasscodeThemeInstaller.isSafePhoneTargetName("ru-1---white.png"))
        XCTAssertTrue(PasscodeThemeInstaller.isSafePhoneTargetName("other-2-A B C--mask-bold.png"))
        XCTAssertTrue(PasscodeThemeInstaller.isSafePhoneTargetName("en-9-W X Y Z-hi-white.png"))
        XCTAssertTrue(PasscodeThemeInstaller.isSafePhoneTargetName("-#---hi-mask.png"))
        XCTAssertFalse(PasscodeThemeInstaller.isSafePhoneTargetName("../ru-1---white.png"))
        XCTAssertFalse(PasscodeThemeInstaller.isSafePhoneTargetName("ru/1---white.png"))
        XCTAssertFalse(PasscodeThemeInstaller.isSafePhoneTargetName("ru-1---white.png/evil"))
    }
}
