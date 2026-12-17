import SwiftUI
import UIKit

/// Shared Apple SwiftUI animations, respecting the system Reduce Motion preference.
enum NIMEAnimation {
    static func spring(reduceMotion: Bool) -> Animation? {
        reduceMotion ? nil : .spring(response: 0.38, dampingFraction: 0.86)
    }

    static func ease(reduceMotion: Bool, baseDuration: Double = 0.24) -> Animation? {
        guard !reduceMotion else { return nil }
        if #available(iOS 17.0, *) { return .smooth(duration: baseDuration) }
        return .easeInOut(duration: baseDuration)
    }

    static func navigation(reduceMotion: Bool) -> Animation? {
        reduceMotion ? nil : .spring(response: 0.42, dampingFraction: 0.86)
    }

    static func navigation(reduceMotion: Bool, initialVelocity: CGFloat) -> Animation? {
        guard !reduceMotion else { return nil }
        let normalized = Double(max(-8.0, min(8.0, initialVelocity / 1000.0)))
        return .interpolatingSpring(mass: 1.0, stiffness: 280.0, damping: 28.0, initialVelocity: normalized)
    }

    static func tab(reduceMotion: Bool) -> Animation? {
        guard !reduceMotion else { return nil }
        if #available(iOS 17.0, *) { return .snappy(duration: 0.28, extraBounce: 0.04) }
        return .easeInOut(duration: 0.26)
    }

    static func press(reduceMotion: Bool) -> Animation? {
        reduceMotion ? nil : .spring(response: 0.24, dampingFraction: 0.72)
    }
}

/// Subtle native SwiftUI press feedback for plain custom buttons.
struct NIMEPressButtonStyle: ButtonStyle {
    var scale: CGFloat = 0.96
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed && !reduceMotion ? scale : 1)
            .opacity(configuration.isPressed ? 0.88 : 1)
            .animation(NIMEAnimation.press(reduceMotion: reduceMotion), value: configuration.isPressed)
    }
}

private struct NIMEScaledFont: ViewModifier {
    @ScaledMetric private var scaledSize: CGFloat
    let weight: Font.Weight
    let design: Font.Design

    init(size: CGFloat, weight: Font.Weight, design: Font.Design) {
        _scaledSize = ScaledMetric(wrappedValue: size, relativeTo: .body)
        self.weight = weight
        self.design = design
    }

    func body(content: Content) -> some View {
        content.font(.system(size: scaledSize, weight: weight, design: design))
    }
}

extension View {
    func nimeFont(
        size: CGFloat,
        weight: Font.Weight = .regular,
        design: Font.Design = .default
    ) -> some View {
        modifier(NIMEScaledFont(size: size, weight: weight, design: design))
    }
}

/// Groups neighboring custom glass controls on iOS 26; older systems keep their original hierarchy.
struct AdaptiveGlassContainer<Content: View>: View {
    let spacing: CGFloat
    let content: Content

    init(spacing: CGFloat = 12, @ViewBuilder content: () -> Content) {
        self.spacing = spacing
        self.content = content()
    }

    @ViewBuilder
    var body: some View {
        if #available(iOS 26.0, *) {
            GlassEffectContainer(spacing: spacing) {
                content
            }
        } else {
            content
        }
    }
}

/// Native SF Symbol activity animation when available; respects Reduce Motion and degrades cleanly on older iOS.
struct NIMEActivityRotation: ViewModifier {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let isActive: Bool

    @ViewBuilder
    func body(content: Content) -> some View {
        if #available(iOS 18.0, *) {
            content.symbolEffect(.rotate, options: .repeating, isActive: isActive && !reduceMotion)
        } else if #available(iOS 17.0, *) {
            content.symbolEffect(.pulse, options: .repeating, isActive: isActive && !reduceMotion)
        } else {
            content
        }
    }
}

enum CardSurface {
    case quiet
    case standard
    case featured

    var material: Material {
        switch self {
        case .quiet, .standard, .featured: return .ultraThin
        }
    }

