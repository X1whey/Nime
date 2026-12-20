import XCTest
import UIKit
import ImageIO
@testable import WallpaperSetter

final class TweakServicesTests: XCTestCase {
    private var tempRoot: URL!

    override func setUpWithError() throws {
        tempRoot = FileManager.default.temporaryDirectory
            .appendingPathComponent("nime-tweak-tests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempRoot, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: tempRoot)
    }

    // MARK: - Helpers

    private func makeTestImage(size: CGSize = CGSize(width: 40, height: 20), opaque: Bool = true) -> UIImage {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = opaque
        return UIGraphicsImageRenderer(size: size, format: format).image { context in
            UIColor.systemPurple.setFill()
            context.fill(CGRect(origin: .zero, size: size))
            UIColor.yellow.setFill()
            context.fill(CGRect(x: size.width / 2, y: 0, width: size.width / 2, height: size.height))
        }
    }

    private func pngDimensions(_ data: Data) -> (width: Int, height: Int)? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let width = properties[kCGImagePropertyPixelWidth] as? Int,
              let height = properties[kCGImagePropertyPixelHeight] as? Int else {
            return nil
        }
        return (width, height)
    }

    private func writePlist(_ dictionary: [String: Any], to url: URL, format: PropertyListSerialization.PropertyListFormat = .binary) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        let data = try PropertyListSerialization.data(fromPropertyList: dictionary, format: format, options: 0)
        try data.write(to: url, options: .atomic)
    }

    private func readPlist(_ url: URL) throws -> [String: Any] {
        let data = try Data(contentsOf: url)
        guard let dictionary = try PropertyListSerialization.propertyList(from: data, options: [], format: nil) as? [String: Any] else {
            XCTFail("Plist is not a dictionary")
            return [:]
        }
        return dictionary
    }

    // MARK: - Icons

    func testIconGeometryClampsOffsetAndRendersSquarePNG() throws {
        let image = makeTestImage(size: CGSize(width: 200, height: 100))
        let target = CGSize(width: 1024, height: 1024)
        let clamped = IconGeometry.clampedOffset(CGSize(width: 9999, height: -9999), imageSize: image.size, target: target, zoom: 1)
        // Image is 2:1, scaled to 2048x1024: horizontal room is (2048-1024)/2 = 512, vertical room is 0.
        XCTAssertEqual(clamped.width, 512, accuracy: 0.5)
        XCTAssertEqual(clamped.height, 0, accuracy: 0.5)

        let rendered = IconGeometry.renderCrop(image: image, target: target, zoom: 1, offset: .zero, opaque: true)
        XCTAssertEqual(rendered.size.width, 1024)
        XCTAssertEqual(rendered.size.height, 1024)
        XCTAssertEqual(rendered.cgImage?.width, 1024)
        XCTAssertEqual(rendered.cgImage?.height, 1024)

        let exportDir = tempRoot.appendingPathComponent("icon-export", isDirectory: true)
        try FileManager.default.createDirectory(at: exportDir, withIntermediateDirectories: true)
        let url = try IconService.exportShortcutPNG(image: image, zoom: 1, offset: .zero, directory: exportDir, fileName: "shortcut.png")
        XCTAssertEqual(url.lastPathComponent, "shortcut.png")
        let data = try Data(contentsOf: url)
        XCTAssertEqual(Array(data.prefix(8)), [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A])
        let dimensions = pngDimensions(data)
        XCTAssertEqual(dimensions?.width, 1024)
        XCTAssertEqual(dimensions?.height, 1024)
        XCTAssertNotNil(UIImage(data: data))
        XCTAssertEqual(NimeIconVariant.violet.alternateName, "AppIconViolet")
        XCTAssertNil(NimeIconVariant.standard.alternateName)
    }

    // MARK: - Badges

    func testBadgeNumberParsingAndLayoutStore() throws {
        XCTAssertEqual(BadgeNumber.parse("0"), 0)
        XCTAssertEqual(BadgeNumber.parse(" 42 "), 42)
        XCTAssertEqual(BadgeNumber.parse("9999"), 9999)
        XCTAssertNil(BadgeNumber.parse(""))
        XCTAssertNil(BadgeNumber.parse("-1"))
        XCTAssertNil(BadgeNumber.parse("12.5"))
        XCTAssertNil(BadgeNumber.parse("abc"))
        XCTAssertNil(BadgeNumber.parse("10000"))
        XCTAssertNil(BadgeNumber.parse("7 8"))

        let suite = "nime.badge.tests.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }

        // Real NIME badge value must survive clearing the local mock.
        BadgeService.recordSuccess(7, defaults: defaults)
        let store = LayoutBadgeStore(defaults: defaults)
        store.saveDrafts(["safari": "  ab\ncd  ", "empty": "   "])
        XCTAssertEqual(store.loadDrafts(), ["safari": "ab c"])
        XCTAssertEqual(LayoutBadgeStore.sanitize("1\n2"), "1 2")
        XCTAssertEqual(BadgeService.storedLastValue(defaults: defaults), 7)
        let previousBefore = BadgeService.storedPreviousValue(defaults: defaults)

        store.clearMock()
        XCTAssertTrue(store.loadDrafts().isEmpty)
        XCTAssertTrue(store.hasPreviousMock())
        XCTAssertEqual(BadgeService.storedLastValue(defaults: defaults), 7)
        XCTAssertEqual(BadgeService.storedPreviousValue(defaults: defaults), previousBefore)

        store.restoreMock()
        XCTAssertEqual(store.loadDrafts(), ["safari": "ab c"])
        XCTAssertFalse(store.hasPreviousMock())
    }

    // MARK: - SpringBoard store and formatters

    func testSpringBoardStorePersistsAvailableOptionsAndResets() throws {
        XCTAssertEqual(SpringOption.allCases.count, 7)
        XCTAssertEqual(SpringBoardStore.allKeys().count, 7)
        let suite = "nime.spring.tests.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let store = SpringBoardStore(defaults: defaults)

        for option in SpringOption.allCases {
            XCTAssertTrue(option.isAvailable)
            XCTAssertFalse(store.isEnabled(option))
            XCTAssertTrue(store.set(true, for: option))
            XCTAssertTrue(store.isEnabled(option))
        }
        store.resetAll()
        for option in SpringOption.allCases {
            XCTAssertFalse(store.isEnabled(option))
        }
        for key in SpringBoardStore.allKeys() {
            XCTAssertNil(defaults.object(forKey: key))
        }
    }

    func testBatteryLevelFormatter() {
        XCTAssertNil(BatteryLevelFormatter.percent(level: -1))
        XCTAssertEqual(BatteryLevelFormatter.percent(level: 0), 0)
        XCTAssertEqual(BatteryLevelFormatter.percent(level: 0.52), 52)
        XCTAssertEqual(BatteryLevelFormatter.percent(level: 1), 100)
        XCTAssertEqual(BatteryLevelFormatter.text(level: -1), "—")
        XCTAssertTrue(BatteryLevelFormatter.text(level: 0.52).contains("52"))
        XCTAssertTrue(BatteryLevelFormatter.text(level: 1).contains("100"))
    }

    func testLocalClockFormatterUsesSecondsAndTimeZone() throws {
        var components = DateComponents()
        components.calendar = Calendar(identifier: .gregorian)
        components.timeZone = TimeZone(identifier: "UTC")
        components.year = 2026
        components.month = 12
        components.day = 31
        components.hour = 23
        components.minute = 59
        components.second = 59
        let date = try XCTUnwrap(components.date)
        let utc = try XCTUnwrap(TimeZone(identifier: "UTC"))
        let tokyo = try XCTUnwrap(TimeZone(identifier: "Asia/Tokyo"))
        let locale = Locale(identifier: "en_US_POSIX")

        let utcText = LocalClockFormatter.text(for: date, timeZone: utc, locale: locale)
        XCTAssertTrue(utcText.contains("23:59:59"), utcText)
        let tokyoText = LocalClockFormatter.text(for: date, timeZone: tokyo, locale: locale)
        XCTAssertTrue(tokyoText.contains("08:59:59"), tokyoText)
        XCTAssertNotEqual(utcText, tokyoText)
    }

    // MARK: - Sounds

    func testNimeSoundStoreCatalogAndMissingResource() throws {
        let suite = "nime.sounds.tests.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let store = NimeSoundStore(defaults: defaults)
        for event in NimeSoundEvent.allCases {
            XCTAssertEqual(store.selectedID(for: event), "none")
        }
        store.save("chime", for: .importFinished)
        XCTAssertEqual(store.selectedID(for: .importFinished), "chime")
        store.reset()
        XCTAssertEqual(store.selectedID(for: .importFinished), "none")

        XCTAssertNil(NimeSoundCatalog.url(for: "none"))
        XCTAssertNil(NimeSoundCatalog.url(for: "unknown"))
        XCTAssertNotNil(NimeSoundCatalog.url(for: "chime"))
        XCTAssertNotNil(NimeSoundCatalog.url(for: "alert"))
        XCTAssertNotNil(NimeSoundCatalog.url(for: "pop"))

        // The test bundle has no bundled WAV, so requesting a sound must throw instead of crashing.
        let player = NimeSoundPlayer(bundle: Bundle(for: TweakServicesTests.self))
        XCTAssertNoThrow(try? player.play(id: "none"))
        XCTAssertThrowsError(try player.play(id: "chime")) { error in
            guard case NimeSoundError.resourceMissing = error else {
                return XCTFail("Expected resourceMissing, got \(error)")
            }
        }
    }

    // MARK: - CarPlay

    func testCarPlayCanvasAndExportVerification() throws {
        XCTAssertNil(CarPlayCanvas(width: 0, height: 100))
        XCTAssertNil(CarPlayCanvas(width: 5000, height: 100))
        let canvas = try XCTUnwrap(CarPlayCanvas(width: 320, height: 180))
        XCTAssertEqual(canvas.size, CGSize(width: 320, height: 180))
        XCTAssertEqual(CarPlayCanvas.presets.first?.width, 1920)

        let root = tempRoot.appendingPathComponent("carplay", isDirectory: true)
        let service = CarPlayWallpaperService(rootURL: root)
        let image = makeTestImage(size: CGSize(width: 400, height: 400))
        let first = try service.export(image: image, canvas: canvas, zoom: 1, offset: .zero)
        XCTAssertEqual(service.activeURL()?.lastPathComponent, first.lastPathComponent)
        let dimensions = pngDimensions(try Data(contentsOf: first))
        XCTAssertEqual(dimensions?.width, 320)
        XCTAssertEqual(dimensions?.height, 180)

        let second = try service.export(image: image, canvas: canvas, zoom: 1.5, offset: CGSize(width: 10, height: -10))
        XCTAssertNotEqual(first, second)
        XCTAssertEqual(service.activeURL()?.lastPathComponent, second.lastPathComponent)
        XCTAssertEqual(service.previousURL()?.lastPathComponent, first.lastPathComponent)

        let switched = try service.switchToPrevious()
        XCTAssertEqual(switched.lastPathComponent, first.lastPathComponent)
        XCTAssertEqual(service.activeURL()?.lastPathComponent, first.lastPathComponent)
        XCTAssertEqual(service.previousURL()?.lastPathComponent, second.lastPathComponent)
        XCTAssertEqual(service.loadState().active, first.lastPathComponent)

        // A broken root (a regular file where the directory should be) must fail without changing active.
        let fileRoot = tempRoot.appendingPathComponent("carplay-file", isDirectory: false)
        try Data("x".utf8).write(to: fileRoot)
        let broken = CarPlayWallpaperService(rootURL: fileRoot)
        XCTAssertThrowsError(try broken.export(image: image, canvas: canvas, zoom: 1, offset: .zero))
        XCTAssertTrue(broken.loadState().active == nil)
    }

    // MARK: - Fonts

    func testFontInstallerValidationAndCleanup() throws {
        XCTAssertTrue(FontInstallerService.isValidFontExtension(URL(fileURLWithPath: "a.ttf")))
        XCTAssertTrue(FontInstallerService.isValidFontExtension(URL(fileURLWithPath: "A.OTF")))
        XCTAssertFalse(FontInstallerService.isValidFontExtension(URL(fileURLWithPath: "a.otf2")))
        XCTAssertFalse(FontInstallerService.isValidFontExtension(URL(fileURLWithPath: "a.txt")))

        let suite = "nime.fonts.tests.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let root = tempRoot.appendingPathComponent("fonts", isDirectory: true)
        let service = FontInstallerService(rootURL: root, defaults: defaults, maxFileSize: 16)
        XCTAssertTrue(service.loadCatalog().isEmpty)

        let wrongExt = tempRoot.appendingPathComponent("bad.txt")
        try Data("hello".utf8).write(to: wrongExt)
        XCTAssertThrowsError(try service.install(from: wrongExt)) { error in
            guard let fontError = error as? FontInstallError,
                  case .invalidExtension = fontError else { return XCTFail("Unexpected \(error)") }
        }

        let tooBig = tempRoot.appendingPathComponent("big.ttf")
        try Data(repeating: 0x41, count: 64).write(to: tooBig)
        XCTAssertThrowsError(try service.install(from: tooBig)) { error in
            guard let fontError = error as? FontInstallError,
                  case .fileTooLarge = fontError else { return XCTFail("Unexpected \(error)") }
        }
        XCTAssertFalse(FileManager.default.fileExists(atPath: tooBig.path) == false)

        let fake = tempRoot.appendingPathComponent("fake.ttf")
        try Data("not a font at all".utf8).write(to: fake)
        XCTAssertThrowsError(try service.install(from: fake)) { error in
            guard let fontError = error as? FontInstallError,
                  case .invalidFont = fontError else { return XCTFail("Unexpected \(error)") }
        }
        // The copied file must be removed after Core Text rejects it.
        let files = (try? FileManager.default.contentsOfDirectory(atPath: service.filesDirectory.path)) ?? []
        XCTAssertTrue(files.isEmpty)
        XCTAssertTrue(service.loadCatalog().isEmpty)
        XCTAssertTrue(service.restoreAtLaunch().isEmpty)
    }

    // MARK: - Wi-Fi speed

    func testWifiSpeedCalculatorAndSampler() {
        XCTAssertEqual(WifiSpeedCalculator.mbps(deltaBytes: 0, seconds: 1), 0)
        XCTAssertEqual(WifiSpeedCalculator.mbps(deltaBytes: 1000, seconds: 0), 0)
        XCTAssertEqual(WifiSpeedCalculator.mbps(deltaBytes: 1000, seconds: -1), 0)
        XCTAssertEqual(WifiSpeedCalculator.mbps(deltaBytes: 1_250_000, seconds: 1), 10, accuracy: 0.0001)

        var sampler = WifiSpeedSampler()
        XCTAssertNil(sampler.record(bytes: 1_000, uptime: 10))
        let first = sampler.record(bytes: 1_251_000, uptime: 11)
        XCTAssertEqual(first ?? 0, 10, accuracy: 0.0001)
        XCTAssertEqual(sampler.record(bytes: 2_501_000, uptime: 12) ?? 0, 10, accuracy: 0.0001)
        XCTAssertEqual(sampler.record(bytes: 3_751_000, uptime: 13) ?? 0, 10, accuracy: 0.0001)
        // Average keeps the last three intervals.
        XCTAssertEqual(sampler.intervals.count, 3)
        XCTAssertEqual(sampler.average ?? 0, 10, accuracy: 0.0001)

        // Decreasing counter restarts sampling.
        XCTAssertNil(sampler.record(bytes: 100, uptime: 15))
        XCTAssertNil(sampler.record(bytes: 100, uptime: 15))
        XCTAssertTrue(sampler.intervals.isEmpty)
        XCTAssertNil(sampler.average)

        sampler.reset()
        XCTAssertNil(sampler.lastBytes)
        XCTAssertNil(sampler.lastUptime)
        XCTAssertNil(sampler.record(bytes: 500, uptime: 1))
        // Non-positive time delta is ignored and resets intervals.
        XCTAssertNil(sampler.record(bytes: 900, uptime: 1))
        XCTAssertTrue(sampler.intervals.isEmpty)
        XCTAssertEqual(sampler.record(bytes: 1_250_900, uptime: 2) ?? 0, 10, accuracy: 0.0001)
    }

    // MARK: - Cache cleaner

    func testCacheCleanerAllowlistSizeDeleteAndLargeFiles() throws {
        XCTAssertTrue(CacheCleanerService.isAllowedCleanTarget("/private/var/mobile/Containers/Data/Application/ABC/Library/Caches"))
        XCTAssertTrue(CacheCleanerService.isAllowedCleanTarget("/private/var/mobile/Containers/Data/Application/ABC/tmp"))
        XCTAssertFalse(CacheCleanerService.isAllowedCleanTarget("/private/var/mobile/Containers/Data/Application/ABC/Documents"))
        XCTAssertFalse(CacheCleanerService.isAllowedCleanTarget("/private/var/mobile/Containers/Data/Application/ABC/Library/Caches/../Documents"))
        XCTAssertFalse(CacheCleanerService.isAllowedCleanTarget("/private/var/mobile/Containers/Data/Application/ABC/tmp/./x"))
        XCTAssertFalse(CacheCleanerService.isAllowedCleanTarget("Library/Caches"))
        XCTAssertFalse(CacheCleanerService.isAllowedCleanTarget("/tmp/./x"))

        let container = tempRoot.appendingPathComponent("Containers/App1", isDirectory: true)
        let caches = container.appendingPathComponent("Library/Caches", isDirectory: true)
        let tmp = container.appendingPathComponent("tmp", isDirectory: true)
        let documents = container.appendingPathComponent("Documents", isDirectory: true)
        try FileManager.default.createDirectory(at: caches, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: tmp, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: documents, withIntermediateDirectories: true)
        let cacheFile = caches.appendingPathComponent("blob.bin")
        try Data(repeating: 0x11, count: 4096).write(to: cacheFile)
        try FileManager.default.createDirectory(at: caches.appendingPathComponent("nested"), withIntermediateDirectories: true)
        try Data(repeating: 0x22, count: 2048).write(to: caches.appendingPathComponent("nested/small.bin"))
        try Data(repeating: 0x33, count: 1024).write(to: tmp.appendingPathComponent("temp.bin"))
        let documentFile = documents.appendingPathComponent("save.dat")
        try Data(repeating: 0x44, count: 10_000).write(to: documentFile)
        try Data(repeating: 0x55, count: 500).write(to: documents.appendingPathComponent("small.dat"))

        XCTAssertEqual(CacheCleanerService.directorySize(atPath: caches.path), 6144)
        XCTAssertEqual(CacheCleanerService.directorySize(atPath: tempRoot.appendingPathComponent("missing").path), 0)

        let service = CacheCleanerService(usesGrants: false)
        let scanned = service.scanLocalContainers([(uuid: "App1", bundleID: "com.example.app", path: container.path)])
        XCTAssertEqual(scanned.count, 1)
        XCTAssertEqual(scanned.first?.cachesBytes, 6144)
        XCTAssertEqual(scanned.first?.tmpBytes, 1024)
        XCTAssertEqual(scanned.first?.hasCaches, true)
        XCTAssertEqual(scanned.first?.hasTmp, true)

        let cachesTarget = CacheRegion.caches.path(in: container.path)
        let report = try service.deleteContents(atPath: cachesTarget)
        XCTAssertEqual(report.freedBytes, 6144)
        XCTAssertEqual(report.removedItems, 2)
        XCTAssertTrue(FileManager.default.fileExists(atPath: caches.path))
        XCTAssertEqual((try FileManager.default.contentsOfDirectory(atPath: caches.path)).count, 0)
        XCTAssertTrue(FileManager.default.fileExists(atPath: tmp.appendingPathComponent("temp.bin").path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: documentFile.path))

        // Forbidden targets are rejected before any deletion.
        XCTAssertThrowsError(try service.deleteContents(atPath: documents.path)) { error in
            guard case CacheCleanerError.invalidTarget = error else { return XCTFail("Unexpected \(error)") }
        }
        XCTAssertTrue(FileManager.default.fileExists(atPath: documentFile.path))
        XCTAssertThrowsError(try service.deleteContents(atPath: "/private/var/mobile/Library/Caches"))
        XCTAssertThrowsError(try service.deleteContents(atPath: "/private/var/mobile/Containers/Data/Application/ABC/Library/Caches"))
        XCTAssertThrowsError(try service.deleteContents(atPath: container.appendingPathComponent("missing-caches").path))

        let second = try service.clean(container: scanned[0], region: .tmp)
        XCTAssertEqual(second.freedBytes, 1024)
        XCTAssertFalse(FileManager.default.fileExists(atPath: tmp.appendingPathComponent("temp.bin").path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: documentFile.path))

        // Broken container path with ".." is rejected by clean().
        let bad = CacheContainer(id: "bad", bundleID: "bad", path: container.path + "/../App1", cachesBytes: 0, tmpBytes: 0,
                                 accessible: true, hasCaches: true, hasTmp: false)
        XCTAssertThrowsError(try service.clean(container: bad, region: .caches))

        try Data(repeating: 0x66, count: 4096).write(to: caches.appendingPathComponent("big.bin"))
        let containers = [CacheContainer(id: "App1", bundleID: "App1", path: container.path, cachesBytes: 4096, tmpBytes: 0,
                                         accessible: true, hasCaches: true, hasTmp: true)]
        let large = service.findLargeFiles(containers: containers, threshold: 4000, limit: 10)
        XCTAssertEqual(large.count, 2)
        XCTAssertEqual(large.first?.bytes, 10_000)
        XCTAssertTrue(large.contains { $0.region == "Documents" && $0.path.hasSuffix("save.dat") })
        XCTAssertTrue(large.contains { $0.region == "Caches" && $0.path.hasSuffix("big.bin") })
        XCTAssertFalse(large.contains { $0.path.hasSuffix("small.dat") })
        XCTAssertTrue(FileManager.default.fileExists(atPath: documentFile.path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: caches.appendingPathComponent("big.bin").path))
    }

    // MARK: - Resolution (ResSet27)

    func testResolutionStoreApplyBackupResetAndValidation() throws {
        let plistURL = tempRoot.appendingPathComponent("prefs/com.apple.iokit.IOMobileGraphicsFamily.plist")
        let backupRoot = tempRoot.appendingPathComponent("backup", isDirectory: true)
        let stateURL = tempRoot.appendingPathComponent("state.json")
        try writePlist(["canvas_width": 100, "canvas_height": 200, "keepKey": "keep"], to: plistURL)
        let originalData = try Data(contentsOf: plistURL)

        XCTAssertTrue(ResolutionStore.isValid(width: 1170, height: 2532))
        XCTAssertFalse(ResolutionStore.isValid(width: 0, height: 2532))
        XCTAssertFalse(ResolutionStore.isValid(width: 1170, height: 100))
        XCTAssertFalse(ResolutionStore.isValid(width: 5000, height: 5000))
        XCTAssertEqual(ResolutionPreset.iphone13Pro.width, 1170)
        XCTAssertEqual(ResolutionPreset.iphone13Pro.height, 2532)

        let store = ResolutionStore(plistPath: plistURL.path, backupStore: TweakBackupStore(rootURL: backupRoot),
                                    stateURL: stateURL, usesGrants: false)
        XCTAssertNil(store.loadState().width)

        XCTAssertThrowsError(try store.apply(width: 100, height: 100)) { error in
            guard case ResolutionError.invalidDimensions = error else { return XCTFail("Unexpected \(error)") }
        }
        XCTAssertEqual(try Data(contentsOf: plistURL), originalData)

        _ = try store.apply(width: 1170, height: 2632)
        var dictionary = try readPlist(plistURL)
        XCTAssertEqual(dictionary["canvas_width"] as? Int, 1170)
        XCTAssertEqual(dictionary["canvas_height"] as? Int, 2632)
        XCTAssertEqual(dictionary["keepKey"] as? String, "keep")
        XCTAssertEqual(store.loadState().width, 1170)
        XCTAssertEqual(store.loadState().height, 2632)
        XCTAssertTrue(store.backupStore.hasBackup(tweakID: ResolutionStore.tweakID, itemID: ResolutionStore.itemID))

        _ = try store.apply(width: 1284, height: 2778)
        dictionary = try readPlist(plistURL)
        XCTAssertEqual(dictionary["canvas_width"] as? Int, 1284)
        XCTAssertEqual(try store.backupStore.originalData(tweakID: ResolutionStore.tweakID, itemID: ResolutionStore.itemID,
                                                         targetPath: plistURL.path), originalData)

        _ = try store.reset()
        XCTAssertEqual(try Data(contentsOf: plistURL), originalData)
        XCTAssertNil(store.loadState().height)
        XCTAssertNil(store.loadState().width)
        XCTAssertFalse(store.backupStore.hasBackup(tweakID: ResolutionStore.tweakID, itemID: ResolutionStore.itemID))

        // Reset without a backup removes only the canvas keys and keeps other keys.
        _ = try store.reset()
        XCTAssertEqual(try readPlist(plistURL)["keepKey"] as? String, "keep")
    }

    // MARK: - MobileGestalt

    func testMobileGestaltValueKindsParseAndText() throws {
        XCTAssertEqual(MGValueKind.detect(NSNumber(value: true)), .boolean)
        XCTAssertEqual(MGValueKind.detect(NSNumber(value: 7)), .integer)
        XCTAssertEqual(MGValueKind.detect(NSNumber(value: 1.5)), .real)
        XCTAssertEqual(MGValueKind.detect("x"), .string)
        XCTAssertEqual(MGValueKind.detect(Data([1, 2])), .data)
        XCTAssertEqual(MGValueKind.detect(Date()), .date)
        XCTAssertEqual(MGValueKind.detect([1, 2]), .array)
        XCTAssertEqual(MGValueKind.detect(["a": 1]), .dictionary)

        XCTAssertEqual(try MGValueKind.string.parse("Привет") as? String, "Привет")
        XCTAssertEqual(try MGValueKind.integer.parse("42") as? Int64, 42)
        XCTAssertEqual((try MGValueKind.real.parse("3.25") as? NSNumber)?.doubleValue, 3.25)
        XCTAssertEqual((try MGValueKind.boolean.parse("true") as? NSNumber)?.boolValue, true)
        XCTAssertEqual((try MGValueKind.boolean.parse("0") as? NSNumber)?.boolValue, false)
        let data = try MGValueKind.data.parse("AQID")
        XCTAssertEqual(data as? Data, Data([1, 2, 3]))
        XCTAssertEqual(MGValueKind.data.text(for: Data([1, 2, 3])), "AQID")
        let date = try MGValueKind.date.parse("2026-11-09T12:00:00Z")
        XCTAssertNotNil(date as? Date)
        let dateText = MGValueKind.date.text(for: date)
        XCTAssertTrue(dateText.hasPrefix("2026-11-09T12:00:00"), dateText)
        let array = try MGValueKind.array.parse("<array><string>a</string><integer>2</integer></array>")
        XCTAssertEqual((array as? [Any])?.count, 2)
        let dictionary = try MGValueKind.dictionary.parse("<dict><key>k</key><string>v</string></dict>")
        XCTAssertEqual((dictionary as? [String: Any])?["k"] as? String, "v")
        XCTAssertEqual(MGValueKind.boolean.text(for: NSNumber(value: true)), "true")
        XCTAssertEqual(MGValueKind.integer.text(for: NSNumber(value: 9)), "9")

        XCTAssertThrowsError(try MGValueKind.integer.parse("abc"))
        XCTAssertThrowsError(try MGValueKind.boolean.parse("maybe"))
        XCTAssertThrowsError(try MGValueKind.date.parse("09.11.2026"))
        XCTAssertThrowsError(try MGValueKind.data.parse("not base64!!"))
        XCTAssertThrowsError(try MGValueKind.array.parse("<dict><key>k</key><string>v</string></dict>"))
        XCTAssertThrowsError(try MGValueKind.dictionary.parse("<array><string>a</string></array>"))

        XCTAssertEqual(MobileGestaltStore.filterKeys(["zeta", "oPeik/9e8lQWMszEjbPzng", "alpha"], query: ""),
                       ["alpha", "oPeik/9e8lQWMszEjbPzng", "zeta"])
        XCTAssertEqual(MobileGestaltStore.filterKeys(["zeta", "oPeik/9e8lQWMszEjbPzng", "alpha"], query: "PEIK"),
                       ["oPeik/9e8lQWMszEjbPzng"])
    }

    func testMobileGestaltStoreJournalRollbackAndUnsafeGuard() throws {
        let plistURL = tempRoot.appendingPathComponent("mg/com.apple.MobileGestalt.plist")
        let backupRoot = tempRoot.appendingPathComponent("mg-backup", isDirectory: true)
        let stateURL = tempRoot.appendingPathComponent("mg-journal.json")
        let dangerousKey = "h9jDsbgj7xIVeIQ8S3/X3Q"
        let root: [String: Any] = [
            "CacheExtra": [
                MobileGestaltKeys.artwork: "art-old",
                MobileGestaltKeys.regionCode: "US",
                MobileGestaltKeys.regionInfo: "LL/A",
                MobileGestaltKeys.parallax: true,
                dangerousKey: "iPhone9,3",
                "unknownUniqueKey": 123
            ],
            "OtherKey": "keep"
        ]
        try writePlist(root, to: plistURL)
        let originalData = try Data(contentsOf: plistURL)

        let store = MobileGestaltStore(plistPath: plistURL.path, backupStore: TweakBackupStore(rootURL: backupRoot),
                                       stateURL: stateURL, usesGrants: false)
        XCTAssertFalse(store.hasBackup())
        let loaded = try store.loadCacheExtra()
        XCTAssertEqual(loaded[MobileGestaltKeys.regionCode] as? String, "US")
        XCTAssertEqual(loaded[dangerousKey] as? String, "iPhone9,3")
        XCTAssertEqual(loaded.count, 6)

        XCTAssertTrue(MobileGestaltStore.isSafeField(MobileGestaltKeys.regionCode))
        XCTAssertTrue(MobileGestaltStore.isSafeField(MobileGestaltKeys.artwork))
        XCTAssertFalse(MobileGestaltStore.isSafeField(dangerousKey))
        XCTAssertFalse(MobileGestaltStore.isSafeField("unknownUniqueKey"))

        XCTAssertThrowsError(try store.updateField(key: dangerousKey, value: "iPhone99,1")) { error in
            guard case MobileGestaltError.unsafeField = error else { return XCTFail("Unexpected \(error)") }
        }
        XCTAssertFalse(store.hasBackup())
        XCTAssertEqual(try Data(contentsOf: plistURL), originalData)

        let entry = try store.updateField(key: MobileGestaltKeys.regionCode, value: "CH")
        XCTAssertEqual(entry.oldText, "US")
        XCTAssertEqual(entry.newText, "CH")
        XCTAssertTrue(store.hasBackup())
        XCTAssertEqual(store.loadJournal().count, 1)
        var current = try store.loadCacheExtra()
        XCTAssertEqual(current[MobileGestaltKeys.regionCode] as? String, "CH")
        XCTAssertEqual(current[dangerousKey] as? String, "iPhone9,3")
        XCTAssertEqual(current["unknownUniqueKey"] as? Int, 123)

        _ = try store.updateField(key: MobileGestaltKeys.parallax, value: NSNumber(value: 0))
        XCTAssertEqual(store.loadJournal().count, 2)
        // The backup still keeps the first original.
        XCTAssertEqual(try store.backupStore.originalData(tweakID: MobileGestaltStore.tweakID, itemID: MobileGestaltStore.itemID,
                                                         targetPath: plistURL.path), originalData)
        let originalExtra = try XCTUnwrap(store.originalCacheExtra())
        XCTAssertEqual(originalExtra[MobileGestaltKeys.regionCode] as? String, "US")

        try store.rollbackField(key: MobileGestaltKeys.regionCode)
        current = try store.loadCacheExtra()
        XCTAssertEqual(current[MobileGestaltKeys.regionCode] as? String, "US")
        XCTAssertEqual((current[MobileGestaltKeys.parallax] as? NSNumber)?.boolValue, false)
        XCTAssertEqual(store.loadJournal().count, 3)

        XCTAssertThrowsError(try store.rollbackField(key: dangerousKey)) { error in
            guard case MobileGestaltError.unsafeField = error else { return XCTFail("Unexpected \(error)") }
        }

        let restoredCount = try store.rollbackAll()
        XCTAssertGreaterThan(restoredCount, 0)
        XCTAssertEqual(try Data(contentsOf: plistURL), originalData)
        XCTAssertTrue(store.loadJournal().isEmpty)
        current = try store.loadCacheExtra()
        XCTAssertEqual((current[MobileGestaltKeys.parallax] as? NSNumber)?.boolValue, true)
        XCTAssertEqual(try readPlist(plistURL)["OtherKey"] as? String, "keep")
        XCTAssertThrowsError(try store.rollbackAll()) { error in
            guard case MobileGestaltError.noBackup = error else { return XCTFail("Unexpected \(error)") }
        }
    }

    // MARK: - Video wallpaper descriptor helpers

    func testVideoDescriptorHelpersAndMetadataLayout() throws {
        XCTAssertEqual(VideoInspector.maximumDuration, 12)
        let portrait = VideoWallpaperDescriptor.outputSize(sourceLongEdge: 2532, sourceShortEdge: 1170)
        XCTAssertEqual(portrait.height, 1920)
        XCTAssertLessThanOrEqual(portrait.width, 886)
        XCTAssertGreaterThan(portrait.width, 880)
        XCTAssertEqual(portrait.width % 2, 0)
        let small = VideoWallpaperDescriptor.outputSize(sourceLongEdge: 640, sourceShortEdge: 360)
        XCTAssertEqual(small.height, 640)
        XCTAssertEqual(small.width % 2, 0)

        let caml = VideoWallpaperDescriptor.caml(width: 886, height: 1920, frameNames: ["0.jpg", "1.jpg"],
                                                 duration: 3.5, autoReverses: false)
        XCTAssertTrue(caml.contains("bounds=\"0 0 886 1920\""))
        XCTAssertTrue(caml.contains("src=\"assets/0.jpg\""))
        XCTAssertTrue(caml.contains("src=\"assets/1.jpg\""))
        XCTAssertTrue(caml.contains("duration=\"3.5\""))
        XCTAssertTrue(VideoWallpaperDescriptor.blankFloatingCAML().contains("_BACKGROUND"))
        let index = VideoWallpaperDescriptor.indexXML(width: 886, height: 1920)
        XCTAssertTrue(index.contains("<real>886.0</real>"))
        XCTAssertTrue(index.contains("<real>1920.0</real>"))

        let descriptor = tempRoot.appendingPathComponent("video-descriptor", isDirectory: true)
        try VideoWallpaperDescriptor.writeMetadata(at: descriptor, identifier: 4242,
                                                   outputSize: CGSize(width: 886, height: 1920),
                                                   displayName: "NIME Video", frameCount: 3)
        let fm = FileManager.default
        let contents = descriptor.appendingPathComponent("versions/1/contents", isDirectory: true)
        let wallpaper = contents.appendingPathComponent("\(VideoWallpaperDescriptor.templateName).wallpaper", isDirectory: true)
        let background = wallpaper.appendingPathComponent("9183.Custom_Background-\(VideoWallpaperDescriptor.logicalScreenClass).ca", isDirectory: true)
        let floating = wallpaper.appendingPathComponent("9183.Custom_Floating-\(VideoWallpaperDescriptor.logicalScreenClass).ca", isDirectory: true)
        XCTAssertTrue(fm.fileExists(atPath: descriptor.appendingPathComponent("com.apple.posterkit.provider.descriptor.identifier").path))
        XCTAssertTrue(fm.fileExists(atPath: descriptor.appendingPathComponent("com.apple.posterkit.role.identifier").path))
        XCTAssertTrue(fm.fileExists(atPath: descriptor.appendingPathComponent("providerInfo.plist").path))
        XCTAssertTrue(fm.fileExists(atPath: contents.appendingPathComponent("com.apple.posterkit.provider.contents.userInfo").path))
        XCTAssertTrue(fm.fileExists(atPath: background.appendingPathComponent("main.caml").path))
        XCTAssertTrue(fm.fileExists(atPath: background.appendingPathComponent("index.xml").path))
        XCTAssertTrue(fm.fileExists(atPath: background.appendingPathComponent("assets").path))
        XCTAssertTrue(fm.fileExists(atPath: floating.appendingPathComponent("main.caml").path))
        XCTAssertTrue(fm.fileExists(atPath: floating.appendingPathComponent("index.xml").path))
        let wallpaperPlist = try readPlist(wallpaper.appendingPathComponent("Wallpaper.plist"))
        XCTAssertEqual(wallpaperPlist["name"] as? String, "NIME Video")
        XCTAssertEqual(wallpaperPlist["name"] as? String, "NIME Video")
        XCTAssertEqual(wallpaperPlist["logicalScreenClass"] as? String, "810w-1080h@2x~ipad")
        let identifierData = try Data(contentsOf: descriptor.appendingPathComponent("com.apple.posterkit.provider.descriptor.identifier"))
        XCTAssertEqual(String(decoding: identifierData, as: UTF8.self), "4242")
        XCTAssertEqual(Installer.descriptorDisplayName(at: descriptor), "NIME Video")

        let camlText = try String(contentsOf: background.appendingPathComponent("main.caml"), encoding: .utf8)
        XCTAssertTrue(camlText.contains("assets/2.jpg"))

        // Installed video list is stored separately from NIME wallpaper manifests.
        let store = VideoWallpaperStore(url: tempRoot.appendingPathComponent("videos.json"))
        let item = InstalledVideoWallpaper(folderName: "ABC", version: "1", provider: VideoWallpaperStore.provider,
                                           name: "Clip", createdAt: Date())
        try store.add(item)
        XCTAssertEqual(store.load().map(\.folderName), ["ABC"])
        XCTAssertEqual(store.load().first?.record.folderName, "ABC")
        try store.remove(folderName: "ABC")
        XCTAssertTrue(store.load().isEmpty)
    }
}
