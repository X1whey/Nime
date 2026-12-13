import SwiftUI
import UIKit

/// Groups nearby native glass views so the system can composite them as one glass surface cluster.
struct AdaptiveGlassContainer<Content: View>: View {
    let spacing: CGFloat
    let content: Content

    init(spacing: CGFloat = 18, @ViewBuilder content: () -> Content) {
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

/// Adaptive glass panel used consistently throughout the app.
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
            .background {
                if #available(iOS 26.0, *) {
                    shape.fill(.clear).glassEffect(.regular, in: shape)
                } else {
                    shape.fill(.ultraThinMaterial)
                }
            }
            .overlay {
                shape.strokeBorder(
                    LinearGradient(
                        colors: [
                            .white.opacity(colorScheme == .dark ? 0.34 : 0.68),
                            .white.opacity(colorScheme == .dark ? 0.07 : 0.25),
                            Color.primary.opacity(colorScheme == .dark ? 0.12 : 0.07)
                        ],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    ),
                    lineWidth: 0.8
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

/// Color-rich ambient backdrop gives native glass real scene content to refract.
struct LiquidScreenBackdrop: View {
    let accent: Color
    let secondary: Color
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        GeometryReader { proxy in
            let size = proxy.size
            ZStack {
                Color(uiColor: .systemGroupedBackground)
                LinearGradient(
                    colors: colorScheme == .dark
                        ? [Color(red: 0.025, green: 0.04, blue: 0.09), Color(red: 0.07, green: 0.08, blue: 0.15)]
                        : [Color(red: 0.91, green: 0.95, blue: 1.0), Color(red: 0.97, green: 0.94, blue: 0.98)],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
                Ellipse()
                    .fill(RadialGradient(
                        colors: [accent.opacity(colorScheme == .dark ? 0.62 : 0.38), .clear],
                        center: .center,
                        startRadius: 8,
                        endRadius: max(size.width * 0.62, 220)
                    ))
                    .frame(width: size.width * 1.1, height: size.height * 0.48)
                    .blur(radius: 30)
                    .rotationEffect(.degrees(-24))
                    .offset(x: size.width * 0.34, y: -size.height * 0.27)
                Ellipse()
                    .fill(RadialGradient(
                        colors: [secondary.opacity(colorScheme == .dark ? 0.48 : 0.58), .clear],
                        center: .center,
                        startRadius: 4,
                        endRadius: max(size.width * 0.58, 200)
                    ))
                    .frame(width: size.width * 0.95, height: size.height * 0.52)
                    .blur(radius: 36)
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
    /// Native Liquid Glass on iOS 26+, with a material fallback on iOS 15–25.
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
            self.glassEffect(.regular.tint(tint.opacity(0.28)).interactive(), in: shape)
        } else {
            self.background(tint.opacity(0.16), in: shape)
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
