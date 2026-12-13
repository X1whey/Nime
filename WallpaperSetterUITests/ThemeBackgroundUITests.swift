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
        for (index, identifier) in tabIDs.enumerated() {
            tabBar.coordinate(withNormalizedOffset: CGVector(dx: (Double(index) + 0.5) / Double(tabIDs.count), dy: 0.5)).tap()
            let screenshot = app.screenshot()
            let attachment = XCTAttachment(screenshot: screenshot)
            attachment.name = "background-\(identifier)"
            attachment.lifetime = .keepAlways
            add(attachment)
            let blueExcess = blueThemePixelExcess(in: screenshot.image)
            XCTAssertGreaterThan(blueExcess ?? Int.min, 8,
                                 "Expected blue theme background on \(identifier); sampled B-R delta=\(blueExcess.map(String.init) ?? "no pixel")")
        }
    }

    private func blueThemePixelExcess(in image: UIImage) -> Int? {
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
            // A thin edge away from cards and controls should expose the full-bleed backdrop.
            context.draw(cgImage, in: CGRect(x: 0.485, y: 0, width: 1, height: 1))
            return true
        }
        guard rendered else { return nil }
        return Int(pixel[2]) - Int(pixel[0])
    }
}
