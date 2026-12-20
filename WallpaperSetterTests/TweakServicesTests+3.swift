import XCTest
import UIKit
import ImageIO
@testable import WallpaperSetter

extension TweakServicesTests {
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
            XCTAssertTrue(String(describing: error).contains("fileTooLarge"), "Unexpected \(error)")
        }
        XCTAssertFalse(FileManager.default.fileExists(atPath: tooBig.path) == false)

        let fake = tempRoot.appendingPathComponent("fake.ttf")
        try Data("bad".utf8).write(to: fake)
        XCTAssertThrowsError(try service.install(from: fake)) { error in
            guard let fontError = error as? FontInstallError,
                  case .invalidFont = fontError else { return XCTFail("Unexpected \(error)") }
        }
        let files = (try? FileManager.default.contentsOfDirectory(atPath: service.filesDirectory.path)) ?? []
        XCTAssertTrue(files.isEmpty)
        XCTAssertTrue(service.loadCatalog().isEmpty)
        XCTAssertTrue(service.restoreAtLaunch().isEmpty)
    }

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
        XCTAssertEqual(sampler.intervals.count, 3)
        XCTAssertEqual(sampler.average ?? 0, 10, accuracy: 0.0001)

        XCTAssertNil(sampler.record(bytes: 100, uptime: 15))
        XCTAssertNil(sampler.record(bytes: 100, uptime: 15))
        XCTAssertTrue(sampler.intervals.isEmpty)
        XCTAssertNil(sampler.average)

        sampler.reset()
        XCTAssertNil(sampler.lastBytes)
        XCTAssertNil(sampler.lastUptime)
        XCTAssertNil(sampler.record(bytes: 500, uptime: 1))
        XCTAssertNil(sampler.record(bytes: 900, uptime: 1))
        XCTAssertTrue(sampler.intervals.isEmpty)
        XCTAssertEqual(sampler.record(bytes: 1_250_900, uptime: 2) ?? 0, 10, accuracy: 0.0001)
    }

}
