import SwiftUI
import Combine
import UIKit

/// Persisted visual themes. The legacy `accentPalette` key and existing raw values remain stable.
enum NIMETheme: String, CaseIterable, Identifiable, Hashable {
    case ice = "Лёд"
    case sunset = "Закат"
    case lavender = "Лаванда"
    case graphite = "Графит"
    case custom = "Свой цвет"

    var id: String { rawValue }

    var color: Color {
        switch self {
        case .ice: return Color(red: 0.28, green: 0.59, blue: 0.95)
        case .sunset: return Color(red: 0.98, green: 0.48, blue: 0.27)
        case .lavender: return Color(red: 0.68, green: 0.43, blue: 0.95)
        case .graphite: return Color(red: 0.63, green: 0.69, blue: 0.79)
        case .custom: return NIMETheme.ice.color
        }
    }

    var secondary: Color {
        switch self {
        case .ice: return Color(red: 0.78, green: 0.89, blue: 1.0)
        case .sunset: return Color(red: 1.0, green: 0.79, blue: 0.65)
        case .lavender: return Color(red: 0.89, green: 0.79, blue: 1.0)
        case .graphite: return Color(red: 0.83, green: 0.87, blue: 0.94)
        case .custom: return NIMETheme.ice.secondary
        }
    }

    var darkBackground: [Color] {
        switch self {
        case .ice: return [Color(red: 0.08, green: 0.16, blue: 0.30), Color(red: 0.16, green: 0.34, blue: 0.56), Color(red: 0.10, green: 0.19, blue: 0.35)]
        case .sunset: return [Color(red: 0.25, green: 0.13, blue: 0.17), Color(red: 0.49, green: 0.25, blue: 0.22), Color(red: 0.27, green: 0.16, blue: 0.23)]
        case .lavender: return [Color(red: 0.17, green: 0.12, blue: 0.30), Color(red: 0.37, green: 0.22, blue: 0.57), Color(red: 0.19, green: 0.18, blue: 0.37)]
        case .graphite: return [Color(red: 0.14, green: 0.17, blue: 0.23), Color(red: 0.34, green: 0.39, blue: 0.49), Color(red: 0.16, green: 0.19, blue: 0.27)]
        case .custom: return NIMETheme.ice.darkBackground
        }
    }

    var lightBackground: [Color] {
        switch self {
        case .ice: return [Color(red: 0.72, green: 0.84, blue: 0.98), Color(red: 0.52, green: 0.70, blue: 0.93), Color(red: 0.82, green: 0.89, blue: 0.99)]
        case .sunset: return [Color(red: 1.0, green: 0.82, blue: 0.72), Color(red: 0.98, green: 0.62, blue: 0.47), Color(red: 1.0, green: 0.87, blue: 0.79)]
        case .lavender: return [Color(red: 0.85, green: 0.77, blue: 0.99), Color(red: 0.70, green: 0.55, blue: 0.92), Color(red: 0.89, green: 0.82, blue: 0.99)]
        case .graphite: return [Color(red: 0.80, green: 0.83, blue: 0.89), Color(red: 0.65, green: 0.70, blue: 0.79), Color(red: 0.87, green: 0.89, blue: 0.94)]
        case .custom: return NIMETheme.ice.lightBackground
        }
    }

    var backgroundBase: Color { darkBackground[0] }
    var backgroundGradient: [Color] { darkBackground }
    var backgroundHighlights: [Color] { [color.opacity(0.42), secondary.opacity(0.30)] }
    var glassTint: Color { color }
    var glassMaterial: Material { .regular }
    var primaryAccent: Color { color }
    var secondaryAccent: Color { secondary }
    var cardSurface: Color { secondary }
    var glassBorder: Color { .white.opacity(0.22) }
    var glassHighlight: Color { .white.opacity(0.42) }
    var accentColor: Color { color }
    var primaryText: Color { .primary }
    var secondaryText: Color { .secondary }
    var buttonBackground: Color { color.opacity(0.18) }
    var buttonColor: Color { color }
    var selectedTabBackground: Color { color.opacity(0.24) }
    var selectedTabColor: Color { color }
    var iconColor: Color { color }
    var separatorColor: Color { .primary.opacity(0.10) }
    var statusColor: Color { color }
    var cardMaterial: Material { glassMaterial }
}

/// Soft neutral label tones that remain readable over translucent accent-colored surfaces.
enum NIMEReadableTextColor {
    static func foreground(for colorScheme: ColorScheme) -> Color {
        colorScheme == .dark
            ? Color(red: 0.87, green: 0.88, blue: 0.91)
            : Color(red: 0.20, green: 0.21, blue: 0.24)
    }
}

/// Owns preset and custom accent preferences while preserving the legacy `accentPalette` key.
@MainActor
final class ThemeManager: ObservableObject {
    @Published private(set) var theme: NIMETheme
    @Published private(set) var customAccentHex: String?
    @Published private(set) var customAccentBrightness: Double

    private let storageKey = "accentPalette"
    private let customColorKey = "customAccentHex"
    private let customBrightnessKey = "customAccentBrightness"
    private let defaults: UserDefaults

    var hasCustomAccent: Bool { customAccentHex != nil }