    var themeTintOpacity: Double {
        switch self {
        case .quiet: return 0.04
        case .standard: return 0.06
        case .featured: return 0.10
        }
    }
}

/// Restrained system-material surfaces; only selected controls use Liquid Glass.
/// Настройки стекла (ключи совпадают с @AppStorage в интерфейсе).
enum GlassSettings {
    static func cardsEnabled() -> Bool { bool("glassCardsEnabled", true) }
    static func controlsEnabled() -> Bool { bool("glassControlsEnabled", true) }
    static func tintIntensity() -> Double { double("glassTintIntensity", 1.0) }
    static func reduceTransparency() -> Bool { UIAccessibility.isReduceTransparencyEnabled }

    private static func bool(_ key: String, _ defaultValue: Bool) -> Bool {
        UserDefaults.standard.object(forKey: key) as? Bool ?? defaultValue
    }

    private static func double(_ key: String, _ defaultValue: Double) -> Double {
        UserDefaults.standard.object(forKey: key) as? Double ?? defaultValue
    }
}

struct GlassCard<Content: View>: View {
    var cornerRadius: CGFloat = 24
    var inset: CGFloat = 16
    var surface: CardSurface = .standard
    let content: Content
    @Environment(\.colorScheme) private var colorScheme
    @EnvironmentObject private var themeManager: ThemeManager

    init(cornerRadius: CGFloat = 24, inset: CGFloat = 16, surface: CardSurface = .standard, @ViewBuilder content: () -> Content) {
        self.cornerRadius = cornerRadius
        self.inset = inset
        self.surface = surface
        self.content = content()
    }

    private var shape: RoundedRectangle {
        RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
    }

    @ViewBuilder
    var body: some View {
        if #available(iOS 26.0, *), GlassSettings.cardsEnabled(), !GlassSettings.reduceTransparency() {
            content
                .padding(inset)
                .glassEffect(
                    .clear.tint(themeManager.accentColor.opacity(
                        surface.themeTintOpacity * GlassSettings.tintIntensity()
                    )),
                    in: shape
                )
        } else {
            content
                .padding(inset)
                .background(surface.material, in: shape)
                .overlay {
                    shape.fill(themeManager.accentColor.opacity(colorScheme == .dark ? 0.045 : 0.03))
                        .allowsHitTesting(false)
                }
                .overlay {
                    shape.strokeBorder(
                        themeManager.accentColor.opacity(colorScheme == .dark ? 0.24 : 0.18),
                        lineWidth: 0.65
                    )
                    .allowsHitTesting(false)
                }
        }
    }
}

struct GlassToggleRow: View {
    let title: String
    let subtitle: String
    let icon: String
    @Binding var isOn: Bool
    let tint: Color
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        HStack(alignment: .center, spacing: 12) {
            Image(systemName: icon)
                .nimeFont(size: 16, weight: .medium)
                .foregroundStyle(tint)
                .frame(width: 24)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 4) {
                Text(title)
                    .nimeFont(size: 15, weight: .semibold)
                    .foregroundStyle(.primary)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityHidden(true)
                Text(subtitle)
                    .nimeFont(size: 12)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityHidden(true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            Toggle(title, isOn: $isOn)
                .labelsHidden()
                .tint(tint)
                .accessibilityHint(Text(subtitle))
                .fixedSize()
                .animation(NIMEAnimation.spring(reduceMotion: reduceMotion), value: isOn)
        }
        .padding(.vertical, 12)
        .frame(minHeight: 70, alignment: .leading)
        .contentShape(Rectangle())
    }
}

struct TransparentHostingSurfaceProbeView: UIViewRepresentable {
    func makeUIView(context: Context) -> UIView {
        let view = HostingSurfaceProbe()
        view.backgroundColor = .clear
        view.isOpaque = false
        view.isUserInteractionEnabled = false
        return view
    }

