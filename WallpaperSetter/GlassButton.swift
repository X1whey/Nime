import SwiftUI

/// Uses Apple's native glass button styles where available and standard SwiftUI button styles elsewhere.
struct GlassButton<Label: View>: View {
    let prominent: Bool
    let transparent: Bool
    let action: () -> Void
    let label: Label

    init(prominent: Bool = false, transparent: Bool = false, action: @escaping () -> Void, @ViewBuilder label: () -> Label) {
        self.prominent = prominent
        self.transparent = transparent
        self.action = action
        self.label = label()
    }

    @ViewBuilder
    var body: some View {
        if transparent {
            Button(action: action, label: { label })
                .buttonStyle(.plain)
        } else if #available(iOS 26.0, *) {
            if prominent {
                Button(action: action, label: { label })
                    .buttonStyle(.glassProminent)
            } else {
                Button(action: action, label: { label })
                    .buttonStyle(.glass)
            }
        } else if prominent {
            Button(action: action, label: { label })
                .buttonStyle(.borderedProminent)
                .buttonBorderShape(.capsule)
        } else {
            Button(action: action, label: { label })
                .buttonStyle(.bordered)
                .buttonBorderShape(.capsule)
        }
    }
}
