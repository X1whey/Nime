import XCTest
@testable import WallpaperSetter

final class StatusBarStoreTests: XCTestCase {
    func testArchiveDecodesWithNSKeyedUnarchiver() throws {
        let data = try makeArchive()
        let unarchiver = try NSKeyedUnarchiver(forReadingFrom: data)
        unarchiver.requiresSecureCoding = false
        let root = unarchiver.decodeObject(forKey: NSKeyedArchiveRootObjectKey)
        XCTAssertNotNil(root)
        unarchiver.finishDecoding()
    }

    private func makeArchive() throws -> Data {
        let record = NSMutableDictionary()
        let cellular = NSMutableDictionary()
        cellular["string"] = "NIME"
        cellular["crossfadeString"] = cellular["string"]
        cellular["status"] = 5
        cellular["enabled"] = true
        cellular["displayValue"] = 4
        cellular["rawValue"] = 4
        cellular["type"] = 10
        cellular["displayRawValue"] = 0
        cellular["numberSharingState"] = 0
        cellular["badgeString"] = NSNull()
        cellular["suffixString"] = NSNull()
        record["statusBarData"] = ["cellularEntry": cellular]
        let archiver = NSKeyedArchiver(requiringSecureCoding: false)
        archiver.encode(record, forKey: NSKeyedArchiveRootObjectKey)
        archiver.finishEncoding()
        return archiver.encodedData
    }
}
