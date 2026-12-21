import SwiftUI

struct OperationLogScreen: View {
    let topInset: CGFloat

    @ObservedObject private var operationLog = TweakOperationLog.shared
    @EnvironmentObject private var themeManager: ThemeManager
    @Environment(\.colorScheme) private var colorScheme
    @State private var showClearConfirmation = false

    private var accentColor: Color { themeManager.accentColor }
    private var readableAccentText: Color { NIMEReadableTextColor.foreground(for: colorScheme) }

    var body: some View {
        ScrollView(showsIndicators: false) {
            VStack(alignment: .leading, spacing: 16) {
                pageTitle
                GlassCard(surface: .quiet) {
                    VStack(alignment: .leading, spacing: 10) {
                        HStack(spacing: 8) {
                            Image(systemName: "list.bullet.rectangle.fill")
                                .nimeFont(size: 11, weight: .bold)
                                .foregroundStyle(accentColor)
                            Text(L("ЖУРНАЛ ОПЕРАЦИЙ", "OPERATION LOG"))
                                .nimeFont(size: 10, weight: .bold, design: .rounded)
                                .foregroundStyle(readableAccentText)
                            Spacer()
                            if !operationLog.lines.isEmpty {
                                Button(L("Очистить", "Clear")) { showClearConfirmation = true }
                                    .nimeFont(size: 10, weight: .semibold, design: .rounded)
                                    .foregroundStyle(readableAccentText)
                                    .accessibilityIdentifier("tweaks-log-clear-button")
                            }
                        }
                        ScrollView {
                            if operationLog.lines.isEmpty {
                                Text(L("Пока пусто. Операции с твиками появятся здесь.", "Nothing here yet. Tweak operations will appear here."))
                                    .nimeFont(size: 10, weight: .regular, design: .monospaced)
                                    .foregroundStyle(.secondary)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                            } else {
                                Text(operationLog.lines.suffix(40).joined(separator: "\n"))
                                    .nimeFont(size: 10, weight: .regular, design: .monospaced)
                                    .foregroundStyle(.primary.opacity(0.86))
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .textSelection(.enabled)
                            }
                        }
                        .frame(maxHeight: 400)
                        .accessibilityIdentifier("tweaks-operation-log")
                    }
                }
                Spacer(minLength: 8)
            }
            .frame(maxWidth: 720, alignment: .leading)
            .frame(maxWidth: .infinity, alignment: .center)
            .padding(.horizontal, 20)
            .padding(.top, topInset + 10)
        }
        .accessibilityIdentifier("operation-log-scroll-view")
        .nimeTransparentScrollSurface()
        .safeAreaInset(edge: .bottom, spacing: 0) {
            Color.clear.frame(height: 20).accessibilityHidden(true)
        }
        .confirmationDialog(L("Очистить журнал операций?", "Clear operation log?"), isPresented: $showClearConfirmation, titleVisibility: .visible) {
            Button(L("Очистить", "Clear"), role: .destructive) { operationLog.clear() }
            Button(L("Отмена", "Cancel"), role: .cancel) { }
        } message: {
            Text(L("Будут удалены только строки журнала на вкладке «Твики». Резервные копии оригиналов останутся.", "Only operation log lines in Tweaks will be removed. Original backups stay."))
        }
    }

    private var pageTitle: some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(L("КАСТОМИЗАЦИЯ", "CUSTOMIZATION"))
                .nimeFont(size: 10, weight: .bold, design: .rounded)
                .foregroundStyle(readableAccentText)
            Text(L("Журнал операций", "Operation Log"))
                .nimeFont(size: 34, weight: .bold)
                .foregroundStyle(.primary)
            Text(L("История операций с твиками", "Tweak operation history"))
                .nimeFont(size: 14, weight: .medium, design: .rounded)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 2)
        }
        .padding(.top, 8)
        .padding(.bottom, 2)
    }
}