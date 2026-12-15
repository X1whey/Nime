import SwiftUI
import UIKit

/// State and Hotd0g operations for the Wallet tweak.
final class WalletTweaksModel: ObservableObject {
    @Published var cards: [WalletCard] = []
    @Published var busy = false
    @Published var busyTitle = ""
    @Published var message: String?
    @Published var messageIsError = false
    @Published var hasLoaded = false

    let store = WalletCardStore()

    var hasAnyBackup: Bool {
        cards.contains { store.hasBackup(for: $0.id) } || !store.backedUpCardIDs.isEmpty
    }

    func isCustomized(_ card: WalletCard) -> Bool {
        store.hasBackup(for: card.id)
    }

    private func updateBackupFlags() {
        for index in cards.indices {
            cards[index].isCustomized = store.hasBackup(for: cards[index].id)
        }
    }

    func loadCards() {
        guard !busy else { return }
        busy = true
        busyTitle = "Ищу карты Wallet…"
        message = nil
        let store = self.store
        DispatchQueue.global(qos: .userInitiated).async {
            let result = Result { try store.scan() }
            DispatchQueue.main.async {
                self.busy = false
                self.hasLoaded = true
                switch result {
                case .success(let cards):
                    self.cards = cards
                    self.message = "Найдено карт: \(cards.count). Выбери карту, чтобы заменить обложку."
                    self.messageIsError = false
                    TweakOperationLog.shared.append("Wallet: найдено карт — \(cards.count)")
                case .failure(let error):
                    self.cards = []
                    self.message = error.localizedDescription
                    self.messageIsError = true
                    TweakOperationLog.shared.append("Wallet: ошибка поиска — \(error.localizedDescription)")
                }
            }
        }
    }

    func apply(image: UIImage, crop: WalletArtwork.CropParameters, viewportSize: CGSize,
               to card: WalletCard, completion: @escaping (Bool) -> Void) {
        guard !busy else { completion(false); return }
        busy = true
        busyTitle = "Записываю обложку…"
        message = nil
        let store = self.store
        DispatchQueue.global(qos: .userInitiated).async {
            let result = Result { try store.apply(image: image, crop: crop, viewportSize: viewportSize, to: card) }
            DispatchQueue.main.async {
                self.busy = false
                switch result {
                case .success(let report):
                    let backupNote = report.backupCreated
                        ? "Оригиналы сохранены в NIME."
                        : "Оригиналы уже были сохранены ранее."
                    self.message = "Готово: обновлено файлов \(report.writtenFiles), кэш помечен (\(report.cacheFilesInvalidated)). \(backupNote) Открой Wallet заново, чтобы увидеть новую обложку."
                    self.messageIsError = false
                    TweakOperationLog.shared.append("Wallet: обложка «\(card.displayName)» заменена (файлов \(report.writtenFiles), кэш \(report.cacheFilesInvalidated))")
                    self.updateBackupFlags()
                    completion(true)
                case .failure(let error):
                    self.message = error.localizedDescription
                    self.messageIsError = true
                    TweakOperationLog.shared.append("Wallet: ошибка записи — \(error.localizedDescription)")
                    completion(false)
                }
            }
        }
    }

    func restore(card: WalletCard, completion: (() -> Void)? = nil) {
        guard !busy else { return }
        busy = true
        busyTitle = "Возвращаю оригиналы…"
        message = nil
        let store = self.store
        DispatchQueue.global(qos: .userInitiated).async {
            let result = Result { try store.restore(cardID: card.id) }
            DispatchQueue.main.async {
                self.busy = false
                switch result {
                case .success(let restored):
                    self.message = "Оригиналы карты «\(card.displayName)» восстановлены и проверены (файлов: \(restored)). Открой Wallet заново."
                    self.messageIsError = false
                    TweakOperationLog.shared.append("Wallet: возвращена карта «\(card.displayName)» (файлов \(restored))")
                case .failure(let error):
                    self.message = error.localizedDescription
                    self.messageIsError = true
                    TweakOperationLog.shared.append("Wallet: ошибка возврата — \(error.localizedDescription)")
                }
                self.updateBackupFlags()
                completion?()
            }
        }
    }

