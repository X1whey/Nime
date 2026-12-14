import SwiftUI

/// Small reusable action that uses system glass button styles when available.
struct GlassButton<Label: View>: View {
    let prominent: Bool
    let action: () -> Void
    let label: Label
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @AppStorage("animationSmoothness") private var animationSmoothness = 0.72

    init(prominent: Bool = false, action: @escaping () -> Void, @ViewBuilder label: () -> Label) {
        self.prominent = prominent
        self.action = action
        self.label = label()
    }

    var body: some View {
        if #available(iOS 26.0, *) {
            if prominent {
                Button(action: action, label: { label })
                    .buttonStyle(.glassProminent)
                    .transaction { $0.animation = NIMEAnimation.spring(smoothness: animationSmoothness, reduceMotion: reduceMotion) }
            } else {
                Button(action: action, label: { label })
                    .buttonStyle(.glass)
                    .transaction { $0.animation = NIMEAnimation.spring(smoothness: animationSmoothness, reduceMotion: reduceMotion) }
            }
        } else {
            Button(action: action, label: { label })
                .buttonStyle(GlassButtonStyle())
                .background(.ultraThinMaterial, in: Capsule())
        }
    }
}
