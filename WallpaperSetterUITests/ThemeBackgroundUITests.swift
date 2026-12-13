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

        let tabIDs = ["tab-home", "tab-engine", "tab-settings", "tab-logs"]
        for identifier in tabIDs {
            let tab = tabBar.buttons[identifier]
            XCTAssertTrue(tab.waitForExistence(timeout: 5), "Missing tab: \(identifier)")
            tab.tap()
            let screenshot = app.screenshot()
            let attachment = XCTAttachment(screenshot: screenshot)
            attachment.name = "background-\(identifier)"
            attachment.lifetime = .keepAlways
            add(attachment)
            XCTAssertTrue(hasBlueThemePixel(in: screenshot.image), "The shared background should remain visible on tab: \(identifier)")
        }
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
            context.draw(cgImage, in: CGRect(x: 0.485, y: 0, width: 1, height: 1))
            return true
        }
        guard rendered else { return false }
        return Double(pixel[2]) > Double(pixel[0]) + 8
    }
}