    func updateUIView(_ uiView: UIView, context: Context) {
        (uiView as? HostingSurfaceProbe)?.clearAncestorSurfaces()
    }
}

private final class HostingSurfaceProbe: UIView {
    override func didMoveToWindow() {
        super.didMoveToWindow()
        clearAncestorSurfaces()
    }

    func clearAncestorSurfaces() {
        var ancestor = superview
        while let view = ancestor, !(view is UIWindow) {
            view.backgroundColor = .clear
            view.isOpaque = false
            ancestor = view.superview
        }
    }
}

struct TransparentTabBarBackground: ViewModifier {
    @ViewBuilder
    func body(content: Content) -> some View {
        if #available(iOS 26.0, *) {
            // Keep the native Liquid Glass tab bar on iOS 26 and later.
            content
        } else if #available(iOS 16.0, *) {
            content.toolbarBackground(.hidden, for: .tabBar)
        } else {
            content
        }
    }
}

extension View {
    @ViewBuilder
    func nimeOpacityContentTransition() -> some View {
        if #available(iOS 16.0, *) {
            self.contentTransition(.opacity)
        } else {
            self
        }
    }

    @ViewBuilder
    func nimeSymbolContentTransition() -> some View {
        if #available(iOS 17.0, *) {
            self.contentTransition(.symbolEffect(.replace))
        } else if #available(iOS 16.0, *) {
            self.contentTransition(.opacity)
        } else {
            self
        }
    }

    /// Removes only SwiftUI's implicit scroll-content fill, allowing the root theme layer to show through.
    @ViewBuilder
    func nimeTransparentScrollSurface() -> some View {
        if #available(iOS 16.0, *) {
            self
                .scrollContentBackground(.hidden)
                // Tiny non-zero alpha keeps the full viewport in the hit-test tree while remaining visually transparent.
                .background(Color.black.opacity(0.001), ignoresSafeAreaEdges: .all)
                .contentShape(Rectangle())
        } else {
            self
                .background(Color.black.opacity(0.001), ignoresSafeAreaEdges: .all)
                .contentShape(Rectangle())
        }
    }

    /// Native Liquid Glass on iOS 26+, with a system material fallback on iOS 17–25.
    @ViewBuilder
    func adaptiveGlass<S: Shape>(in shape: S = Capsule()) -> some View {
        if #available(iOS 26.0, *), GlassSettings.controlsEnabled() && !GlassSettings.reduceTransparency() {
            self.glassEffect(.regular, in: shape)
        } else {
            self.background(.ultraThinMaterial, in: shape)
        }
    }

    @ViewBuilder
    func adaptiveInteractiveGlass<S: Shape>(in shape: S = Capsule()) -> some View {
        if #available(iOS 26.0, *), GlassSettings.controlsEnabled() && !GlassSettings.reduceTransparency() {
            self.glassEffect(.regular.interactive(), in: shape)
        } else {
            self.background(.ultraThinMaterial, in: shape)
        }
    }

    @ViewBuilder
    func adaptiveTintedGlass<S: Shape>(_ tint: Color, in shape: S = Capsule()) -> some View {
        if #available(iOS 26.0, *), GlassSettings.controlsEnabled() && !GlassSettings.reduceTransparency() {
            self.glassEffect(.regular.tint(tint.opacity(0.22)).interactive(), in: shape)
        } else {
            self.background(tint.opacity(0.14), in: shape)
                .background(.ultraThinMaterial, in: shape)
        }
    }

    /// Системное стекло для чипов/кружков-контролов (iOS 26+),
    /// фолбэк — тонкий системный материал.
    @ViewBuilder
    func glassChip<S: Shape>(in shape: S) -> some View {
        if #available(iOS 26.0, *), GlassSettings.controlsEnabled() && !GlassSettings.reduceTransparency() {
            self.glassEffect(.regular.tint(Color.primary.opacity(0.14)).interactive(), in: shape)
        } else {
            self.background(.ultraThinMaterial, in: shape)
        }
    }

}
