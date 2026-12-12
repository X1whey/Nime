import SwiftUI

/// Compact app identity/status header kept separate from screen content.
struct GlassNavigation: View {
    let title: String
    let subtitle: String
    let isBusy: Bool

    var body: some View {
        HStack(spacing: 10) {
            Image("Mascot")
                .resizable()
                .scaledToFill()
                .frame(width: 38, height: 38)
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.system(size: 14, weight: .bold)).tracking(1.1).foregroundStyle(.primary)
                Text(subtitle).font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            HStack(spacing: 6) {
                Circle().fill(isBusy ? Color.orange : Color.green).frame(width: 7, height: 7)
                Text(isBusy ? "В РАБОТЕ" : "ГОТОВО")
                    .font(.system(size: 9, weight: .semibold, design: .rounded))
                    .tracking(0.4)
                    .foregroundStyle(.secondary)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
            .adaptiveInteractiveGlass(in: Capsule())
        }
        .padding(.vertical, 8)
    }
}
