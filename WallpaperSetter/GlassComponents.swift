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

/// Rich, restrained color fields give the floating system glass real content to refract.
struct LiquidScreenBackdrop: View {
    let accent: Color
    let secondary: Color
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        GeometryReader { proxy in
            let size = proxy.size
            ZStack {
                LinearGradient(
                    colors: colorScheme == .dark
                        ? [Color(red: 0.025, green: 0.04, blue: 0.09), Color(red: 0.07, green: 0.08, blue: 0.15)]
                        : [Color(red: 0.91, green: 0.95, blue: 1.0), Color(red: 0.97, green: 0.94, blue: 0.98)],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
                Ellipse()
                    .fill(RadialGradient(
                        colors: [accent.opacity(colorScheme == .dark ? 0.48 : 0.28), .clear],
                        center: .center,
                        startRadius: 8,
                        endRadius: max(size.width * 0.62, 220)
                    ))
                    .frame(width: size.width * 1.1, height: size.height * 0.48)
                    .blur(radius: 34)
                    .rotationEffect(.degrees(-24))
                    .offset(x: size.width * 0.34, y: -size.height * 0.27)
                Ellipse()
                    .fill(RadialGradient(
                        colors: [secondary.opacity(colorScheme == .dark ? 0.36 : 0.42), .clear],
                        center: .center,
                        startRadius: 4,
                        endRadius: max(size.width * 0.58, 200)
                    ))
                    .frame(width: size.width * 0.95, height: size.height * 0.52)
                    .blur(radius: 40)
                    .rotationEffect(.degrees(18))
                    .offset(x: -size.width * 0.32, y: size.height * 0.24)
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
