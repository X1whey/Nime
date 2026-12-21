import SwiftUI
import UIKit

struct WiFiShareView: View {
    let topInset: CGFloat
    let onClose: () -> Void
    @StateObject private var model = WiFiShareModel()
    @State private var showFolderPicker = false

    @EnvironmentObject private var themeManager: ThemeManager
    @Environment(\.colorScheme) private var colorScheme

    private var accentColor: Color { themeManager.accentColor }
    private var readableAccentText: Color { NIMEReadableTextColor.foreground(for: colorScheme) }

    var body: some View {
        mainContent
            .accessibilityIdentifier("wifi-share-scroll-view")
            .sheet(isPresented: $showFolderPicker) {
                TendiesDocumentPicker { selection in
                    showFolderPicker = false
                    switch selection {
                    case .selected(let url):
                        model.selectFolder(url)
                    case .failed(let error):
                        model.errorMessage = error.localizedDescription
                    case .cancelled:
                        break
                    }
                }
                .ignoresSafeArea()
            }
    }

    private var mainContent: some View {
        ScrollView(showsIndicators: false) {
            VStack(alignment: .leading, spacing: 16) {
                headerRow
                folderSection
                shareToggleSection
                if let url = model.shareURL {
                    addressSection(url: url)
                }
                if let err = model.errorMessage {
                    errorSection(message: err)
                }
                eventsSection
                Spacer(minLength: 8)
            }
            .frame(maxWidth: 720, alignment: .leading)
            .frame(maxWidth: .infinity, alignment: .center)
            .padding(.horizontal, 20)
            .padding(.top, topInset + 10)
        }
        .nimeTransparentScrollSurface()
        .safeAreaInset(edge: .bottom, spacing: 0) {
            Color.clear.frame(height: 20).accessibilityHidden(true)
        }
    }

    private var headerRow: some View {
        HStack(alignment: .top, spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                Text(L("КАСТОМИЗАЦИЯ", "CUSTOMIZATION"))
                    .nimeFont(size: 10, weight: .bold, design: .rounded)
                    .foregroundStyle(readableAccentText)
                Text(L("Wi-Fi шара", "Wi-Fi Share"))
                    .nimeFont(size: 34, weight: .bold)
                    .foregroundStyle(.primary)
                Text(L("Локальный HTTP-сервер для обмена файлами", "Local HTTP server for file sharing"))
                    .nimeFont(size: 14, weight: .medium, design: .rounded)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, 2)
            }
            Spacer(minLength: 0)
            Button {
                onClose()
            } label: {
                Image(systemName: "xmark")
                    .nimeFont(size: 11, weight: .bold)
                    .foregroundStyle(readableAccentText)
                    .frame(width: 30, height: 30)
                    .background(accentColor.opacity(0.14), in: Circle())
            }
            .accessibilityLabel(L("Закрыть", "Close"))
            .accessibilityIdentifier("wifi-share-close-button")
        }
    }

    private var folderSection: some View {
        GlassCard(surface: .featured) {
            VStack(alignment: .leading, spacing: 10) {
                Text(L("ПАПКА", "FOLDER"))
                    .nimeFont(size: 9, weight: .bold, design: .rounded)
                    .foregroundStyle(readableAccentText)
                if model.selectedFolderName.isEmpty {
                    Text(L("Папка не выбрана", "No folder selected"))
                        .nimeFont(size: 12, weight: .medium, design: .rounded)
                        .foregroundStyle(.secondary)
                } else {
                    Text(model.selectedFolderName)
                        .nimeFont(size: 14, weight: .semibold, design: .rounded)
                        .foregroundStyle(.primary)
                }
                GlassButton {
                    showFolderPicker = true
                } label: {
                    Label(L("Выбрать папку", "Choose folder"), systemImage: "folder")
                        .nimeFont(size: 12, weight: .semibold, design: .rounded)
                        .frame(maxWidth: .infinity, minHeight: 40)
                }
                .accessibilityIdentifier("wifi-share-choose-folder-button")
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private var shareToggleSection: some View {
        GlassCard(surface: .featured) {
            VStack(alignment: .leading, spacing: 10) {
                Toggle(isOn: Binding(
                    get: { model.isRunning },
                    set: { newValue in
                        if newValue {
                            model.start()
                        } else {
                            model.stop()
                        }
                    }
                )) {
                    Text(L("Включить шару", "Enable sharing"))
                        .nimeFont(size: 14, weight: .semibold, design: .rounded)
                }
                .tint(accentColor)
                .accessibilityIdentifier("wifi-share-toggle")
                .disabled(model.selectedFolder == nil)

                if model.state == .starting {
                    HStack {
                        ProgressView()
                        Text(L("Запускаю сервер…", "Starting server…"))
                            .nimeFont(size: 12, weight: .medium, design: .rounded)
                            .foregroundStyle(.secondary)
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func addressSection(url: String) -> some View {
        GlassCard(surface: .featured) {
            VStack(alignment: .leading, spacing: 8) {
                Text(L("АДРЕС ДЛЯ БРАУЗЕРА", "BROWSER ADDRESS"))
                    .nimeFont(size: 9, weight: .bold, design: .rounded)
                    .foregroundStyle(readableAccentText)
                Text(url)
                    .nimeFont(size: 16, weight: .semibold, design: .monospaced)
                    .foregroundStyle(.primary)
                    .textSelection(.enabled)
                Text(L("Открой этот адрес на компьютере в браузере. Устройство и компьютер должны быть в одной Wi-Fi сети.", "Open this address in a browser on your computer. The device and computer must be on the same Wi-Fi network."))
                    .nimeFont(size: 11, weight: .medium, design: .rounded)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func errorSection(message: String) -> some View {
        GlassCard(surface: .quiet) {
            Text(message)
                .nimeFont(size: 12, weight: .medium, design: .rounded)
                .foregroundStyle(Color(red: 1, green: 0.42, blue: 0.44))
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private var eventsSection: some View {
        Group {
            if !model.events.isEmpty {
                GlassCard(surface: .quiet) {
                    VStack(alignment: .leading, spacing: 6) {
                        Text(L("СОБЫТИЯ", "EVENTS"))
                            .nimeFont(size: 9, weight: .bold, design: .rounded)
                            .foregroundStyle(readableAccentText)
                        ForEach(model.events.prefix(10)) { event in
                            Text(event.message)
                                .nimeFont(size: 11, weight: .medium, design: .rounded)
                                .foregroundStyle(event.isError ? Color(red: 1, green: 0.42, blue: 0.44) : .secondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
        }
    }

}
