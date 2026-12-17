import SwiftUI

/// Top bar with the Hotd0g status text (no app name/avatar panel).
struct GlassNavigation: View {
    let title: String
    let subtitle: String
    let isBusy: Bool
    var isReady = false
    var tint: Color = .accentColor
    var onBack: (() -> Void)? = nil
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var colorScheme

    private var readableStatusColor: Color {
        colorScheme == .dark
            ? Color(red: 0.87, green: 0.88, blue: 0.91)
            : Color(red: 0.20, green: 0.21, blue: 0.24)
    }

    var body: some View {
        HStack(spacing: 11) {
            if let onBack {
                Button(action: onBack) {
                    Image(systemName: "chevron.left")
                        .font(.system(size: 14, weight: .bold))
                        .foregroundStyle(.primary)
                        .frame(width: 34, height: 34)
                        .adaptiveInteractiveGlass(in: Circle())
                }
                .buttonStyle(NIMEPressButtonStyle(scale: 0.92))
                .transition(.scale(scale: 0.86).combined(with: .opacity))
                .accessibilityLabel(L("Назад", "Back"))
                .accessibilityIdentifier("navigation-back-button")
            }
            Spacer(minLength: 4)
            statusText
        }
        .animation(NIMEAnimation.navigation(reduceMotion: reduceMotion), value: onBack != nil)
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
    }

    private var statusText: some View {
        Text(isBusy ? L("В РАБОТЕ", "WORKING") : (isReady ? L("ПОДКЛЮЧЁН", "CONNECTED") : L("НЕ ПОДКЛЮЧЁН", "OFFLINE")))
            .nimeFont(size: 9, weight: .bold, design: .rounded)
            .foregroundStyle(isBusy ? Color.orange : (isReady ? readableStatusColor : Color.red.opacity(0.88)))
            .lineLimit(1)
            .minimumScaleFactor(0.75)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(isBusy ? "Выполняется операция" : (isReady ? "Hotd0g подключён" : "Hotd0g не подключён"))
            .accessibilityIdentifier("engine-connection-status")
            .animation(reduceMotion ? nil : .spring(response: 0.3, dampingFraction: 0.8), value: isBusy)
            .animation(reduceMotion ? nil : .easeInOut(duration: 0.22), value: isReady)
    }
}
