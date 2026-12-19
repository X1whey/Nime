import SwiftUI

/// Top bar showing only Hotd0g connection status (no app name/title).
struct GlassNavigation: View {
    let isBusy: Bool
    var isReady = false
    var tint: Color = .accentColor
    var onBack: (() -> Void)? = nil
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        HStack(spacing: 11) {
            if let onBack {
                Button(action: onBack) {
                    Image(systemName: "chevron.left")
                        .font(.system(size: 14, weight: .bold))
                        .foregroundStyle(.primary)
                        .frame(width: 34, height: 34)
                        .contentShape(Circle())
                        .adaptiveGlass(in: Circle())
                }
                .buttonStyle(NIMEPressButtonStyle(scale: 0.92))
                .contentShape(Circle())
                .accessibilityLabel(L("Назад", "Back"))
                .accessibilityIdentifier("navigation-back-button")
            }
            Spacer(minLength: 4)
            statusText
        }
        .animation(NIMEAnimation.navigation(reduceMotion: reduceMotion), value: onBack != nil)
        .padding(.vertical, 4)
    }

    private var statusText: some View {
        let status: String
        if isBusy { status = L("В РАБОТЕ", "WORKING") }
        else if isReady { status = L("ПОДКЛЮЧЁН", "CONNECTED") }
        else { status = L("НЕ ПОДКЛЮЧЁН", "OFFLINE") }
        return Text(status)
            .nimeFont(size: 9, weight: .bold, design: .rounded)
            .foregroundStyle(isBusy ? Color.orange : (isReady ? Color.green : Color.red.opacity(0.88)))
            .lineLimit(1)
            .minimumScaleFactor(0.75)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(isBusy ? "Выполняется операция" : (isReady ? "Hotd0g подключён" : "Hotd0g не подключён"))
            .accessibilityIdentifier("engine-connection-status")
    }
}
