import SwiftUI
import UIKit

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

/// Content cards use standard materials, reserving Liquid Glass for navigation and controls.
struct GlassCard<Content: View>: View {
    var cornerRadius: CGFloat = 24
    var inset: CGFloat = 16
    let content: Content
    @Environment(\.colorScheme) private var colorScheme

    init(cornerRadius: CGFloat = 24, inset: CGFloat = 16, @ViewBuilder content: () -> Content) {
        self.cornerRadius = cornerRadius
        self.inset = inset
        self.content = content()
    }

    private var shape: RoundedRectangle {
        RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
    }

    var body: some View {
        content
            .padding(inset)
            .background(.regularMaterial, in: shape)
            .overlay {
                shape.strokeBorder(
                    Color.primary.opacity(colorScheme == .dark ? 0.11 : 0.07),
                    lineWidth: 0.75
                )
                .allowsHitTesting(false)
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
        HStack(spacing: 12) {
            Image(systemName: icon)
                .font(.system(size: 16, weight: .medium))
                .foregroundStyle(tint)
                .frame(width: 24)
            VStack(alignment: .leading, spacing: 3) {
                Text(title)
                    .font(.system(size: 15, weight: .medium))
                    .foregroundStyle(.primary)
                Text(subtitle)
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 6)
            Toggle(title, isOn: $isOn)
                .labelsHidden()
                .tint(tint)
        }
        .frame(minHeight: 54)
        .contentShape(Rectangle())
    }
}

/// Theme-specific, low-cost gradients provide visible depth behind native system glass.
struct LiquidScreenBackdrop: View {
    let palette: AccentPalette
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        GeometryReader { proxy in
            let size = proxy.size
            let glowSize = max(size.width * 1.45, 420)

            ZStack {
                LinearGradient(
                    colors: colorScheme == .dark ? palette.darkBackground : palette.lightBackground,
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )

                Circle()
                    .fill(
                        RadialGradient(
                            colors: [palette.color.opacity(colorScheme == .dark ? 0.48 : 0.28), .clear],
                            center: .center,
                            startRadius: 0,
                            endRadius: glowSize * 0.52
                        )
                    )
                    .frame(width: glowSize, height: glowSize)
                    .position(x: size.width * 0.92, y: size.height * 0.22)

                Circle()
                    .fill(
                        RadialGradient(
                            colors: [palette.secondary.opacity(colorScheme == .dark ? 0.30 : 0.34), .clear],
                            center: .center,
                            startRadius: 0,
                            endRadius: glowSize * 0.46
                        )
                    )
                    .frame(width: glowSize * 0.92, height: glowSize * 0.92)
                    .position(x: size.width * 0.08, y: size.height * 0.82)
            }
            .frame(width: size.width, height: size.height)
        }
        .ignoresSafeArea()
        .accessibilityHidden(true)
    }
}

extension View {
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
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
            .opacity(configuration.isPressed ? 0.86 : 1)
            .animation(.spring(response: 0.24, dampingFraction: 0.78), value: configuration.isPressed)
    }
}
