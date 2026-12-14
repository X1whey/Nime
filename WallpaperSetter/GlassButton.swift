import SwiftUI

/// Reusable action button with a shared, user-tunable press animation on every supported iOS version.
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
        Button(action: action, label: { label })
            .buttonStyle(GlassButtonStyle())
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
                        .fill(themeManager.accentColor.opacity(0.78))
                        .background(.ultraThinMaterial, in: Capsule())
                } else {
                    Capsule().fill(.ultraThinMaterial)
                }
            }
    }
}
