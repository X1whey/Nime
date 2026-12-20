import XCTest
import UIKit
import ImageIO
@testable import WallpaperSetter

extension TweakServicesTests {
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

        let player = NimeSoundPlayer(bundle: Bundle(for: TweakServicesTests.self))
        XCTAssertNoThrow(try? player.play(id: "none"))
        XCTAssertThrowsError(try player.play(id: "chime")) { error in
            guard case NimeSoundError.resourceMissing = error else {
                return XCTFail("Expected resourceMissing, got \(error)")
            }
        }
    }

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

        let fileRoot = tempRoot.appendingPathComponent("carplay-file", isDirectory: false)
        try Data("x".utf8).write(to: fileRoot)
        let broken = CarPlayWallpaperService(rootURL: fileRoot)
        XCTAssertThrowsError(try broken.export(image: image, canvas: canvas, zoom: 1, offset: .zero))
        XCTAssertTrue(broken.loadState().active == nil)
    }

}
