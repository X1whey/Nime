import XCTest
import UIKit
import ImageIO
@testable import WallpaperSetter

extension TweakServicesTests {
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

}
