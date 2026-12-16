import XCTest
@testable import WallpaperSetter

final class StatusBarStoreTests: XCTestCase {
    func testSupportedKeysDependOnIOSMajor() {
        // iOS 15 is not supported at all.
        for feature in StatusBarFeature.allCases {
            XCTAssertFalse(StatusBarAvailability.isSupported(feature, iosMajor: 15), "\(feature) on iOS 15")
        }
        // iOS 16-26 classic struct supports all real features.
        for feature in [StatusBarFeature.carrier, .networkType, .numericSignal, .hideWiFi,
                        .hideBattery, .hideBluetooth, .hideSignal, .hideFocus] {
            XCTAssertTrue(StatusBarAvailability.isSupported(feature, iosMajor: 16), "\(feature) on iOS 16")
            XCTAssertTrue(StatusBarAvailability.isSupported(feature, iosMajor: 26), "\(feature) on iOS 26")
        }
        // iOS 27 archive supports only a subset.
        XCTAssertTrue(StatusBarAvailability.isSupported(.carrier, iosMajor: 27))
        XCTAssertTrue(StatusBarAvailability.isSupported(.networkType, iosMajor: 27))
        XCTAssertTrue(StatusBarAvailability.isSupported(.hideBluetooth, iosMajor: 27))
        XCTAssertTrue(StatusBarAvailability.isSupported(.hideFocus, iosMajor: 27))
        XCTAssertFalse(StatusBarAvailability.isSupported(.numericSignal, iosMajor: 27))
        XCTAssertFalse(StatusBarAvailability.isSupported(.hideWiFi, iosMajor: 27))
        XCTAssertFalse(StatusBarAvailability.isSupported(.hideBattery, iosMajor: 27))
        XCTAssertFalse(StatusBarAvailability.isSupported(.hideSignal, iosMajor: 27))
        // These never work through statusBarOverrides without injection.
        for major in [16, 18, 26, 27] {
            XCTAssertFalse(StatusBarAvailability.isSupported(.wifiSpeed, iosMajor: major))
            XCTAssertFalse(StatusBarAvailability.isSupported(.batteryPercent, iosMajor: major))
            XCTAssertFalse(StatusBarAvailability.isSupported(.clockSeconds, iosMajor: major))
        }
    }

    func testClassicOverridesEncodeCarrierNetworkSignalAndHiddenIcons() throws {
        var settings = StatusBarSettings()
        settings.carrier = "NIME Test"
        settings.networkType = StatusBarNetworkType.fourG.rawValue
        settings.numericSignal = true
        settings.hideWiFi = true
        settings.hideBattery = true
        settings.hideBluetooth = true
        settings.hideSignal = true
        settings.hideFocus = true

        let data = StatusBarClassicCodec.build(baseline: nil, settings: settings, iosMajor: 18)
        XCTAssertEqual(data.count, StatusBarClassicCodec.expectedSize)

        let info = StatusBarClassicCodec.describe(data)
        XCTAssertEqual(info["valid"] as? Bool, true)
        XCTAssertEqual(info["overrideCarrier"] as? Int, 1)
        XCTAssertEqual(info["carrier"] as? String, "NIME Test")
        XCTAssertEqual(info["carrierCrossfade"] as? String, "NIME Test")
        XCTAssertEqual(info["overrideNetworkType"] as? Int, 1)
        XCTAssertEqual(info["networkType"] as? Int, 5)
        XCTAssertEqual(info["overrideNumericSignal"] as? Int, 1)
        XCTAssertEqual(info["numericSignal"] as? Int, 1)
        let hidden = Set((info["hiddenItems"] as? [Int]) ?? [])
        XCTAssertEqual(hidden, Set([2, 4, 9, 12, 16]))
    }

    func testClassicBuildKeepsBaselineOverridesFromOtherTools() throws {
        var otherTool = StatusBarSettings()
        otherTool.hideBluetooth = true
        let baseline = StatusBarClassicCodec.build(baseline: nil, settings: otherTool, iosMajor: 18)

        var ours = StatusBarSettings()
        ours.carrier = "Only carrier"
        let data = StatusBarClassicCodec.build(baseline: baseline, settings: ours, iosMajor: 18)
        let info = StatusBarClassicCodec.describe(data)
        XCTAssertEqual(info["carrier"] as? String, "Only carrier")
        let hidden = Set((info["hiddenItems"] as? [Int]) ?? [])
        XCTAssertTrue(hidden.contains(16), "Baseline hidden Bluetooth must survive our write")
        XCTAssertEqual(info["overrideNetworkType"] as? Int, 0)
        XCTAssertEqual(info["overrideNumericSignal"] as? Int, 0)
    }

