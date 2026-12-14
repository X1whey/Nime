import SwiftUI

/// Public SwiftUI press feedback: grow slightly while held, then spring back on release.
struct NIMEPressScaleButtonStyle: ButtonStyle {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(!reduceMotion && configuration.isPressed ? 1.03 : 1)
            .animation(reduceMotion ? nil : .spring(response: 0.32, dampingFraction: 0.78), value: configuration.isPressed)
    }
}

/// Keeps Apple's native glass surface while providing the requested SwiftUI press-scale animation.
struct GlassButton<Label: View>: View {
    let prominent: Bool
    let action: () -> Void
    let label: Label
    @EnvironmentObject private var themeManager: ThemeManager

    init(prominent: Bool = false, action: @escaping () -> Void, @ViewBuilder label: () -> Label) {
        self.prominent = prominent
        self.action = action
        self.label = label()
    }

    var body: some View {
        Button(action: action) {
            label
                .background {
                    if #available(iOS 26.0, *) {
                        Capsule()
                            .fill(.clear)
                            .glassEffect(
                                .regular.tint(prominent ? themeManager.accentColor : .clear).interactive(),
                                in: Capsule()
                            )
                    } else if prominent {
                        Capsule()
                            .fill(themeManager.accentColor.opacity(0.16))
                            .background(.ultraThinMaterial, in: Capsule())
                    } else {
                        Capsule().fill(.ultraThinMaterial)
                    }
                }
        }
        .buttonStyle(NIMEPressScaleButtonStyle())
    }
}
