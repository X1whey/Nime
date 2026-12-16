import SwiftUI
import Combine
import UIKit

/// Full interface palette derived from one selected color with Apple's UIColor HSB APIs.
struct NIMEPalette {
    let accent: Color
    let secondary: Color
    let backgroundColors: [Color]
    let separatorColor: Color
    let isDark: Bool

    init(accent: Color, colorScheme: ColorScheme) {
        let style: UIUserInterfaceStyle = colorScheme == .dark ? .dark : .light
        let resolved = UIColor(accent).resolvedColor(with: UITraitCollection(userInterfaceStyle: style))
        var hue: CGFloat = 0
        var saturation: CGFloat = 0
        var brightness: CGFloat = 0
        var alpha: CGFloat = 1
        resolved.getHue(&hue, saturation: &saturation, brightness: &brightness, alpha: &alpha)

        let chroma = min(max(saturation, 0.24), 0.82)
        let secondaryHue = (hue + 0.08).truncatingRemainder(dividingBy: 1)
        let levels: [CGFloat] = colorScheme == .dark ? [0.12, 0.25, 0.17] : [0.97, 0.86, 0.98]
        let saturations: [CGFloat] = colorScheme == .dark
            ? [chroma * 0.78, chroma, chroma * 0.85]
            : [chroma * 0.22, chroma * 0.48, chroma * 0.18]

        self.isDark = colorScheme == .dark
        self.accent = Color(uiColor: resolved)
        self.secondary = Color(uiColor: UIColor(
            hue: secondaryHue,
            saturation: max(0.18, chroma * 0.72),
            brightness: colorScheme == .dark ? 0.88 : 0.98,
            alpha: 1
        ))
        self.backgroundColors = zip(levels, saturations).map { pair in
            Color(uiColor: UIColor(hue: hue, saturation: pair.1, brightness: pair.0, alpha: 1))
        }
        self.separatorColor = Color.primary.opacity(0.10)
    }
}

/// Soft neutral label tones that remain readable over translucent accent-colored surfaces.
enum NIMEReadableTextColor {
    static func foreground(for colorScheme: ColorScheme) -> Color {
        colorScheme == .dark
            ? Color(red: 0.87, green: 0.88, blue: 0.91)
            : Color(red: 0.20, green: 0.21, blue: 0.24)
    }
}

/// Owns the single arbitrary accent preference; the whole palette is built from this color.
@MainActor
final class ThemeManager: ObservableObject {
    @Published private(set) var accentColor: Color
    @Published private(set) var customAccentHex: String?
    @Published private(set) var customAccentBrightness: Double

    private let storageKey = "accentPalette"
    private let customColorKey = "customAccentHex"
    private let customBrightnessKey = "customAccentBrightness"
    private let defaults: UserDefaults

    static let defaultAccent = Color(uiColor: UIColor.systemBlue)

    var hasCustomAccent: Bool { customAccentHex != nil }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        let savedBrightness = defaults.object(forKey: customBrightnessKey) as? Double ?? 1.0
        let boundedBrightness = min(max(savedBrightness, 0.12), 1.0)