    func restoreAll() {
        guard !busy else { return }
        busy = true
        busyTitle = "Возвращаю все карты…"
        message = nil
        let store = self.store
        DispatchQueue.global(qos: .userInitiated).async {
            let result = Result { try store.restoreAll() }
            DispatchQueue.main.async {
                self.busy = false
                switch result {
                case .success(let restored):
                    self.message = "Все изменённые карты возвращены и проверены (файлов: \(restored)). Открой Wallet заново."
                    self.messageIsError = false
                    TweakOperationLog.shared.append("Wallet: возвращены все карты (файлов \(restored))")
                case .failure(let error):
                    self.message = error.localizedDescription
                    self.messageIsError = true
                    TweakOperationLog.shared.append("Wallet: ошибка возврата всех карт — \(error.localizedDescription)")
                }
                self.updateBackupFlags()
            }
        }
    }
}

struct TweaksView: View {
    let topInset: CGFloat
    let onOpenWallpapers: () -> Void
    let onOpenPasswords: () -> Void

    @EnvironmentObject private var themeManager: ThemeManager
    @Environment(\.colorScheme) private var colorScheme
    @StateObject private var wallet = WalletTweaksModel()
    @StateObject private var statusBar = StatusBarTweaksModel()
    @StateObject private var respring = RespringModel()
    @ObservedObject private var operationLog = TweakOperationLog.shared
    @State private var editingCard: WalletCard?
    @State private var showRestoreAllConfirmation = false
    @State private var showLogClearConfirmation = false

    private var accentColor: Color { themeManager.accentColor }
    private var readableAccentText: Color { NIMEReadableTextColor.foreground(for: colorScheme) }