    func testSettingsSanitizeDropsUnsupportedItemsForArchVersion() {
        var settings = StatusBarSettings()
        settings.carrier = "  NIME  "
        settings.networkType = 5
        settings.numericSignal = true
        settings.hideWiFi = true
        settings.hideBattery = true
        settings.hideBluetooth = true
        settings.hideSignal = true
        settings.hideFocus = true

        let ios27 = settings.sanitized(for: 27)
        XCTAssertEqual(ios27.carrier, "NIME")
        XCTAssertEqual(ios27.networkType, 5)
        XCTAssertTrue(ios27.hideBluetooth)
        XCTAssertTrue(ios27.hideFocus)
        XCTAssertFalse(ios27.numericSignal)
        XCTAssertFalse(ios27.hideWiFi)
        XCTAssertFalse(ios27.hideBattery)
        XCTAssertFalse(ios27.hideSignal)

        let ios15 = settings.sanitized(for: 15)
        XCTAssertTrue(ios15.isEmpty)
    }

    func testArchivePlistEncodesCarrierNetworkAndHiddenEntries() throws {
        var settings = StatusBarSettings()
        settings.carrier = "NIME Test"
        settings.networkType = StatusBarNetworkType.lte.rawValue
        settings.hideBluetooth = true
        settings.hideFocus = true

        let data = try XCTUnwrap(StatusBarArchiveBuilder.data(from: settings))
        XCTAssertEqual(String(data: data.prefix(8), encoding: .ascii), "bplist00")

        let plist = try XCTUnwrap(PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any])
        XCTAssertEqual(plist["$archiver"] as? String, "NSKeyedArchiver")
        let objects = try XCTUnwrap(plist["$objects"] as? [Any])
        let dictionaries = objects.compactMap { $0 as? [String: Any] }
        let strings = objects.compactMap { $0 as? String }

        XCTAssertTrue(strings.contains("NIME Test"))
        XCTAssertTrue(dictionaries.contains { $0["$classname"] as? String == "STStatusBarDataCellularEntry" })
        XCTAssertTrue(dictionaries.contains { $0["$classname"] as? String == "STStatusBarDataBluetoothEntry" })
        XCTAssertTrue(dictionaries.contains { $0["$classname"] as? String == "STStatusBarDataQuietModeEntry" })

