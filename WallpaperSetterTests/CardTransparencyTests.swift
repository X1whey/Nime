import XCTest
@testable import WallpaperSetter

final class CardTransparencyTests: XCTestCase {
    func testHigherTransparencyMakesTheiOS26CardTintMoreTransparent() {
        let opaque = CardTransparency.opacity(for: 0.2, maximumOpacity: 0.42)
        let transparent = CardTransparency.opacity(for: 0.95, maximumOpacity: 0.42)

        XCTAssertGreaterThan(opaque, transparent)
        XCTAssertEqual(opaque, 0.336, accuracy: 0.0001)
        XCTAssertEqual(transparent, 0.021, accuracy: 0.0001)
    }

    func testLegacyMaterialOpacityMovesInTheSameDirection() {
        let opaque = CardTransparency.legacyMaterialOpacity(for: 0.2)
        let transparent = CardTransparency.legacyMaterialOpacity(for: 0.95)

        XCTAssertGreaterThan(opaque, transparent)
        XCTAssertEqual(opaque, 0.884, accuracy: 0.0001)
        XCTAssertEqual(transparent, 0.449, accuracy: 0.0001)
    }

    func testTransparencyCalculationsClampOutOfRangeValues() {
        XCTAssertEqual(CardTransparency.opacity(for: -1, maximumOpacity: 0.42), 0.42, accuracy: 0.0001)
        XCTAssertEqual(CardTransparency.opacity(for: 2, maximumOpacity: 0.42), 0, accuracy: 0.0001)
    }
}