    var body: some View {
        ScrollView(showsIndicators: false) {
            VStack(alignment: .leading, spacing: 16) {
                pageTitle
                mainSection
                respringSection
                walletSection
                StatusBarSectionView(model: statusBar)
                soonSection(title: "Иконки", symbol: "app.badge",
                            info: TweakCatalog.iconsInfo, rowTitle: "Иконки приложений",
                            rowSubtitle: "Своя картинка вместо значка на домашнем экране",
                            rowSymbol: "square.grid.2x2.fill", id: "icons")
                soonSection(title: "Бейджи", symbol: "circle.badge.fill",
                            info: TweakCatalog.badgesInfo, rowTitle: "Бейджи на иконках",
                            rowSubtitle: "Свой красный бейдж с числом или текстом",
                            rowSymbol: "number.circle.fill", id: "badges")
                soonSection(title: "SpringBoard", symbol: "switch.2",
                            info: TweakCatalog.springBoardInfo, rowTitle: "SpringBoard-мелочи",
                            rowSubtitle: "Скрыть предупреждения, заморозить часы, Metal HUD и другое",
                            rowSymbol: "gearshape.2.fill", id: "springboard")
                soonSection(title: "Звуки", symbol: "speaker.slash.fill",
                            info: TweakCatalog.soundsInfo, rowTitle: "Тишина для тона записи звонка",
                            rowSubtitle: "Тон начала и конца записи звонка",
                            rowSymbol: "waveform.slash", id: "sounds")
                soonSection(title: "CarPlay", symbol: "car.fill",
                            info: TweakCatalog.carPlayInfo, rowTitle: "Обои CarPlay",
                            rowSubtitle: "Своя картинка на фон CarPlay с обрезкой",
                            rowSymbol: "photo.fill", id: "carplay")
                soonSection(title: "Экспериментальное", symbol: "flask.fill",
                            info: TweakCatalog.experimentalInfo, rowTitle: "Шрифты",
                            rowSubtitle: "Экспериментально: установка TTF/OTF в Library",
                            rowSymbol: "textformat", id: "fonts", rowInfo: TweakCatalog.fontsInfo)
                operationLogSection
                Spacer(minLength: 8)
            }
            .frame(maxWidth: 720, alignment: .leading)
            .frame(maxWidth: .infinity, alignment: .center)
            .padding(.horizontal, 20)
            .padding(.top, topInset + 10)
        }
        .accessibilityIdentifier("tweaks-scroll-view")
        .nimeTransparentScrollSurface()
        .safeAreaInset(edge: .bottom, spacing: 0) {
            Color.clear.frame(height: 20).accessibilityHidden(true)
        }
        .sheet(item: $editingCard) { card in
            WalletEditorView(card: card, model: wallet)
                .environmentObject(themeManager)
        }
        .confirmationDialog("Вернуть все карты Wallet?", isPresented: $showRestoreAllConfirmation, titleVisibility: .visible) {
            Button("Вернуть все карты", role: .destructive) {
                wallet.restoreAll()
            }
            Button("Отмена", role: .cancel) { }
        } message: {
            Text("NIME запишет обратно все сохранённые оригиналы обложек и вернёт кэш карт. Баланс и данные карт не меняются.")
        }
        .confirmationDialog("Точно перезапустить?", isPresented: $respring.showConfirmation, titleVisibility: .visible) {
            Button("Перезапустить", role: .destructive) {
                respring.confirm()
            }
            Button("Отмена", role: .cancel) {
                respring.cancel()
            }
        } message: {
            Text("Экран мигнёт, NIME закроется. Рабочий стол загрузится заново. Несохранённые данные в других приложениях могут прерваться.")
        }
        .confirmationDialog("Очистить журнал операций?", isPresented: $showLogClearConfirmation, titleVisibility: .visible) {
            Button("Очистить", role: .destructive) { operationLog.clear() }
            Button("Отмена", role: .cancel) { }
        } message: {
            Text("Будут удалены только строки журнала на вкладке «Твики». Резервные копии оригиналов останутся.")
        }
    }