        if let storedHex = defaults.string(forKey: customColorKey),
           let base = UIColor(hexRGB: storedHex) {
            customAccentHex = storedHex
            customAccentBrightness = boundedBrightness
            accentColor = Self.adjustedColor(from: base, brightness: boundedBrightness)
        } else if let legacyRaw = defaults.string(forKey: storageKey),
                  let legacyColor = Self.legacyAccent(for: legacyRaw) {
            let resolved = legacyColor.resolvedColor(with: UITraitCollection(userInterfaceStyle: .light))
            let hex = resolved.rgbHex
            customAccentHex = hex
            customAccentBrightness = 1.0
            accentColor = hex == nil ? Self.defaultAccent : Color(uiColor: resolved)
            if let hex {
                defaults.set(hex, forKey: customColorKey)
            }
            defaults.set(1.0, forKey: customBrightnessKey)
        } else {
            customAccentHex = nil
            customAccentBrightness = 1.0
            accentColor = Self.defaultAccent
        }
    }

    func setAccent(_ color: Color) {
        let resolved = UIColor(color).resolvedColor(with: UITraitCollection(userInterfaceStyle: .light))
        guard let hex = resolved.rgbHex else { return }
        let base = UIColor(hexRGB: hex) ?? resolved
        customAccentHex = hex
        customAccentBrightness = 1.0
        accentColor = Self.adjustedColor(from: base, brightness: 1.0)
        defaults.set("Свой цвет", forKey: storageKey)
        defaults.set(hex, forKey: customColorKey)
        defaults.set(1.0, forKey: customBrightnessKey)
    }

    func setAccentBrightness(_ brightness: Double) {
        let bounded = min(max(brightness, 0.12), 1.0)
        guard customAccentBrightness != bounded,
              let hex = customAccentHex,
              let base = UIColor(hexRGB: hex) else { return }
        customAccentBrightness = bounded
        accentColor = Self.adjustedColor(from: base, brightness: bounded)
        defaults.set(bounded, forKey: customBrightnessKey)
    }

    func resetAccent() {
        customAccentHex = nil
        customAccentBrightness = 1.0
        accentColor = Self.defaultAccent
        defaults.set("Свой цвет", forKey: storageKey)
        defaults.removeObject(forKey: customColorKey)
        defaults.set(1.0, forKey: customBrightnessKey)
    }

    private static func adjustedColor(from color: UIColor, brightness factor: Double) -> Color {
        var hue: CGFloat = 0
        var saturation: CGFloat = 0
        var brightness: CGFloat = 0
        var alpha: CGFloat = 1
        color.getHue(&hue, saturation: &saturation, brightness: &brightness, alpha: &alpha)
        let adjusted = UIColor(
            hue: hue,
            saturation: saturation,
            brightness: min(max(brightness * CGFloat(factor), 0.12), 1),
            alpha: 1
        )
        return Color(uiColor: adjusted)
    }

    /// Migrates old stored presets to Apple's dynamic system colors.
    private static func legacyAccent(for rawValue: String) -> UIColor? {
        switch rawValue {
        case "Лёд": return .systemBlue
        case "Закат": return .systemOrange
        case "Лаванда": return .systemPurple
        case "Графит": return .systemGray
        case "Свой цвет": return nil
        default: return nil
        }
    }
}

private extension UIColor {
    convenience init?(hexRGB: String) {
        let raw = hexRGB.trimmingCharacters(in: CharacterSet(charactersIn: "#"))
        guard raw.count == 6, let value = UInt32(raw, radix: 16) else { return nil }
        self.init(red: CGFloat((value >> 16) & 0xff) / 255,
                  green: CGFloat((value >> 8) & 0xff) / 255,
                  blue: CGFloat(value & 0xff) / 255,
                  alpha: 1)
    }

    var rgbHex: String? {
        var red: CGFloat = 0
        var green: CGFloat = 0
        var blue: CGFloat = 0
        var alpha: CGFloat = 0
        guard getRed(&red, green: &green, blue: &blue, alpha: &alpha) else { return nil }
        return String(format: "#%02X%02X%02X",
                      Int((red * 255).rounded()),
                      Int((green * 255).rounded()),
                      Int((blue * 255).rounded()))
    }
}

/// Makes the entire tab hosting viewport transparent; the single root ThemeBackground shows through.
struct TransparentTabPage: ViewModifier {
    func body(content: Content) -> some View {
        content
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Color.clear, ignoresSafeAreaEdges: .all)
            .background {
                TransparentHostingSurfaceProbeView()
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            }
    }
}

/// Independent, non-scrolling, full-bleed visual background. Foreground screens never own its layout.
struct ThemeBackground: View {
    let accent: Color
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @AppStorage("backgroundWaveIntensity") private var waveIntensity = 0.82

    var body: some View {
        let palette = NIMEPalette(accent: accent, colorScheme: colorScheme)
        GeometryReader { proxy in
            let size = proxy.size
            let glow = max(size.width * 1.35, 420)
            ZStack {
                LinearGradient(
                    colors: palette.backgroundColors,
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
                Circle()
                    .fill(RadialGradient(colors: [palette.accent.opacity(0.42), .clear], center: .center, startRadius: 0, endRadius: glow * 0.52))
                    .frame(width: glow, height: glow)
                    .position(x: size.width * 0.88, y: size.height * 0.22)
                Circle()
                    .fill(RadialGradient(colors: [palette.secondary.opacity(0.34), .clear], center: .center, startRadius: 0, endRadius: glow * 0.48))
                    .frame(width: glow * 0.9, height: glow * 0.9)
                    .position(x: size.width * 0.10, y: size.height * 0.78)
                ThemeLiquidWaves(accent: palette.accent, secondary: palette.secondary, intensity: waveIntensity)
                    .frame(width: size.width, height: size.height)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            }
            .frame(width: size.width, height: size.height)
                .animation(reduceMotion ? nil : .easeInOut(duration: 0.22), value: accent)
                .animation(reduceMotion ? nil : .easeInOut(duration: 0.18), value: waveIntensity)
        }
        .ignoresSafeArea()
        .accessibilityHidden(true)
    }
}

/// Broad, curved ribbons mimic a liquid wallpaper; their palette follows the selected color.
private struct ThemeLiquidWaves: View {
    let accent: Color
    let secondary: Color
    let intensity: Double

