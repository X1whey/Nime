import SwiftUI

/// Persisted visual themes. The legacy `accentPalette` key and existing raw values remain stable.
enum NIMETheme: String, CaseIterable, Identifiable, Hashable {
    case ice = "Лёд"
    case sunset = "Закат"
    case lavender = "Лаванда"
    case graphite = "Графит"

    var id: String { rawValue }

    var color: Color {
        switch self {
        case .ice: return Color(red: 0.28, green: 0.59, blue: 0.95)
        case .sunset: return Color(red: 0.98, green: 0.48, blue: 0.27)
        case .lavender: return Color(red: 0.68, green: 0.43, blue: 0.95)
        case .graphite: return Color(red: 0.63, green: 0.69, blue: 0.79)
        }
    }

    var secondary: Color {
        switch self {
        case .ice: return Color(red: 0.78, green: 0.89, blue: 1.0)
        case .sunset: return Color(red: 1.0, green: 0.79, blue: 0.65)
        case .lavender: return Color(red: 0.89, green: 0.79, blue: 1.0)
        case .graphite: return Color(red: 0.83, green: 0.87, blue: 0.94)
        }
    }

    var darkBackground: [Color] {
        switch self {
        case .ice: return [Color(red: 0.08, green: 0.16, blue: 0.30), Color(red: 0.16, green: 0.34, blue: 0.56), Color(red: 0.10, green: 0.19, blue: 0.35)]
        case .sunset: return [Color(red: 0.25, green: 0.13, blue: 0.17), Color(red: 0.49, green: 0.25, blue: 0.22), Color(red: 0.27, green: 0.16, blue: 0.23)]
        case .lavender: return [Color(red: 0.17, green: 0.12, blue: 0.30), Color(red: 0.37, green: 0.22, blue: 0.57), Color(red: 0.19, green: 0.18, blue: 0.37)]
        case .graphite: return [Color(red: 0.14, green: 0.17, blue: 0.23), Color(red: 0.34, green: 0.39, blue: 0.49), Color(red: 0.16, green: 0.19, blue: 0.27)]
        }
    }

    var lightBackground: [Color] {
        switch self {
        case .ice: return [Color(red: 0.72, green: 0.84, blue: 0.98), Color(red: 0.52, green: 0.70, blue: 0.93), Color(red: 0.82, green: 0.89, blue: 0.99)]
        case .sunset: return [Color(red: 1.0, green: 0.82, blue: 0.72), Color(red: 0.98, green: 0.62, blue: 0.47), Color(red: 1.0, green: 0.87, blue: 0.79)]
        case .lavender: return [Color(red: 0.85, green: 0.77, blue: 0.99), Color(red: 0.70, green: 0.55, blue: 0.92), Color(red: 0.89, green: 0.82, blue: 0.99)]
        case .graphite: return [Color(red: 0.80, green: 0.83, blue: 0.89), Color(red: 0.65, green: 0.70, blue: 0.79), Color(red: 0.87, green: 0.89, blue: 0.94)]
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

/// Owns the active theme and keeps the existing preference key compatible with prior installs.
@MainActor
final class ThemeManager: ObservableObject {
    @Published private(set) var theme: NIMETheme
    private let storageKey = "accentPalette"
    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        theme = defaults.string(forKey: storageKey).flatMap(NIMETheme.init(rawValue:)) ?? .ice
    }

    func select(_ theme: NIMETheme) {
        guard self.theme != theme else { return }
        self.theme = theme
        defaults.set(theme.rawValue, forKey: storageKey)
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
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        GeometryReader { proxy in
            let size = proxy.size
            let glow = max(size.width * 1.35, 420)
            ZStack {
                LinearGradient(
                    colors: colorScheme == .dark ? theme.darkBackground : theme.lightBackground,
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
                Circle()
                    .fill(RadialGradient(colors: [theme.backgroundHighlights[0], .clear], center: .center, startRadius: 0, endRadius: glow * 0.52))
                    .frame(width: glow, height: glow)
                    .position(x: size.width * 0.88, y: size.height * 0.22)
                Circle()
                    .fill(RadialGradient(colors: [theme.backgroundHighlights[1], .clear], center: .center, startRadius: 0, endRadius: glow * 0.48))
                    .frame(width: glow * 0.9, height: glow * 0.9)
                    .position(x: size.width * 0.10, y: size.height * 0.78)
                ThemeLightRays(theme: theme)
                    .frame(width: size.width, height: size.height)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            }
            .frame(width: size.width, height: size.height)
        }
        .ignoresSafeArea()
        .accessibilityHidden(true)
    }
}

/// A few static, softly blurred diagonal rays add depth without a permanent animation loop.
private struct ThemeLightRays: View {
    let theme: NIMETheme

    var body: some View {
        Canvas { context, size in
            guard size.width > 0, size.height > 0 else { return }

            let rayCount = 4
            for index in 0..<rayCount {
                let step = CGFloat(index)
                let start = CGPoint(x: size.width * (-0.18 + step * 0.34), y: -size.height * 0.08)
                let end = CGPoint(x: size.width * (0.34 + step * 0.25), y: size.height * 1.08)

                var ray = Path()
                ray.move(to: start)
                ray.addCurve(
                    to: end,
                    control1: CGPoint(x: size.width * (0.56 + step * 0.12), y: size.height * 0.28),
                    control2: CGPoint(x: size.width * (-0.04 + step * 0.31), y: size.height * 0.72)
                )

                var glow = context
                glow.addFilter(.blur(radius: max(size.width * 0.055, 14)))
                glow.stroke(
                    ray,
                    with: .color(theme.color.opacity(0.12)),
                    style: StrokeStyle(lineWidth: size.width * 0.19, lineCap: .round)
                )

                let beam = Gradient(colors: [
                    .clear,
                    theme.secondary.opacity(0.07),
                    .white.opacity(0.16),
                    theme.color.opacity(0.08),
                    .clear
                ])
                context.stroke(
                    ray,
                    with: .linearGradient(beam, startPoint: start, endPoint: end),
                    style: StrokeStyle(lineWidth: max(size.width * 0.012, 2), lineCap: .round)
                )
            }
        }
        .blendMode(.screen)
    }
}