    private var pageTitle: some View {
        VStack(alignment: .leading, spacing: 5) {
            Text("КАСТОМИЗАЦИЯ")
                .nimeFont(size: 10, weight: .bold, design: .rounded)
                .foregroundStyle(readableAccentText)
            Text("Твики")
                .nimeFont(size: 34, weight: .bold)
                .foregroundStyle(.primary)
            Text("Настройки телефона через Hotd0g: карточки Wallet и будущие твики")
                .nimeFont(size: 14, weight: .medium, design: .rounded)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 2)
        }
        .padding(.top, 8)
        .padding(.bottom, 2)
    }

    private var mainSection: some View {
        GlassCard(surface: .featured) {
            VStack(alignment: .leading, spacing: 0) {
                TweakSectionHeader(title: "Основное", symbol: "square.stack.3d.up.fill", info: TweakCatalog.mainSectionInfo)
                settingsDivider
                Button {
                    onOpenWallpapers()
                } label: {
                    TweakItemRow(title: "Обои PosterBoard", subtitle: ".tendies · открыть вкладку «Обои»",
                                 symbol: "photo.on.rectangle", info: TweakCatalog.wallpapersInfo) {
                        Image(systemName: "chevron.right")
                            .nimeFont(size: 11, weight: .bold)
                            .foregroundStyle(.tertiary)
                            .accessibilityHidden(true)
                    }
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("tweak-link-wallpapers")
                settingsDivider
                Button {
                    onOpenPasswords()
                } label: {
                    TweakItemRow(title: "Темы экрана пароля", subtitle: ".passthm · открыть вкладку «Пароли»",
                                 symbol: "circle.grid.3x3.fill", info: TweakCatalog.passcodeInfo) {
                        Image(systemName: "chevron.right")
                            .nimeFont(size: 11, weight: .bold)
                            .foregroundStyle(.tertiary)
                            .accessibilityHidden(true)
                    }
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("tweak-link-passcode")
            }
        }
        .accessibilityIdentifier("tweak-section-main")
    }

    private var respringSection: some View {
        GlassCard(surface: .featured) {
            VStack(alignment: .leading, spacing: 0) {
                TweakSectionHeader(title: "Рабочий стол", symbol: "arrow.clockwise", info: TweakCatalog.respringInfo)
                settingsDivider
                TweakItemRow(title: "Перезапустить рабочий стол",
                             subtitle: "Экран мигнёт, приложение закроется. NIME пробует kill SpringBoard, launchctl kickstart и системное уведомление.",
                             symbol: "power", info: TweakCatalog.respringInfo) {
                    if respring.busy {
                        ProgressView()
                            .tint(accentColor)
                    }
                }
                Text("Перезапуск выполняется только по нажатию и после подтверждения. Автоматического перезапуска нет.")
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
                        Text(respring.busy ? "Перезапускаю…" : "Перезапустить рабочий стол")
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
            }
        }
        .accessibilityIdentifier("tweak-section-respring")
    }

    private var walletSection: some View {
        GlassCard(surface: .featured) {
            VStack(alignment: .leading, spacing: 0) {
                TweakSectionHeader(title: "Кошелёк", symbol: "creditcard.fill", info: TweakCatalog.walletInfo)
                settingsDivider
                TweakItemRow(title: "Карточки Apple Wallet",
                             subtitle: "Своя обложка для выбранной карты: обрезка, сохранение оригиналов, возврат",
                             symbol: "creditcard.fill", info: TweakCatalog.walletInfo) {
                    if wallet.busy && wallet.busyTitle == "Ищу карты Wallet…" {
                        ProgressView()
                            .tint(accentColor)
                    }
                }
                Text("NIME находит карты в /var/mobile/Library/Passes/Cards. У Apple Card и Apple Cash нет статичной обложки — их изменить нельзя.")
                    .nimeFont(size: 11, weight: .medium, design: .rounded)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.bottom, 10)
                HStack(spacing: 10) {
                    GlassButton(prominent: true) {
                        wallet.loadCards()
                    } label: {
                        HStack(spacing: 8) {
                            if wallet.busy { ProgressView().tint(.white) }
                            else { Image(systemName: "magnifyingglass") }
                            Text(wallet.busy ? (wallet.busyTitle.isEmpty ? "Работаю…" : wallet.busyTitle) : (wallet.cards.isEmpty ? "Найти карты Wallet" : "Обновить список"))
                                .nimeFont(size: 12, weight: .semibold, design: .rounded)
                        }
                        .frame(maxWidth: .infinity, minHeight: 46)
                    }
                    .disabled(wallet.busy)
                    .accessibilityIdentifier("wallet-scan-button")

                    if wallet.hasAnyBackup {
                        GlassButton {
                            showRestoreAllConfirmation = true
                        } label: {
                            Label("Вернуть все", systemImage: "arrow.uturn.backward")
                                .nimeFont(size: 11, weight: .semibold, design: .rounded)
                                .padding(.horizontal, 4)
                                .padding(.vertical, 8)
                        }
                        .disabled(wallet.busy)
                        .accessibilityIdentifier("wallet-restore-all-button")
                    }
                }

                if let message = wallet.message, !message.isEmpty {
                    Text(message)
                        .nimeFont(size: 11, weight: .medium, design: .rounded)
                        .foregroundStyle(wallet.messageIsError ? Color(red: 1, green: 0.42, blue: 0.44) : .secondary)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.top, 10)
                        .accessibilityIdentifier("wallet-status-message")
                }

                if !wallet.cards.isEmpty {
                    VStack(spacing: 0) {
                        ForEach(Array(wallet.cards.enumerated()), id: \.element.id) { index, card in
                            if index > 0 { settingsDivider }
                            walletCardRow(card)
                        }
                    }
                    .padding(.top, 6)
                } else if wallet.hasLoaded && !wallet.busy {
                    Text("Карты не найдены. Проверь, что в Wallet есть хотя бы одна карта, и что Hotd0g подключён.")
                        .nimeFont(size: 11, weight: .medium, design: .rounded)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.top, 10)
                }
            }
        }
        .accessibilityIdentifier("tweak-section-wallet")
        .onAppear {
            if !wallet.hasLoaded && !wallet.busy {
                wallet.loadCards()
            }
        }
    }

    private func walletCardRow(_ card: WalletCard) -> some View {
        let customized = wallet.isCustomized(card)
        return HStack(spacing: 10) {
            Button {
                editingCard = card
            } label: {
                HStack(spacing: 12) {
                    thumbnailView(card)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(card.displayName)
                            .nimeFont(size: 13, weight: .semibold, design: .rounded)
                            .foregroundStyle(.primary)
                            .lineLimit(2)
                            .multilineTextAlignment(.leading)
                        Text(card.subtitle)
                            .nimeFont(size: 10, weight: .medium, design: .rounded)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                        if customized {
                            Text("Обложка изменена")
                                .nimeFont(size: 9, weight: .bold, design: .rounded)
                                .foregroundStyle(accentColor)
                        }
                    }
                    Spacer(minLength: 0)
                    Image(systemName: "chevron.right")
                        .nimeFont(size: 10, weight: .bold)
                        .foregroundStyle(.tertiary)
                        .accessibilityHidden(true)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("wallet-card-\(card.id)")

            if customized {
                Button {
                    wallet.restore(card: card)
                } label: {
                    Text("Вернуть")
                        .nimeFont(size: 10, weight: .bold, design: .rounded)
                        .foregroundStyle(readableAccentText)
                        .padding(.horizontal, 9)
                        .padding(.vertical, 6)
                        .background(accentColor.opacity(0.14), in: Capsule())
                }
                .buttonStyle(.plain)
                .disabled(wallet.busy)
                .accessibilityIdentifier("wallet-revert-\(card.id)")
            }
        }
        .padding(.vertical, 9)
    }

    @ViewBuilder
    private func thumbnailView(_ card: WalletCard) -> some View {
        if let data = card.thumbnailPNG, let image = UIImage(data: data) {
            Image(uiImage: image)
                .resizable()
                .scaledToFill()
                .frame(width: 58, height: 37)
                .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
                .overlay {
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .strokeBorder(.white.opacity(0.18), lineWidth: 0.6)
                }
        } else {
            RoundedRectangle(cornerRadius: 7, style: .continuous)
                .fill(accentColor.opacity(0.14))
                .frame(width: 58, height: 37)
                .overlay {
                    Image(systemName: "creditcard.fill")
                        .nimeFont(size: 14, weight: .semibold)
                        .foregroundStyle(accentColor.opacity(0.8))
                }
        }
    }

    private func soonSection(title: String, symbol: String, info: TweakInfo, rowTitle: String,
                             rowSubtitle: String, rowSymbol: String, id: String,
                             rowInfo: TweakInfo? = nil) -> some View {
        GlassCard {
            VStack(alignment: .leading, spacing: 0) {
                TweakSectionHeader(title: title, symbol: symbol, info: info, badge: "Скоро")
                settingsDivider
                TweakItemRow(title: rowTitle, subtitle: "Скоро · \(rowSubtitle)", symbol: rowSymbol,
                             info: rowInfo ?? info, dimmed: true) {
                    Text("СКОРО")
                        .nimeFont(size: 8, weight: .bold, design: .rounded)
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(Color.secondary.opacity(0.12), in: Capsule())
                }
            }
        }
        .accessibilityIdentifier("tweak-section-\(id)")
    }

    private var operationLogSection: some View {
        GlassCard(surface: .quiet) {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 8) {
                    Image(systemName: "list.bullet.rectangle.fill")
                        .nimeFont(size: 11, weight: .bold)
                        .foregroundStyle(accentColor)
                    Text("ЖУРНАЛ ОПЕРАЦИЙ")
                        .nimeFont(size: 10, weight: .bold, design: .rounded)
                        .foregroundStyle(readableAccentText)
                    Spacer()
                    if !operationLog.lines.isEmpty {
                        Button("Очистить") { showLogClearConfirmation = true }
                            .nimeFont(size: 10, weight: .semibold, design: .rounded)
                            .foregroundStyle(readableAccentText)
                            .accessibilityIdentifier("tweaks-log-clear-button")
                    }
                }
                ScrollView {
                    if operationLog.lines.isEmpty {
                        Text("Пока пусто. Операции с твиками появятся здесь.")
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
                .frame(maxHeight: 150)
                .accessibilityIdentifier("tweaks-operation-log")
            }
        }
    }

    private var settingsDivider: some View {
        Rectangle()
            .fill(Color.secondary.opacity(0.16))
            .frame(height: 1)
            .padding(.leading, 36)
    }
}

