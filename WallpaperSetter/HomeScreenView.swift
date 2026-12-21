import SwiftUI
import UIKit

struct HomeScreenView: View {
    let topInset: CGFloat

    @EnvironmentObject private var themeManager: ThemeManager
    @EnvironmentObject private var helpNavigator: HelpNavigator
    @Environment(\.colorScheme) private var colorScheme
    @StateObject private var respring = RespringModel()

    private var accentColor: Color { themeManager.accentColor }
    private var readableAccentText: Color { NIMEReadableTextColor.foreground(for: colorScheme) }

    var body: some View {
        ScrollView(showsIndicators: false) {
            VStack(alignment: .leading, spacing: 16) {
                pageTitle
                respringCard
                Spacer(minLength: 8)
            }
            .frame(maxWidth: 720, alignment: .leading)
            .frame(maxWidth: .infinity, alignment: .center)
            .padding(.horizontal, 20)
            .padding(.top, topInset + 10)
        }
        .accessibilityIdentifier("home-screen-scroll-view")
        .nimeTransparentScrollSurface()
        .safeAreaInset(edge: .bottom, spacing: 0) {
            Color.clear.frame(height: 20).accessibilityHidden(true)
        }
        .confirmationDialog(L("Точно перезапустить?", "Restart now?"), isPresented: $respring.showConfirmation, titleVisibility: .visible) {
            Button(L("Перезапустить", "Restart"), role: .destructive) {
                respring.confirm()
            }
            Button(L("Отмена", "Cancel"), role: .cancel) {
                respring.cancel()
            }
        } message: {
            Text(L("Экран мигнёт, NIME закроется. Рабочий стол загрузится заново. Несохранённые данные в других приложениях могут прерваться.", "The screen will flash and NIME will close. The home screen reloads. Unsaved data in other apps may be interrupted."))
        }
    }

    private var pageTitle: some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(L("КАСТОМИЗАЦИЯ", "CUSTOMIZATION"))
                .nimeFont(size: 10, weight: .bold, design: .rounded)
                .foregroundStyle(readableAccentText)
            Text(L("Рабочий стол", "Home Screen"))
                .nimeFont(size: 34, weight: .bold)
                .foregroundStyle(.primary)
            Text(L("Перезапуск рабочего стола через Hotd0g", "Restart the home screen via Hotd0g"))
                .nimeFont(size: 14, weight: .medium, design: .rounded)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 2)
        }
        .padding(.top, 8)
        .padding(.bottom, 2)
    }

    private var respringCard: some View {
        GlassCard(surface: .featured) {
            VStack(alignment: .leading, spacing: 0) {
                TweakSectionHeader(title: L("Рабочий стол", "Home Screen"), symbol: "arrow.clockwise", info: TweakCatalog.respringInfo)
                settingsDivider
                TweakItemRow(title: L("Перезапустить рабочий стол", "Restart Home Screen"),
                             subtitle: L("Экран может мигнуть. На iOS 27 ни один способ не гарантирован: NIME пробует hotd0g (kill/launchctl/notify), FBSSystemService, Darwin notify и NeoSpring (WebKit). Если ничего не произошло — перезагрузи iPhone.", "The screen may flash. On iOS 27 no method is guaranteed: NIME tries hotd0g (kill/launchctl/notify), FBSSystemService, Darwin notify and NeoSpring (WebKit). If nothing happens, restart the iPhone."),
                             symbol: "power", info: TweakCatalog.respringInfo) {
                    if respring.busy {
                        ProgressView()
                            .tint(accentColor)
                    }
                }
                Text(L("Перезапуск выполняется только по нажатию и после подтверждения. Автоматического перезапуска нет.", "Restart happens only when you tap and confirm. There is no automatic restart."))
                    .nimeFont(size: 11, weight: .medium, design: .rounded)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.bottom, 10)
                GlassButton(prominent: true) {
                    respring.requestConfirmation()
                } label: {
                    HStack(spacing: 8) {
                        if respring.busy { ProgressView().tint(.white) }
                        else { Image(systemName: "arrow.clockwise") }
                        Text(respring.busy ? L("Перезапускаю…", "Restarting…") : L("Перезапустить рабочий стол", "Restart Home Screen"))
                            .nimeFont(size: 12, weight: .semibold, design: .rounded)
                    }
                    .frame(maxWidth: .infinity, minHeight: 46)
                }
                .disabled(respring.busy)
                .accessibilityIdentifier("respring-button")

                if let message = respring.message, !message.isEmpty {
                    Text(message)
                        .nimeFont(size: 11, weight: .medium, design: .rounded)
                        .foregroundStyle(respring.messageIsError ? Color(red: 1, green: 0.42, blue: 0.44) : .secondary)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.top, 10)
                        .accessibilityIdentifier("respring-status-message")
                }
                if !respring.methodLog.isEmpty {
                    VStack(alignment: .leading, spacing: 2) {
                        ForEach(respring.methodLog, id: \.self) { line in
                            Text(line)
                                .nimeFont(size: 9, weight: .medium, design: .monospaced)
                                .foregroundStyle(.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    .padding(.top, 6)
                    .accessibilityIdentifier("respring-method-log")
                }
            }
        }
        .accessibilityIdentifier("tweak-section-respring")
    }

    private var settingsDivider: some View {
        Rectangle()
            .fill(Color.secondary.opacity(0.16))
            .frame(height: 1)
            .padding(.leading, 36)
    }
}