    var body: some View {
        Canvas { context, size in
            guard size.width > 0, size.height > 0 else { return }

            let upper = wave(
                size: size,
                start: CGPoint(x: 0.64, y: -0.08),
                control1: CGPoint(x: 0.57, y: 0.18),
                control2: CGPoint(x: 0.72, y: 0.24),
                end: CGPoint(x: 1.10, y: 0.37)
            )
            let crossing = wave(
                size: size,
                start: CGPoint(x: -0.14, y: 0.24),
                control1: CGPoint(x: 0.22, y: 0.35),
                control2: CGPoint(x: 0.52, y: 0.25),
                end: CGPoint(x: 1.12, y: 0.49)
            )
            let center = wave(
                size: size,
                start: CGPoint(x: -0.12, y: 0.43),
                control1: CGPoint(x: 0.28, y: 0.51),
                control2: CGPoint(x: 0.69, y: 0.66),
                end: CGPoint(x: 1.13, y: 0.72)
            )
            let lower = wave(
                size: size,
                start: CGPoint(x: -0.14, y: 0.81),
                control1: CGPoint(x: 0.25, y: 0.73),
                control2: CGPoint(x: 0.68, y: 0.82),
                end: CGPoint(x: 1.14, y: 0.96)
            )

            stroke(upper, in: &context, size: size, tint: accent, width: size.width * 0.30, highlight: secondary, intensity: intensity)
            stroke(crossing, in: &context, size: size, tint: secondary, width: size.width * 0.25, highlight: .white, intensity: intensity)
            stroke(center, in: &context, size: size, tint: accent, width: size.width * 0.36, highlight: secondary, intensity: intensity)
            stroke(lower, in: &context, size: size, tint: secondary, width: size.width * 0.28, highlight: .white, intensity: intensity)
        }
        .blendMode(.screen)
    }

    private func wave(size: CGSize, start: CGPoint, control1: CGPoint, control2: CGPoint, end: CGPoint) -> Path {
        func point(_ unit: CGPoint) -> CGPoint {
            CGPoint(x: unit.x * size.width, y: unit.y * size.height)
        }
        var path = Path()
        path.move(to: point(start))
        path.addCurve(to: point(end), control1: point(control1), control2: point(control2))
        return path
    }

    private func stroke(_ path: Path, in context: inout GraphicsContext, size: CGSize, tint: Color, width: CGFloat, highlight: Color, intensity: Double) {
        let strength = min(max(intensity, 0), 1)
        guard strength > 0 else { return }

        var outerGlow = context
        outerGlow.addFilter(.blur(radius: max(size.width * 0.09, 20)))
        outerGlow.stroke(
            path,
            with: .color(tint.opacity(0.25 * strength)),
            style: StrokeStyle(lineWidth: width, lineCap: .round)
        )

        var innerGlow = context
        innerGlow.addFilter(.blur(radius: max(size.width * 0.035, 8)))
        innerGlow.stroke(
            path,
            with: .color(highlight.opacity(0.14 * strength)),
            style: StrokeStyle(lineWidth: width * 0.62, lineCap: .round)
        )

        let edge = Gradient(colors: [
            .clear,
            tint.opacity(0.10 * strength),
            highlight.opacity(0.30 * strength),
            .white.opacity(0.50 * strength),
            highlight.opacity(0.24 * strength),
            .clear
        ])
        context.stroke(
            path,
            with: .linearGradient(edge, startPoint: CGPoint(x: 0, y: 0), endPoint: CGPoint(x: size.width, y: size.height)),
            style: StrokeStyle(lineWidth: max(size.width * 0.006, 1.5), lineCap: .round)
        )
    }
}
