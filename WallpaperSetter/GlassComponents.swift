import SwiftUI
import UIKit

/// Adaptive Liquid Glass surface for grouped content. Older iOS versions use the native material fallback.
struct GlassCard<Content: View>: View {
    var cornerRadius: CGFloat = 22
    var inset: CGFloat = 16
    let content: Content
    @Environment(\.colorScheme) private var colorScheme

    init(cornerRadius: CGFloat = 22, inset: CGFloat = 16, @ViewBuilder content: () -> Content) {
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
                    shape
                        .fill(.clear)
                        .glassEffect(.regular, in: shape)
                } else {
                    shape
                        .fill(.ultraThinMaterial)
                        .overlay {
                            shape.strokeBorder(
                                Color.primary.opacity(colorScheme == .dark ? 0.13 : 0.08),
                                lineWidth: 0.75
                            )
                        }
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

/// Soft ambient backdrop so Liquid Glass refraction and depth read clearly.
struct LiquidScreenBackdrop: View {
    let accent: Color
    let secondary: Color
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        ZStack {
            Color(uiColor: .systemGroupedBackground)

            RadialGradient(
                colors: [
                    accent.opacity(colorScheme == .dark ? 0.24 : 0.14),
                    .clear
                ],
                center: .topTrailing,
                startRadius: 20,
                endRadius: 340
            )

            RadialGradient(
                colors: [
                    secondary.opacity(colorScheme == .dark ? 0.14 : 0.18),
                    .clear
                ],
                center: .bottomLeading,
                startRadius: 30,
                endRadius: 380
            )
        }
        .ignoresSafeArea()
    }
}

extension View {
    /// Liquid Glass on iOS 26+, with a system material fallback on iOS 15–25.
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
            self
                .background(tint.opacity(0.16), in: shape)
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