        // Cellular entry has network type 6 (LTE). Class references are UID links into
        // `$objects`, so entries are identified by their own fields here.
        XCTAssertTrue(dictionaries.contains { dict in
            (dict["type"] as? Int) == 6 && (dict["displayRawValue"] as? Int) == 0
                && (dict["enabled"] as? Bool) == true
        })
        // Root data dictionary carries cellular, bluetooth and quiet mode entries.
        let dataDict = try XCTUnwrap(dictionaries.first { dict in
            let keys = Set(dict.keys)
            return keys.contains("cellularEntry") && keys.contains("bluetoothEntry") && keys.contains("quietModeEntry")
        })
        XCTAssertNotNil(dataDict["cellularEntry"])
        // Disabled hidden entries are marked enabled = false.
        XCTAssertTrue(dictionaries.contains { dict in
            dict["batteryEntry"] != nil && dict["state"] != nil && (dict["enabled"] as? Bool) == false
        })
        XCTAssertTrue(dictionaries.contains { dict in
            dict["focusName"] != nil && dict["boolValue"] != nil && (dict["enabled"] as? Bool) == false
        })
    }

    func testClassicStoreBackupSingleRevertAndRevertAll() throws {
        let root = try makeTempDirectory(prefix: "nime-statusbar-classic")
        defer { try? FileManager.default.removeItem(at: root) }
        let backupRoot = root.appendingPathComponent("backups", isDirectory: true)
        let overrideFile = root.appendingPathComponent("statusBarOverrides")
        let state = root.appendingPathComponent("state.json")
        let store = StatusBarStore(backupStore: TweakBackupStore(rootURL: backupRoot),
                                   iosMajor: 18,
                                   classicPath: overrideFile.path,
                                   archivePath: root.appendingPathComponent("StatusBarOverrides.archive").path,
                                   stateURL: state,
                                   usesGrants: false)

        var settings = StatusBarSettings()
        settings.carrier = "NIME"
        let first = try store.apply(settings)
        XCTAssertEqual(first.settings.carrier, "NIME")
        XCTAssertTrue(FileManager.default.fileExists(atPath: overrideFile.path))
        XCTAssertTrue(store.hasBackup())
        XCTAssertEqual(try store.loadSettings().carrier, "NIME")
        let firstData = try Data(contentsOf: overrideFile)
        XCTAssertEqual(StatusBarClassicCodec.describe(firstData)["carrier"] as? String, "NIME")
        XCTAssertEqual(StatusBarClassicCodec.describe(firstData)["overrideCarrier"] as? Int, 1)

        settings.hideWiFi = true
        _ = try store.apply(settings)
        let bothData = try Data(contentsOf: overrideFile)
        XCTAssertEqual(Set((StatusBarClassicCodec.describe(bothData)["hiddenItems"] as? [Int]) ?? []), Set([9]))
        XCTAssertEqual(StatusBarClassicCodec.describe(bothData)["carrier"] as? String, "NIME")

        // Revert only the Wi-Fi item; carrier stays.
        settings.hideWiFi = false
        _ = try store.apply(settings)
        let carrierOnly = try Data(contentsOf: overrideFile)
        XCTAssertEqual(StatusBarClassicCodec.describe(carrierOnly)["carrier"] as? String, "NIME")
        XCTAssertEqual((StatusBarClassicCodec.describe(carrierOnly)["hiddenItems"] as? [Int]) ?? [], [])
        XCTAssertTrue(store.hasBackup(), "Backup must stay while another item is active")

        // Revert all: original file did not exist, so it must be removed and backup cleared.
        let restored = try store.revertAll()
        XCTAssertEqual(restored, 1)
        XCTAssertFalse(FileManager.default.fileExists(atPath: overrideFile.path))
        XCTAssertFalse(store.hasBackup())
        XCTAssertTrue(store.loadSettings().isEmpty)
    }

    func testStoreRestoresExistingOriginalFileByteForByte() throws {
        let root = try makeTempDirectory(prefix: "nime-statusbar-restore")
        defer { try? FileManager.default.removeItem(at: root) }
        let overrideFile = root.appendingPathComponent("statusBarOverrides")
        let original = Data("ORIGINAL-STATUS-BAR-BYTES".utf8)
        try original.write(to: overrideFile, options: .atomic)
        let store = StatusBarStore(backupStore: TweakBackupStore(rootURL: root.appendingPathComponent("backups")),
                                   iosMajor: 18,
                                   classicPath: overrideFile.path,
                                   archivePath: root.appendingPathComponent("StatusBarOverrides.archive").path,
                                   stateURL: root.appendingPathComponent("state.json"),
                                   usesGrants: false)
        var settings = StatusBarSettings()
        settings.hideBattery = true
        _ = try store.apply(settings)
        XCTAssertNotEqual(try Data(contentsOf: overrideFile), original)
        XCTAssertEqual(try store.backupStore.originalData(tweakID: StatusBarStore.tweakID,
                                                          itemID: StatusBarStore.itemID,
                                                          targetPath: overrideFile.path),
                       original)
        _ = try store.revertAll()
        XCTAssertEqual(try Data(contentsOf: overrideFile), original)
        XCTAssertFalse(store.hasBackup())
    }

    func testArchiveStoreWritesPlistAndRevertsAbsentOriginal() throws {
        let root = try makeTempDirectory(prefix: "nime-statusbar-archive")
        defer { try? FileManager.default.removeItem(at: root) }
        let archiveFile = root.appendingPathComponent("StatusBarOverrides.archive")
        let store = StatusBarStore(backupStore: TweakBackupStore(rootURL: root.appendingPathComponent("backups")),
                                   iosMajor: 27,
                                   classicPath: root.appendingPathComponent("statusBarOverrides").path,
                                   archivePath: archiveFile.path,
                                   stateURL: root.appendingPathComponent("state.json"),
                                   usesGrants: false)
        var settings = StatusBarSettings()
        settings.carrier = "NIME 27"
        settings.hideBluetooth = true
        settings.hideWiFi = true // unsupported on iOS 27 and must be dropped
        let report = try store.apply(settings)
        XCTAssertTrue(report.usedArchive)
        XCTAssertFalse(report.settings.hideWiFi)
        let data = try Data(contentsOf: archiveFile)
        XCTAssertEqual(String(data: data.prefix(8), encoding: .ascii), "bplist00")
        let plist = try XCTUnwrap(PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any])
        XCTAssertEqual(plist["$archiver"] as? String, "NSKeyedArchiver")

        let restored = try store.revertAll()
        XCTAssertEqual(restored, 1)
        XCTAssertFalse(FileManager.default.fileExists(atPath: archiveFile.path))
        XCTAssertFalse(store.hasBackup())
        XCTAssertTrue(store.loadSettings().isEmpty)
    }

    private func makeTempDirectory(prefix: String) throws -> URL {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("\(prefix)-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }
}
