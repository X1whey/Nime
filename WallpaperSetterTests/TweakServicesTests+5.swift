import XCTest
import UIKit
import ImageIO
@testable import WallpaperSetter

extension TweakServicesTests {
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

        _ = try store.reset()
        XCTAssertEqual(try readPlist(plistURL)["keepKey"] as? String, "keep")
    }

}
