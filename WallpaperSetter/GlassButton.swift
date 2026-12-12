import SwiftUI

/// Small reusable action that uses system glass button styles when available.
struct GlassButton<Label: View>: View {
    let prominent: Bool
    let action: () -> Void
    let label: Label

    init(prominent: Bool = false, action: @escaping () -> Void, @ViewBuilder label: () -> Label) {
        self.prominent = prominent
        self.action = action
        self.label = label()
    }

    var body: some View {
        if #available(iOS 26.0, *) {
            if prominent {
                Button(action: action, label: { label }).buttonStyle(.glassProminent)
            } else {
                Button(action: action, label: { label }).buttonStyle(.glass)
            }
        } else {
            Button(action: action, label: { label })
                .buttonStyle(GlassButtonStyle())
                .background(.ultraThinMaterial, in: Capsule())
        }
    }
}