/// Interactive crop + apply screen for one Wallet card.
struct WalletEditorView: View {
    let card: WalletCard
    @ObservedObject var model: WalletTweaksModel
    @EnvironmentObject private var themeManager: ThemeManager
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var colorScheme

    @State private var selectedImage: UIImage?
    @State private var zoom: CGFloat = 1
    @State private var baseZoom: CGFloat = 1
    @State private var offset: CGSize = .zero
    @State private var baseOffset: CGSize = .zero
    @State private var viewportSize: CGSize = CGSize(width: 320, height: 202)
    @State private var showPhotoPicker = false
    @State private var showRevertConfirmation = false

    private var accentColor: Color { themeManager.accentColor }
    private var readableAccentText: Color { NIMEReadableTextColor.foreground(for: colorScheme) }
    private var isCustomized: Bool { model.isCustomized(card) }
    private var aspect: CGFloat { WalletArtwork.cardSize.width / WalletArtwork.cardSize.height }

    var body: some View {
        ScrollView(showsIndicators: false) {
            VStack(alignment: .leading, spacing: 16) {
                HStack(alignment: .top, spacing: 12) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(card.displayName)
                            .nimeFont(size: 22, weight: .bold, design: .rounded)
                            .foregroundStyle(.primary)
                            .fixedSize(horizontal: false, vertical: true)
                        Text(card.subtitle)
                            .nimeFont(size: 12, weight: .medium, design: .rounded)
                            .foregroundStyle(.secondary)
                    }
                    Spacer(minLength: 0)
                    TweakHelpButton(info: TweakCatalog.walletInfo)
                    Button {
                        dismiss()
                    } label: {
                        Image(systemName: "xmark")
                            .nimeFont(size: 11, weight: .bold)
                            .foregroundStyle(readableAccentText)
                            .frame(width: 30, height: 30)
                            .background(accentColor.opacity(0.14), in: Circle())
                    }
                    .accessibilityLabel("Закрыть")
                    .accessibilityIdentifier("wallet-editor-close-button")
                }

                Text("Выбери фото, подвинь его пальцем и меняй масштаб щипком. В рамке видно ровно то, что попадёт на обложку карты.")
                    .nimeFont(size: 12, weight: .medium, design: .rounded)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)

