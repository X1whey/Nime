import SwiftUI
import UIKit

/// Adaptive Liquid Glass surface for grouped content. Older iOS versions use the native material fallback.
struct GlassCard<Content: View>: View {
    var cornerRadius: CGFloat = 20
    var inset: CGFloat = 16
    let content: Content
    @Environment(\.colorScheme) private var colorScheme

    init(cornerRadius: CGFloat = 20, inset: CGFloat = 16, @ViewBuilder content: () -> Content) {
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
                    Color.primary.opacity(colorScheme == .dark ? 0.13 : 0.08),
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
                .font(.system(size: 16, weight: .regular))
                .foregroundColor(tint)
                .frame(width: 24)
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.system(size: 15)).foregroundColor(.primary)
                Text(subtitle).font(.system(size: 12)).foregroundColor(.secondary)
            }
            Spacer(minLength: 6)
            Toggle(title, isOn: $isOn).labelsHidden().tint(tint)
        }
        .frame(minHeight: 54)
        .contentShape(Rectangle())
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
            self.glassEffect(.clear.interactive(), in: shape)
        } else {
            self.background(.ultraThinMaterial, in: shape)
        }
    }
}

struct GlassButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.98 : 1)
            .opacity(configuration.isPressed ? 0.84 : 1)
            .animation(.easeOut(duration: 0.14), value: configuration.isPressed)
    }
}
