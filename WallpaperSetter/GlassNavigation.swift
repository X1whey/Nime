import SwiftUI

/// Compact app identity/status header kept separate from screen content.
struct GlassNavigation: View {
    let title: String
    let subtitle: String
    let isBusy: Bool
    var tint: Color = .accentColor

    var body: some View {
        HStack(spacing: 11) {
            Image("Mascot")
                .resizable()
                .scaledToFill()
                .frame(width: 40, height: 40)
                .clipShape(RoundedRectangle(cornerRadius: 13, style: .continuous))
                .overlay {
                    RoundedRectangle(cornerRadius: 13, style: .continuous)
                        .strokeBorder(.white.opacity(0.18), lineWidth: 0.6)
                }

            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.system(size: 14, weight: .bold))
                    .tracking(1.1)
                    .foregroundStyle(.primary)
                Text(subtitle)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Spacer()

            HStack(spacing: 6) {
                Circle()
                    .fill(isBusy ? Color.orange : Color.green)
                    .frame(width: 7, height: 7)
                Text(isBusy ? "В РАБОТЕ" : "ГОТОВО")
                    .font(.system(size: 9, weight: .semibold, design: .rounded))
                    .tracking(0.4)
                    .foregroundStyle(isBusy ? .primary : .secondary)
            }
            .padding(.horizontal, 11)
            .padding(.vertical, 8)
            .adaptiveTintedGlass(isBusy ? .orange : tint, in: Capsule())
            .animation(.spring(response: 0.3, dampingFraction: 0.8), value: isBusy)
        }
        .padding(.vertical, 8)
    }
}