                cropPreview
                    .frame(maxWidth: .infinity)

                HStack(spacing: 10) {
                    GlassButton(prominent: true) {
                        showPhotoPicker = true
                    } label: {
                        Label(selectedImage == nil ? "Выбрать фото" : "Другое фото", systemImage: "photo.on.rectangle.angled")
                            .nimeFont(size: 12, weight: .semibold, design: .rounded)
                            .frame(maxWidth: .infinity, minHeight: 46)
                    }
                    .disabled(model.busy)
                    .accessibilityIdentifier("wallet-editor-choose-photo-button")

                    if selectedImage != nil {
                        GlassButton {
                            resetCrop()
                        } label: {
                            Label("Сброс", systemImage: "arrow.counterclockwise")
                                .nimeFont(size: 11, weight: .semibold, design: .rounded)
                                .padding(.horizontal, 4)
                                .padding(.vertical, 8)
                        }
                        .disabled(model.busy)
                        .accessibilityIdentifier("wallet-editor-reset-crop-button")
                    }
                }

                GlassButton(prominent: true) {
                    applySelectedImage()
                } label: {
                    HStack(spacing: 9) {
                        if model.busy { ProgressView().tint(.white) }
                        else { Image(systemName: "checkmark.seal.fill") }
                        Text(model.busy ? (model.busyTitle.isEmpty ? "Работаю…" : model.busyTitle) : "Применить обложку")
                            .nimeFont(size: 14, weight: .semibold, design: .rounded)
                    }
                    .frame(maxWidth: .infinity, minHeight: 50)
                }
                .disabled(selectedImage == nil || model.busy)
                .opacity(selectedImage == nil ? 0.55 : 1)
                .accessibilityIdentifier("wallet-editor-apply-button")

