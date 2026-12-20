import XCTest
import UIKit
import ImageIO
@testable import WallpaperSetter

extension TweakServicesTests {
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

}
