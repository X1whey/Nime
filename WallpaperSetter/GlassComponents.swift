import SwiftUI
import UIKit

/// Shared view helpers for adaptive Liquid Glass with an iOS 15-compatible fallback.
struct GlassCard<Content: View>: View {
    var cornerRadius: CGFloat = 18
    var inset: CGFloat = 16
    let content: Content

    init(cornerRadius: CGFloat = 18, inset: CGFloat = 16, @ViewBuilder content: () -> Content) {
        self.cornerRadius = cornerRadius
        self.inset = inset
        self.content = content()
    }

    var body: some View {
        content
            .padding(inset)
            .background {
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .fill(Color(uiColor: .secondarySystemGroupedBackground))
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
    /// Applies Apple's native material on iOS 26+, with a material fallback on older systems.
    @ViewBuilder
    func adaptiveGlass<S: Shape>(in shape: S = Capsule()) -> some View {
        if #available(iOS 26.0, *) {
            self.glassEffect(.regular, in: shape)
        } else {
            self.background(.ultraThinMaterial, in: shape)
        }
    }

    @ViewBuilder
    func adaptiveInteractiveGlass<S: Shape>(in shape: S = Capsule(), tint: Color? = nil) -> some View {
        if #available(iOS 26.0, *) {
            if let tint {
                self.glassEffect(.clear.tint(tint).interactive(), in: shape)
            } else {
                self.glassEffect(.clear.interactive(), in: shape)
            }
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