                if isCustomized {
                    GlassCard(surface: .quiet) {
                        VStack(alignment: .leading, spacing: 10) {
                            Text("ОРИГИНАЛЫ СОХРАНЕНЫ В NIME")
                                .nimeFont(size: 9, weight: .bold, design: .rounded)
                                .foregroundStyle(readableAccentText)
                            Text("Кнопка ниже запишет сохранённые оригиналы обложки обратно и проверит их байт в байт.")
                                .nimeFont(size: 11, weight: .medium, design: .rounded)
                                .foregroundStyle(.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                            GlassButton {
                                showRevertConfirmation = true
                            } label: {
                                Label("Вернуть как было", systemImage: "arrow.uturn.backward")
                                    .nimeFont(size: 12, weight: .semibold, design: .rounded)
                                    .padding(.horizontal, 12)
                                    .padding(.vertical, 8)
                            }
                            .disabled(model.busy)
                            .accessibilityIdentifier("wallet-editor-restore-button")
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }

                if let message = model.message, !message.isEmpty {
                    Text(message)
                        .nimeFont(size: 11, weight: .medium, design: .rounded)
                        .foregroundStyle(model.messageIsError ? Color(red: 1, green: 0.42, blue: 0.44) : .secondary)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityIdentifier("wallet-editor-status-message")
                }

                Text("Меняется только картинка обложки. Баланс, номер карты и платёжные данные остаются прежними. У Apple Card и Apple Cash статичной обложки нет.")
                    .nimeFont(size: 10, weight: .medium, design: .rounded)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(20)
            .frame(maxWidth: 640, alignment: .leading)
            .frame(maxWidth: .infinity, alignment: .center)
        }
        .nimeTransparentScrollSurface()
        .background(ThemeBackground(theme: themeManager.theme, accent: themeManager.accentColor).ignoresSafeArea())
        .accessibilityIdentifier("wallet-editor-scroll-view")
        .sheet(isPresented: $showPhotoPicker) {
            PhotoPicker { image in
                showPhotoPicker = false
                if let image {
                    selectedImage = image
                    resetCrop()
                }
            }
            .ignoresSafeArea()
        }
        .confirmationDialog("Вернуть оригинальную обложку?", isPresented: $showRevertConfirmation, titleVisibility: .visible) {
            Button("Вернуть как было", role: .destructive) {
                model.restore(card: card)
            }
            Button("Отмена", role: .cancel) { }
        } message: {
            Text("NIME запишет сохранённые оригиналы файлов обложки и кэша этой карты и проверит результат.")
        }
        .onAppear {
            if model.cards.isEmpty && !model.busy {
                model.loadCards()
            }
        }
    }

    private var cropPreview: some View {
        let size = CGSize(width: max(1, viewportSize.width), height: max(1, viewportSize.width / aspect))
        return ZStack {
            Color.black
            if let image = selectedImage {
                GeometryReader { geometry in
                    let imageSize = image.size
                    let baseScale = max(geometry.size.width / max(1, imageSize.width),
                                        geometry.size.height / max(1, imageSize.height))
                    let displayed = CGSize(width: imageSize.width * baseScale * zoom,
                                           height: imageSize.height * baseScale * zoom)
                    Image(uiImage: image)
                        .resizable()
                        .frame(width: displayed.width, height: displayed.height)
                        .offset(x: offset.width, y: offset.height)
                        .frame(width: geometry.size.width, height: geometry.size.height)
                        .clipped()
                        .contentShape(Rectangle())
                        .gesture(
                            DragGesture()
                                .onChanged { value in
                                    let proposed = CGSize(width: baseOffset.width + value.translation.width,
                                                          height: baseOffset.height + value.translation.height)
                                    offset = WalletArtwork.clampedOffset(proposed, imageSize: imageSize,
                                                                         viewportSize: geometry.size, zoom: zoom)
                                }
                                .onEnded { _ in
                                    baseOffset = offset
                                }
                        )
                        .simultaneousGesture(
                            MagnificationGesture()
                                .onChanged { value in
                                    let newZoom = min(5, max(1, baseZoom * value))
                                    zoom = newZoom
                                    offset = WalletArtwork.clampedOffset(offset, imageSize: imageSize,
                                                                         viewportSize: geometry.size, zoom: newZoom)
                                }
                                .onEnded { _ in
                                    baseZoom = zoom
                                    baseOffset = offset
                                }
                        )
                        .onAppear { viewportSize = geometry.size }
                        .onChange(of: geometry.size) { newSize in
                            viewportSize = newSize
                            if let image = selectedImage {
                                offset = WalletArtwork.clampedOffset(offset, imageSize: image.size,
                                                                     viewportSize: newSize, zoom: zoom)
                                baseOffset = offset
                            }
                        }
                }
            } else if let data = card.thumbnailPNG, let image = UIImage(data: data) {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFill()
                    .frame(width: size.width, height: size.height)
                    .clipped()
                    .overlay(Color.black.opacity(0.35))
                    .overlay {
                        VStack(spacing: 6) {
                            Image(systemName: "photo.badge.plus")
                                .nimeFont(size: 22, weight: .semibold)
                                .foregroundStyle(.white.opacity(0.9))
                            Text("Выбери фото для новой обложки")
                                .nimeFont(size: 11, weight: .semibold, design: .rounded)
                                .foregroundStyle(.white.opacity(0.9))
                        }
                        .padding(10)
                    }
            } else {
                VStack(spacing: 6) {
                    Image(systemName: "photo.badge.plus")
                        .nimeFont(size: 24, weight: .semibold)
                        .foregroundStyle(.white.opacity(0.75))
                    Text("Выбери фото для новой обложки")
                        .nimeFont(size: 11, weight: .semibold, design: .rounded)
                        .foregroundStyle(.white.opacity(0.75))
                }
            }
        }
        .aspectRatio(aspect, contentMode: .fit)
        .frame(maxWidth: .infinity)
        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .strokeBorder(.white.opacity(0.18), lineWidth: 0.8)
        }
        .accessibilityIdentifier("wallet-editor-crop-preview")
    }

    private func resetCrop() {
        zoom = 1
        baseZoom = 1
        offset = .zero
        baseOffset = .zero
    }

    private func applySelectedImage() {
        guard let image = selectedImage, !model.busy else { return }
        let crop = WalletArtwork.CropParameters(zoom: zoom, offset: offset)
        let viewport = CGSize(width: max(1, viewportSize.width), height: max(1, viewportSize.width / aspect))
        model.apply(image: image, crop: crop, viewportSize: viewport, to: card) { _ in }
    }
}
