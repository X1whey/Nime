import SwiftUI
import UIKit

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

enum CardSurface {
    case quiet
    case standard
    case featured

    var material: Material {
        switch self {
        case .quiet: return .ultraThin
        case .standard: return .thin
        case .featured: return .regular
        }
    }
}

/// Restrained system-material surfaces; only selected controls use Liquid Glass.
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
        if #available(iOS 26.0, *) {
            content
                .padding(inset)
                .glassEffect(.regular, in: shape)
        } else {
            content
                .padding(inset)
                .background(surface.material, in: shape)
                .overlay {
                    shape.fill(themeManager.theme.cardSurface.opacity(colorScheme == .dark ? 0.10 : 0.07))
                        .allowsHitTesting(false)
                }
                .overlay {
                    shape.strokeBorder(
                        themeManager.theme.glassBorder.opacity(colorScheme == .dark ? 0.52 : 0.72),
                        lineWidth: 0.65
                    )
                    .allowsHitTesting(false)
                }
        }
    }
}

/// A standalone theme control with one native Button gesture and an explicit capsule hit target.
struct ThemeOptionButton: View {
    let theme: NIMETheme
    let isSelected: Bool
    let action: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var shape: Capsule { Capsule() }

    private var button: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Circle()
                    .fill(theme.color)
                    .frame(width: 12, height: 12)
                    .accessibilityHidden(true)
                Text(theme.rawValue)
                    .nimeFont(size: 12, weight: .semibold, design: .rounded)
                    .lineLimit(1)
                    .minimumScaleFactor(0.78)
                Spacer(minLength: 0)
                if isSelected {
                    Image(systemName: "checkmark")
                        .font(.system(size: 11, weight: .bold))
                        .accessibilityHidden(true)
                }
            }
            .foregroundStyle(.primary)
            .padding(.horizontal, 12)
            .frame(maxWidth: .infinity, minHeight: 48, alignment: .leading)
            .background(isSelected ? theme.color.opacity(0.18) : .clear, in: shape)
            .contentShape(shape)
        }
        .accessibilityIdentifier("theme-\(theme.id)")
        .accessibilityValue(isSelected ? "Выбрана" : "Не выбрана")
        .accessibilityAddTraits(isSelected ? .isSelected : [])
        .accessibilityHint(isSelected ? "Активная тема" : "Выбрать тему")
        .animation(reduceMotion ? nil : .spring(response: 0.32, dampingFraction: 0.82), value: isSelected)
    }

    @ViewBuilder
    var body: some View {
        if #available(iOS 26.0, *) {
            button
                .buttonStyle(.glass)
                .tint(isSelected ? theme.color : Color.gray.opacity(0.30))
        } else {
            button
                .buttonStyle(.plain)
                .background(.ultraThinMaterial, in: shape)
                .overlay {
                    shape.strokeBorder(isSelected ? theme.color.opacity(0.75) : .white.opacity(0.16), lineWidth: 1)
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
                Text(subtitle)
                    .nimeFont(size: 12)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            Toggle(title, isOn: $isOn)
                .labelsHidden()
                .tint(tint)
                .fixedSize()
        }
        .padding(.vertical, 12)
        .frame(minHeight: 70, alignment: .leading)
        .contentShape(Rectangle())
    }
}

extension View {
    /// Removes only SwiftUI's implicit scroll-content fill, allowing the root theme layer to show through.
    @ViewBuilder
    func nimeTransparentScrollSurface() -> some View {
        if #available(iOS 16.0, *) {
            self.scrollContentBackground(.hidden)
        } else {
            self
        }
    }

    /// Native Liquid Glass on iOS 26+, with a system material fallback on iOS 15–25.
    @ViewBuilder
    func adaptiveGlass<S: Shape>(in shape: S = Capsule()) -> some View {
        if #available(iOS 26.0, *) {
            self.glassEffect(.regular, in: shape)
        } else {
            self.background(.ultraThinMaterial, in: shape)
        }
    }

    @ViewBuilder
    func adaptiveInteractiveGlass<S: Shape>(in shape: S = Capsule()) -> some View {
        if #available(iOS 26.0, *) {
            self.glassEffect(.regular.interactive(), in: shape)
        } else {
            self.background(.ultraThinMaterial, in: shape)
        }
    }

    @ViewBuilder
    func adaptiveTintedGlass<S: Shape>(_ tint: Color, in shape: S = Capsule()) -> some View {
        if #available(iOS 26.0, *) {
            self.glassEffect(.regular.tint(tint.opacity(0.22)).interactive(), in: shape)
        } else {
            self.background(tint.opacity(0.14), in: shape)
                .background(.ultraThinMaterial, in: shape)
        }
    }

}

struct GlassButtonStyle: ButtonStyle {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(!reduceMotion && configuration.isPressed ? 0.97 : 1)
            .opacity(configuration.isPressed ? 0.86 : 1)
            .animation(reduceMotion ? nil : .spring(response: 0.24, dampingFraction: 0.78), value: configuration.isPressed)
    }
}
