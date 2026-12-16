import XCTest
import SwiftUI
import UIKit
@testable import WallpaperSetter

final class ThemeTextContrastTests: XCTestCase {
    func testReadableAccentTextPassesContrastForSystemAndArbitraryColors() {
        let accents: [Color] = [
            Color(uiColor: .systemBlue),
            Color(uiColor: .systemOrange),
            Color(uiColor: .systemPurple),
            Color(uiColor: .systemGray),
            Color(red: 1, green: 0.15, blue: 0.18),
            Color(red: 0.12, green: 0.82, blue: 0.45),
            Color(red: 0.18, green: 0.38, blue: 1)
        ]

        for scheme in [ColorScheme.light, .dark] {
            let foreground = UIColor(NIMEReadableTextColor.foreground(for: scheme))
            let neutralSurface = UIColor(
                red: scheme == .dark ? 0.11 : 0.94,
                green: scheme == .dark ? 0.12 : 0.94,
                blue: scheme == .dark ? 0.14 : 0.96,
                alpha: 1
            )

            for (index, accent) in accents.enumerated() {
                let tintedSurface = blend(UIColor(accent), over: neutralSurface, alpha: 0.12)
                let ratio = contrastRatio(foreground, tintedSurface)
                XCTAssertGreaterThanOrEqual(
                    ratio,
                    4.5,
                    "Readable accent label must meet WCAG AA over sample tint #\(index) in \(scheme) mode (contrast \(ratio))"
                )
            }
        }
    }

    private func blend(_ foreground: UIColor, over background: UIColor, alpha: CGFloat) -> UIColor {
        let fg = components(foreground)
        let bg = components(background)
        return UIColor(
            red: fg.0 * alpha + bg.0 * (1 - alpha),
            green: fg.1 * alpha + bg.1 * (1 - alpha),
            blue: fg.2 * alpha + bg.2 * (1 - alpha),
            alpha: 1
        )
    }

    private func contrastRatio(_ first: UIColor, _ second: UIColor) -> Double {
        let luminances = [luminance(first), luminance(second)].sorted(by: >)
        return (luminances[0] + 0.05) / (luminances[1] + 0.05)
    }

    private func luminance(_ color: UIColor) -> Double {
        let rgb = components(color)
        func linear(_ component: CGFloat) -> Double {
            let value = Double(component)
            return value <= 0.04045 ? value / 12.92 : pow((value + 0.055) / 1.055, 2.4)
        }
        return 0.2126 * linear(rgb.0) + 0.7152 * linear(rgb.1) + 0.0722 * linear(rgb.2)
    }

    private func components(_ color: UIColor) -> (CGFloat, CGFloat, CGFloat) {
        var red: CGFloat = 0
        var green: CGFloat = 0
        var blue: CGFloat = 0
        var alpha: CGFloat = 0
        color.getRed(&red, green: &green, blue: &blue, alpha: &alpha)
        return (red, green, blue)
    }
}
