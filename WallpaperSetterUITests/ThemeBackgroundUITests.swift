import XCTest
import UIKit

final class ThemeBackgroundUITests: XCTestCase {
    @MainActor
    func testSelectedThemeUpdatesEveryTabImmediately() throws {
        let app = XCUIApplication()
        app.launchArguments += ["-accentPalette", "Лёд"]
        app.launch()

        let tabBar = app.tabBars.firstMatch
        XCTAssertTrue(tabBar.waitForExistence(timeout: 10), "The app tab bar should appear")

        tapTab(0, in: tabBar)
        tapTab(2, in: tabBar)

        let sunset = app.segmentedControls.buttons["Закат"]
        XCTAssertTrue(sunset.waitForExistence(timeout: 5), "Theme picker should be available in Settings")
        for _ in 0..<5 where !sunset.isHittable {
            app.scrollViews.firstMatch.swipeUp()
        }
        XCTAssertTrue(sunset.isHittable, "Theme picker should be reachable in Settings")
        sunset.tap()
        XCTAssertTrue(sunset.isSelected, "Sunset theme should become active immediately")

        let tabIDs = ["tab-home", "tab-engine", "tab-settings", "tab-logs"]
        for (index, identifier) in tabIDs.enumerated() {
            tapTab(index, in: tabBar)
            let screenshot = app.screenshot()
            let attachment = XCTAttachment(screenshot: screenshot)
            attachment.name = "sunset-theme-\(identifier)"
            attachment.lifetime = .keepAlways
            add(attachment)
            let redExcess = waitForSunsetTheme(in: app)
            XCTAssertGreaterThan(redExcess ?? Int.min, 8,
                                 "Theme color did not propagate to \(identifier); sampled R-B delta=\(redExcess.map(String.init) ?? "no pixel")")
        }
    }

    @MainActor
    private func tapTab(_ index: Int, in tabBar: XCUIElement) {
        tabBar.coordinate(withNormalizedOffset: CGVector(dx: (Double(index) + 0.5) / 4, dy: 0.5)).tap()
    }

    @MainActor
    private func waitForSunsetTheme(in app: XCUIApplication) -> Int? {
        let deadline = Date().addingTimeInterval(3)
        var latest: Int?
        while Date() < deadline {
            latest = redThemePixelExcess(in: app.screenshot().image)
            if let latest, latest > 8 { return latest }
            RunLoop.current.run(until: Date().addingTimeInterval(0.1))
        }
        return latest
    }

    private func redThemePixelExcess(in image: UIImage) -> Int? {
        guard let cgImage = image.cgImage else { return nil }
        let width = cgImage.width
        let height = cgImage.height
        guard width > 10, height > 10 else { return nil }

        var pixel = [UInt8](repeating: 0, count: 4)
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        let bitmapInfo = CGBitmapInfo.byteOrder32Big.rawValue | CGImageAlphaInfo.premultipliedLast.rawValue
        let rendered = pixel.withUnsafeMutableBytes { bytes -> Bool in
            guard let context = CGContext(data: bytes.baseAddress,
                                          width: 1,
                                          height: 1,
                                          bitsPerComponent: 8,
                                          bytesPerRow: 4,
                                          space: colorSpace,
                                          bitmapInfo: bitmapInfo) else { return false }
            // Sample the far edge in a safe-area corner, away from cards and wide wave ribbons.
            context.draw(cgImage, in: CGRect(x: 0.485, y: -0.48, width: 1, height: 1))
            return true
        }
        guard rendered else { return nil }
        return Int(pixel[0]) - Int(pixel[2])
    }
}
