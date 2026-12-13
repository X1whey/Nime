import SwiftUI

/// Floating glass app bar; the colored status lozenge stays interactive and readable.
struct GlassNavigation: View {
    let title: String
    let subtitle: String
    let isBusy: Bool
    var tint: Color = .accentColor
    @Environment(\.colorScheme) private var colorScheme

    private let shape = Capsule()

    var body: some View {
        HStack(spacing: 11) {
            Image("Mascot")
                .resizable()
                .scaledToFill()
                .frame(width: 42, height: 42)
                .clipShape(RoundedRectangle(cornerRadius: 15, style: .continuous))
                .overlay {
                    RoundedRectangle(cornerRadius: 15, style: .continuous)
                        .strokeBorder(.white.opacity(0.44), lineWidth: 0.8)
                }
                .shadow(color: tint.opacity(0.2), radius: 10, y: 4)

            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.system(size: 14, weight: .bold, design: .rounded))
                    .tracking(1.1)
                    .foregroundStyle(.primary)
                Text(subtitle)
                    .font(.system(size: 11, weight: .medium, design: .rounded))
                    .foregroundStyle(.secondary)
            }

            Spacer(minLength: 8)

            HStack(spacing: 6) {
                Circle()
                    .fill(isBusy ? Color.orange : Color.green)
                    .frame(width: 7, height: 7)
                    .shadow(color: (isBusy ? Color.orange : Color.green).opacity(0.75), radius: 5)
                Text(isBusy ? "В РАБОТЕ" : "ГОТОВО")
                    .font(.system(size: 9, weight: .bold, design: .rounded))
                    .tracking(0.4)
                    .foregroundStyle(.primary)
            }
            .padding(.horizontal, 11)
            .padding(.vertical, 8)
            .adaptiveTintedGlass(isBusy ? .orange : tint, in: Capsule())
            .animation(.spring(response: 0.3, dampingFraction: 0.8), value: isBusy)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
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
                        .white.opacity(colorScheme == .dark ? 0.38 : 0.72),
                        .white.opacity(colorScheme == .dark ? 0.08 : 0.24)
                    ],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                ),
                lineWidth: 0.8
            )
            .allowsHitTesting(false)
        }
        .shadow(color: tint.opacity(colorScheme == .dark ? 0.12 : 0.07), radius: 18, y: 8)
    }
}