    var accentColor: Color {
        guard let customAccentHex, let uiColor = UIColor(hexRGB: customAccentHex) else { return theme.color }
        var hue: CGFloat = 0
        var saturation: CGFloat = 0
        var brightness: CGFloat = 0
        var alpha: CGFloat = 1
        uiColor.getHue(&hue, saturation: &saturation, brightness: &brightness, alpha: &alpha)
        let adjusted = UIColor(hue: hue,
                               saturation: saturation,
                               brightness: min(max(brightness * customAccentBrightness, 0.12), 1),
                               alpha: 1)
        return Color(uiColor: adjusted)
    }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        let storedTheme = defaults.string(forKey: storageKey).flatMap(NIMETheme.init(rawValue:)) ?? .ice
        let storedHex = defaults.string(forKey: customColorKey).flatMap { UIColor(hexRGB: $0) == nil ? nil : $0 }
        theme = storedHex == nil && storedTheme == .custom ? .ice : storedTheme
        customAccentHex = storedHex
        let savedBrightness = defaults.object(forKey: customBrightnessKey) as? Double ?? 1.0
        customAccentBrightness = min(max(savedBrightness, 0.12), 1.0)
    }

    func select(_ theme: NIMETheme) {
        if theme == .custom {
            if customAccentHex == nil {
                setCustomAccent(NIMETheme.ice.color)
            } else if self.theme != .custom {
                self.theme = .custom
                defaults.set(theme.rawValue, forKey: storageKey)
            }
            return
        }
        guard self.theme != theme || customAccentHex != nil else { return }
        self.theme = theme
        customAccentHex = nil
        customAccentBrightness = 1.0
        defaults.set(theme.rawValue, forKey: storageKey)
        defaults.removeObject(forKey: customColorKey)
        defaults.set(1.0, forKey: customBrightnessKey)
    }

    func setCustomAccent(_ color: Color) {
        guard let hex = UIColor(color).rgbHex else { return }
        customAccentHex = hex
        theme = .custom
        customAccentBrightness = 1.0
        defaults.set(NIMETheme.custom.rawValue, forKey: storageKey)
        defaults.set(hex, forKey: customColorKey)
        defaults.set(1.0, forKey: customBrightnessKey)
    }

    func setCustomAccentBrightness(_ brightness: Double) {
        let bounded = min(max(brightness, 0.12), 1.0)
        guard customAccentBrightness != bounded else { return }
        customAccentBrightness = bounded
        defaults.set(bounded, forKey: customBrightnessKey)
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
    let theme: NIMETheme
    let accent: Color
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @AppStorage("backgroundWaveIntensity") private var waveIntensity = 0.82

    private var backgroundColors: [Color] {
        guard theme == .custom else { return colorScheme == .dark ? theme.darkBackground : theme.lightBackground }
        var hue: CGFloat = 0
        var saturation: CGFloat = 0
        var brightness: CGFloat = 0
        var alpha: CGFloat = 1
        UIColor(accent).getHue(&hue, saturation: &saturation, brightness: &brightness, alpha: &alpha)
        let chroma = min(max(saturation, 0.24), 0.78)
        let levels: [CGFloat] = colorScheme == .dark ? [0.12, 0.23, 0.16] : [0.96, 0.84, 0.98]
        let saturations: [CGFloat] = colorScheme == .dark ? [chroma * 0.72, chroma, chroma * 0.82] : [chroma * 0.20, chroma * 0.42, chroma * 0.14]
        return zip(levels, saturations).map { pair in
            Color(uiColor: UIColor(hue: hue, saturation: pair.1, brightness: pair.0, alpha: 1))
        }
    }

    var body: some View {
        GeometryReader { proxy in
            let size = proxy.size
            let glow = max(size.width * 1.35, 420)
            ZStack {
                LinearGradient(
                    colors: backgroundColors,
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
                Circle()
                    .fill(RadialGradient(colors: [accent.opacity(0.42), .clear], center: .center, startRadius: 0, endRadius: glow * 0.52))
                    .frame(width: glow, height: glow)
                    .position(x: size.width * 0.88, y: size.height * 0.22)
                Circle()
                    .fill(RadialGradient(colors: [(theme == .custom ? accent : theme.backgroundHighlights[1]).opacity(0.32), .clear], center: .center, startRadius: 0, endRadius: glow * 0.48))
                    .frame(width: glow * 0.9, height: glow * 0.9)
                    .position(x: size.width * 0.10, y: size.height * 0.78)
                ThemeLiquidWaves(theme: theme, accent: accent, intensity: waveIntensity)
                    .frame(width: size.width, height: size.height)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            }
            .frame(width: size.width, height: size.height)
                .animation(reduceMotion ? nil : .easeInOut(duration: 0.22), value: theme)
                .animation(reduceMotion ? nil : .easeInOut(duration: 0.18), value: accent)
                .animation(reduceMotion ? nil : .easeInOut(duration: 0.18), value: waveIntensity)
        }
        .ignoresSafeArea()
        .accessibilityHidden(true)
    }
}

/// Broad, curved ribbons mimic a liquid wallpaper; their palette follows the selected theme.
private struct ThemeLiquidWaves: View {
    let theme: NIMETheme
    let accent: Color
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

            stroke(upper, in: &context, size: size, tint: accent, width: size.width * 0.30, highlight: theme.secondary, intensity: intensity)
            stroke(crossing, in: &context, size: size, tint: theme.secondary, width: size.width * 0.25, highlight: .white, intensity: intensity)
            stroke(center, in: &context, size: size, tint: accent, width: size.width * 0.36, highlight: theme.secondary, intensity: intensity)
            stroke(lower, in: &context, size: size, tint: theme.secondary, width: size.width * 0.28, highlight: .white, intensity: intensity)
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
