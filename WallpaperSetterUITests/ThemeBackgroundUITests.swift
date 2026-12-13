import XCTest
import UIKit

final class ThemeBackgroundUITests: XCTestCase {
    @MainActor
    func testThemeBackgroundRemainsVisibleOnEveryTab() throws {
        let app = XCUIApplication()
        app.launchArguments += ["-accentPalette", "Лёд"]
        app.launch()

        let tabBar = app.tabBars.firstMatch
        XCTAssertTrue(tabBar.waitForExistence(timeout: 10), "The app tab bar should appear")

        let tabNames = ["Обои", "Движок", "Настройки", "Журнал"]
        for name in tabNames {
            let tab = tabBar.buttons[name]
            XCTAssertTrue(tab.waitForExistence(timeout: 5), "Missing tab: \(name)")
            tab.tap()
            XCTAssertTrue(waitForBackgroundTint(in: app), "The shared background should remain visible on tab: \(name)")
        }
    }

    private func waitForBackgroundTint(in app: XCUIApplication) -> Bool {
        let deadline = Date().addingTimeInterval(3)
        while Date() < deadline {
            if hasBlueThemePixel(in: app.screenshot().image) { return true }
            RunLoop.current.run(until: Date().addingTimeInterval(0.1))
        }
        return false
    }

    private func hasBlueThemePixel(in image: UIImage) -> Bool {
        guard let cgImage = image.cgImage else { return false }
        let width = cgImage.width
        let height = cgImage.height
        guard width > 10, height > 10 else { return false }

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
            // A thin edge away from cards and controls should expose the full-bleed backdrop.
            context.draw(cgImage, in: CGRect(x: -0.015, y: -0.5, width: 1, height: 1))
            return true
        }
        guard rendered else { return false }
        return Double(pixel[2]) > Double(pixel[0]) + 8
    }
}
