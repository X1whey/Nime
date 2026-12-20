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
        busyTitle = L("Ищу карты Wallet…", "Looking for Wallet cards…")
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
                    self.message = L("Найдено карт: \(cards.count). Выбери карту, чтобы заменить обложку.", "Cards found: \(cards.count). Pick a card to replace its cover.")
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
        busyTitle = L("Записываю обложку…", "Writing cover…")
        message = nil
        let store = self.store
        DispatchQueue.global(qos: .userInitiated).async {
            let result = Result { try store.apply(image: image, crop: crop, viewportSize: viewportSize, to: card) }
            DispatchQueue.main.async {
                self.busy = false
                switch result {
                case .success(let report):
                    let backupNote = report.backupCreated
                        ? L("Оригиналы сохранены в NIME.", "Originals saved in NIME.")
                        : L("Оригиналы уже были сохранены ранее.", "Originals were already saved earlier.")
                    self.message = L("Готово: обновлено файлов \(report.writtenFiles), кэш помечен (\(report.cacheFilesInvalidated)). \(backupNote) Открой Wallet заново, чтобы увидеть новую обложку.", "Done: files updated \(report.writtenFiles), cache marked (\(report.cacheFilesInvalidated)). \(backupNote) Reopen Wallet to see the new cover.")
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
        busyTitle = L("Возвращаю оригиналы…", "Restoring originals…")
        message = nil
        let store = self.store
        DispatchQueue.global(qos: .userInitiated).async {
            let result = Result { try store.restore(cardID: card.id) }
            DispatchQueue.main.async {
                self.busy = false
                switch result {
                case .success(let restored):
                    self.message = L("Оригиналы карты «\(card.displayName)» восстановлены и проверены (файлов: \(restored)). Открой Wallet заново.", "Originals for \(card.displayName) restored and verified (files: \(restored)). Reopen Wallet.")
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
        busyTitle = L("Возвращаю все карты…", "Restoring all cards…")
        message = nil
        let store = self.store
        DispatchQueue.global(qos: .userInitiated).async {
            let result = Result { try store.restoreAll() }
            DispatchQueue.main.async {
                self.busy = false
                switch result {
                case .success(let restored):
                    self.message = L("Все изменённые карты возвращены и проверены (файлов: \(restored)). Открой Wallet заново.", "All changed cards restored and verified (files: \(restored)). Reopen Wallet.")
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
    @State private var activeSheet: ActiveTweakSheet?
    @State private var showLogClearConfirmation = false
    @State private var showCarrierPicker = false
    @State private var carrierBusy = false
    @State private var carrierMessage: String?
    @State private var carrierMessageIsError = false

    private var accentColor: Color { themeManager.accentColor }
    private var readableAccentText: Color { NIMEReadableTextColor.foreground(for: colorScheme) }

    var body: some View {
        ScrollView(showsIndicators: false) {
            VStack(alignment: .leading, spacing: 16) {
                pageTitle
                respringSection
                walletSection
                StatusBarSectionView(model: statusBar)
                moduleSection(title: L("Имя оператора (Carrier Bundle)", "Carrier name (Carrier Bundle)"), symbol: "antenna.radiowaves.left.and.right",
                              info: TweakCatalog.carrierBundleInfo, rowTitle: L("Имя оператора через Carrier Bundles", "Carrier name via Carrier Bundles"),
                              rowSubtitle: L("Только /var/mobile/Library/Carrier Bundles, с бэкапом и откатом", "Only /var/mobile/Library/Carrier Bundles, with backup and rollback"),
                              rowSymbol: "person.crop.circle", id: "carrier-bundle", sheet: .carrierBundle)
                moduleSection(title: L("Цвет локскрина", "Lock screen color"), symbol: "paintpalette.fill",
                              info: TweakCatalog.lockScreenColorInfo, rowTitle: L("Цвет фона локскрина", "Lock screen background color"),
                              rowSubtitle: L("LockScreenColorConfigurations.plist, с бэкапом и откатом", "LockScreenColorConfigurations.plist, with backup and rollback"),
                              rowSymbol: "circle.lefthalf.filled", id: "lockscreen-color", sheet: .lockScreenColor)
                moduleSection(title: L("Часы локскрина", "Lock screen clock"), symbol: "clock.fill",
                              info: TweakCatalog.lockScreenClockInfo, rowTitle: L("Цвет часов локскрина (безопасная часть)", "Lock screen clock color (safe part)"),
                              rowSubtitle: L("Только цвет; стиль/шрифт/размер не подтверждены", "Color only; style/font/size not confirmed"),
                              rowSymbol: "clock.arrow.circlepath", id: "lockscreen-clock", sheet: .lockScreenClock)
                moduleSection(title: L("Иконки","Icons"), symbol: "app.badge",
                              info: TweakCatalog.iconsInfo, rowTitle: L("Иконки приложений","App icons"),
                              rowSubtitle: L("Иконка NIME из набора и PNG-ярлык 1024×1024 для домашнего экрана","NIME icon variants and a 1024×1024 PNG shortcut for the home screen"),
                              rowSymbol: "square.grid.2x2.fill", id: "icons", sheet: .icons)
                moduleSection(title: L("Бейджи","Badges"), symbol: "circle.badge.fill",
                              info: TweakCatalog.badgesInfo, rowTitle: L("Бейджи на иконках","Icon badges"),
                              rowSubtitle: L("Свой красный бейдж с числом или текстом и очистка всех бейджей","Custom red badge with a number or text and clear all badges"),
                              rowSymbol: "number.circle.fill", id: "badges", sheet: .badges)
                moduleSection(title: "SpringBoard", symbol: "switch.2",
                              info: TweakCatalog.springBoardInfo, rowTitle: L("SpringBoard-мелочи","SpringBoard extras"),
                              rowSubtitle: L("Скрыть предупреждения, заморозить часы, Metal HUD, макет и локальные панели","Hide warnings, freeze clock, Metal HUD, mockup and local panels"),
                              rowSymbol: "gearshape.2.fill", id: "springboard", sheet: .springboard)
                moduleSection(title: L("Звуки","Sounds"), symbol: "speaker.slash.fill",
                              info: TweakCatalog.soundsInfo, rowTitle: L("Звуки NIME","NIME sounds"),
                              rowSubtitle: L("Тишина для тона записи звонка и звуки событий NIME","Silence for the call recording tone and NIME event sounds"),
                              rowSymbol: "waveform.slash", id: "sounds", sheet: .sounds)
                moduleSection(title: "CarPlay", symbol: "car.fill",
                              info: TweakCatalog.carPlayInfo, rowTitle: L("Обои CarPlay","CarPlay wallpapers"),
                              rowSubtitle: L("Редактор и экспорт картинки для фона CarPlay с обрезкой","Editor and export of a CarPlay background image with crop"),
                              rowSymbol: "photo.fill", id: "carplay", sheet: .carplay)
                moduleSection(title: L("Экспериментальное","Experimental"), symbol: "flask.fill",
                              info: TweakCatalog.experimentalInfo, rowTitle: L("Шрифты","Fonts"),
                              rowSubtitle: L("Экспериментально: установка TTF/OTF в Library и удаление","Experimental: install TTF/OTF into Library and remove"),
                              rowSymbol: "textformat", id: "fonts", rowInfo: TweakCatalog.fontsInfo, sheet: .fonts)
                moduleSection(title: L("Видео-обои PosterBoard","PosterBoard video wallpapers"), symbol: "video.fill",
                              info: TweakCatalog.videoWallpapersInfo, rowTitle: L("Видео-обои","Video wallpapers"),
                              rowSubtitle: L("Видео до 12 секунд: кадрирование, превью, установка и удаление","Video up to 12 seconds: crop, preview, install and remove"),
                              rowSymbol: "film.fill", id: "video-wallpapers", sheet: .videoWallpapers)
                moduleSection(title: L("Чистка кэша","Cache cleaner"), symbol: "internaldrive.fill",
                              info: TweakCatalog.cacheCleanerInfo, rowTitle: L("Кэш и большие файлы","Cache and large files"),
                              rowSubtitle: L("Удаление кэша и больших файлов","Remove cache and large files"),
                              rowSymbol: "trash.slash.fill", id: "cache-cleaner", sheet: .cacheCleaner)
                moduleSection(title: L("Разрешение экрана","Screen resolution"), symbol: "arrow.up.left.and.arrow.down.right",
                              info: TweakCatalog.resolutionInfo, rowTitle: L("ResSet27 · смена разрешения","ResSet27 screen resolution"),
                              rowSubtitle: L("Пресеты iPhone 13 Pro, ручной ввод, бэкап и сброс к родному","iPhone 13 Pro presets, manual input, backup and reset to native"),
                              rowSymbol: "display", id: "resolution", sheet: .resolution)
                moduleSection(title: "MobileGestalt", symbol: "slider.horizontal.3",
                              info: TweakCatalog.mobileGestaltInfo, rowTitle: L("Редактор MobileGestalt","MobileGestalt editor"),
                              rowSubtitle: L("Просмотр CacheExtra, безопасные поля, пресеты региона, журнал и откат","View CacheExtra, safe fields, region presets, journal and rollback"),
                              rowSymbol: "wrench.and.screwdriver.fill", id: "mobilegestalt", sheet: .mobileGestalt)
                carrierSetupSection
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
        .sheet(item: $activeSheet) { sheet in
            sheetContent(sheet)
                .environmentObject(themeManager)
        }
        .sheet(isPresented: $showCarrierPicker) {
            TendiesDocumentPicker { selection in
                showCarrierPicker = false
                switch selection {
                case .selected(let url):
                    carrierBusy = true
                    carrierMessage = nil
                    DispatchQueue.global(qos: .userInitiated).async {
                        var resultMessage = ""
                        var isError = false
                        let accessing = url.startAccessingSecurityScopedResource()
                        defer { if accessing { url.stopAccessingSecurityScopedResource() } }
                        do {
                            let bookmark = try url.bookmarkData(options: [.withSecurityScope],
                                                               includingResourceValuesForKeys: nil,
                                                               relativeTo: nil)
                            let prepared = Engine.setCarrierBookmark(bookmark)
                            if prepared.ok {
                                resultMessage = L("Carrier установлен: источник \(prepared.source). Перезапусти NIME, чтобы применить.", "Carrier set: source \(prepared.source). Restart NIME to apply.")
                            } else {
                                resultMessage = L("Не удалось использовать закладку: \(prepared.detail). Выбери папку «На iPhone» целиком.", "Could not use bookmark: \(prepared.detail). Pick the “On My iPhone” folder itself.")
                                isError = true
                            }
                        } catch {
                            resultMessage = L("Ошибка создания закладки: \(error.localizedDescription)", "Bookmark creation failed: \(error.localizedDescription)")
                            isError = true
                        }
                        DispatchQueue.main.async {
                            carrierBusy = false
                            carrierMessage = resultMessage
                            carrierMessageIsError = isError
                        }
                    }
                case .cancelled:
                    break
                case .failed(let error):
                    carrierMessage = error.localizedDescription
                    carrierMessageIsError = true
                }
            }
            .ignoresSafeArea()
        }
        .confirmationDialog(L("Точно перезапустить?","Restart now?"), isPresented: $respring.showConfirmation, titleVisibility: .visible) {
            Button(L("Перезапустить","Restart"), role: .destructive) {
                respring.confirm()
            }
            Button(L("Отмена","Cancel"), role: .cancel) {
                respring.cancel()
            }
        } message: {
            Text(L("Экран мигнёт, NIME закроется. Рабочий стол загрузится заново. Несохранённые данные в других приложениях могут прерваться.","The screen will flash and NIME will close. The home screen reloads. Unsaved data in other apps may be interrupted."))
        }
        .confirmationDialog(L("Очистить журнал операций?","Clear operation log?"), isPresented: $showLogClearConfirmation, titleVisibility: .visible) {
            Button(L("Очистить","Clear"), role: .destructive) { operationLog.clear() }
            Button(L("Отмена","Cancel"), role: .cancel) { }
        } message: {
            Text(L("Будут удалены только строки журнала на вкладке «Твики». Резервные копии оригиналов останутся.","Only operation log lines in Tweaks will be removed. Original backups stay."))
        }
    }

    private var pageTitle: some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(L("КАСТОМИЗАЦИЯ","CUSTOMIZATION"))
                .nimeFont(size: 10, weight: .bold, design: .rounded)
                .foregroundStyle(readableAccentText)
            Text(L("Твики","Tweaks"))
                .nimeFont(size: 34, weight: .bold)
                .foregroundStyle(.primary)
            Text(L("Настройки телефона через Hotd0g: карточки Wallet и будущие твики","Phone customization via Hotd0g: Wallet cards and upcoming tweaks"))
                .nimeFont(size: 14, weight: .medium, design: .rounded)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 2)
        }
        .padding(.top, 8)
        .padding(.bottom, 2)
    }

    private var respringSection: some View {
        GlassCard(surface: .featured) {
            VStack(alignment: .leading, spacing: 0) {
                TweakSectionHeader(title: L("Рабочий стол","Home Screen"), symbol: "arrow.clockwise", info: TweakCatalog.respringInfo)
                settingsDivider
                TweakItemRow(title: L("Перезапустить рабочий стол","Restart Home Screen"),
                             subtitle: L("Экран может мигнуть. На iOS 27 ни один способ не гарантирован: NIME пробует hotd0g (kill/launchctl/notify), FBSSystemService, Darwin notify и NeoSpring (WebKit). Если ничего не произошло — перезагрузи iPhone.","The screen may flash. On iOS 27 no method is guaranteed: NIME tries hotd0g (kill/launchctl/notify), FBSSystemService, Darwin notify and NeoSpring (WebKit). If nothing happens, restart the iPhone."),
                             symbol: "power", info: TweakCatalog.respringInfo) {
                    if respring.busy {
                        ProgressView()
                            .tint(accentColor)
                    }
                }
                Text(L("Перезапуск выполняется только по нажатию и после подтверждения. Автоматического перезапуска нет.","Restart happens only when you tap and confirm. There is no automatic restart."))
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
                        Text(respring.busy ? L("Перезапускаю…","Restarting…") : L("Перезапустить рабочий стол","Restart Home Screen"))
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

    private var walletSection: some View {
        GlassCard(surface: .featured) {
            VStack(alignment: .leading, spacing: 0) {
                TweakSectionHeader(title: L("Кошелёк","Wallet"), symbol: "creditcard.fill", info: TweakCatalog.walletInfo)
                settingsDivider
                TweakItemRow(title: L("Карточки Apple Wallet","Apple Wallet cards"),
                             subtitle: L("Своя обложка для выбранной карты: обрезка, сохранение оригиналов, возврат","Custom artwork for a card: crop, save originals, restore"),
                             symbol: "creditcard.fill", info: TweakCatalog.walletInfo) {
                    if wallet.busy && wallet.busyTitle == L("Ищу карты Wallet…", "Looking for Wallet cards…") {
                        ProgressView()
                            .tint(accentColor)
                    }
                }
                Text(L("NIME находит карты в /var/mobile/Library/Passes/Cards. У Apple Card и Apple Cash нет статичной обложки — их изменить нельзя.","NIME finds cards in /var/mobile/Library/Passes/Cards. Apple Card and Apple Cash have no static artwork, so they cannot be changed."))
                    .nimeFont(size: 11, weight: .medium, design: .rounded)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.bottom, 10)
                GlassButton(prominent: true) {
                    wallet.loadCards()
                } label: {
                    HStack(spacing: 8) {
                        if wallet.busy { ProgressView().tint(.white) }
                        else { Image(systemName: "magnifyingglass") }
                        Text(wallet.busy ? (wallet.busyTitle.isEmpty ? L("Работаю…","Working…") : wallet.busyTitle) : (wallet.cards.isEmpty ? L("Найти карты Wallet","Find Wallet cards") : L("Обновить список","Refresh list")))
                            .nimeFont(size: 12, weight: .semibold, design: .rounded)
                    }
                    .frame(maxWidth: .infinity, minHeight: 46)
                }
                .disabled(wallet.busy)
                .accessibilityIdentifier("wallet-scan-button")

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
                    Text(L("Карты не найдены. Проверь, что в Wallet есть хотя бы одна карта, и что Hotd0g подключён.","No cards found. Make sure Wallet has at least one card and Hotd0g is connected."))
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
                            Text(L("Обложка изменена","Artwork customized"))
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
                    Text(L("Вернуть","Restore"))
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

    private func moduleSection(title: String, symbol: String, info: TweakInfo, rowTitle: String,
                               rowSubtitle: String, rowSymbol: String, id: String,
                               rowInfo: TweakInfo? = nil, sheet: ActiveTweakSheet) -> some View {
        GlassCard {
            VStack(alignment: .leading, spacing: 0) {
                TweakSectionHeader(title: title, symbol: symbol, info: info)
                settingsDivider
                TweakItemRow(title: rowTitle, subtitle: rowSubtitle, symbol: rowSymbol,
                             info: rowInfo ?? info) {
                    Button {
                        activeSheet = sheet
                    } label: {
                        Text(L("Открыть","Open"))
                            .nimeFont(size: 10, weight: .bold, design: .rounded)
                            .foregroundStyle(readableAccentText)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 7)
                            .background(accentColor.opacity(0.14), in: Capsule())
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("tweak-open-\(id)")
                }
            }
        }
        .accessibilityIdentifier("tweak-section-\(id)")
    }

    @ViewBuilder
    private func sheetContent(_ sheet: ActiveTweakSheet) -> some View {
        switch sheet {
        case .icons: IconEditorView { activeSheet = nil }
        case .carrierBundle: CarrierBundleView { activeSheet = nil }
        case .lockScreenColor: LockScreenColorView { activeSheet = nil }
        case .lockScreenClock: LockScreenClockView { activeSheet = nil }
        case .badges: BadgeEditorView { activeSheet = nil }
        case .springboard: SpringBoardExtrasView { activeSheet = nil }
        case .sounds: SoundsView { activeSheet = nil }
        case .carplay: CarPlayWallpaperView { activeSheet = nil }
        case .fonts: FontsView { activeSheet = nil }
        case .videoWallpapers: PosterBoardVideoView { activeSheet = nil }
        case .cacheCleaner: CacheCleanerView { activeSheet = nil }
        case .resolution: ResolutionView { activeSheet = nil }
        case .mobileGestalt: MobileGestaltView { activeSheet = nil }
        case .wifiSpeed: WifiSpeedPanelView { activeSheet = nil }
        case .batteryPercent: BatteryPercentPanelView { activeSheet = nil }
        case .clockSeconds: LocalClockPanelView { activeSheet = nil }
        }
    }

    private var carrierSetupSection: some View {
        GlassCard(surface: .quiet) {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 8) {
                    Image(systemName: "folder.badge.gearshape")
                        .nimeFont(size: 11, weight: .bold)
                        .foregroundStyle(accentColor)
                    Text(L("CARRIER HOTD0G (ДОСТУП К ФАЙЛАМ)", "HOTD0G CARRIER (FILE ACCESS)"))
                        .nimeFont(size: 10, weight: .bold, design: .rounded)
                        .foregroundStyle(readableAccentText)
                    Spacer()
                }
                Text(L("Если твики не применяются, выбери папку «На iPhone» (или нужный контейнер) в пикере: NIME создаст закладку и использует её как carrier. Это честный шаг — без него доступ к чужим контейнерам на iOS 27.3 не гарантируется.", "If tweaks do not apply, pick the “On My iPhone” folder (or the needed container) in the picker: NIME creates a bookmark and uses it as the carrier. This is a genuine step — without it, access to other containers on iOS 27.3 is not guaranteed."))
                    .nimeFont(size: 11, weight: .medium, design: .rounded)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                HStack(spacing: 10) {
                    GlassButton(prominent: true) {
                        showCarrierPicker = true
                    } label: {
                        HStack(spacing: 8) {
                            if carrierBusy { ProgressView().tint(.white) }
                            else { Image(systemName: "folder.badge.plus") }
                            Text(carrierBusy ? L("Настраиваю…", "Setting up…") : L("Выбрать папку-носитель", "Choose carrier folder"))
                                .nimeFont(size: 12, weight: .semibold, design: .rounded)
                        }
                        .frame(maxWidth: .infinity, minHeight: 42)
                    }
                    .disabled(carrierBusy)
                    .accessibilityIdentifier("carrier-setup-pick-button")
                    GlassButton {
                        carrierBusy = true
                        DispatchQueue.global(qos: .userInitiated).async {
                            let prepared = Engine.prepareCarrier()
                            DispatchQueue.main.async {
                                carrierBusy = false
                                carrierMessage = L("Carrier: источник \(prepared.source), fpid=\(prepared.fpid ? "да" : "нет").", "Carrier: source \(prepared.source), fpid=\(prepared.fpid ? "yes" : "no").")
                                carrierMessageIsError = !prepared.fpid
                            }
                        }
                    } label: {
                        Text(L("Обновить", "Refresh"))
                            .nimeFont(size: 11, weight: .semibold, design: .rounded)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 8)
                    }
                    .disabled(carrierBusy)
                    .accessibilityIdentifier("carrier-setup-refresh-button")
                }
                if let carrierMessage, !carrierMessage.isEmpty {
                    Text(carrierMessage)
                        .nimeFont(size: 11, weight: .medium, design: .rounded)
                        .foregroundStyle(carrierMessageIsError ? Color(red: 1, green: 0.42, blue: 0.44) : .secondary)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityIdentifier("carrier-status-message")
                }
            }
        }
        .accessibilityIdentifier("tweak-section-carrier-setup")
    }

    private var operationLogSection: some View {
        GlassCard(surface: .quiet) {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 8) {
                    Image(systemName: "list.bullet.rectangle.fill")
                        .nimeFont(size: 11, weight: .bold)
                        .foregroundStyle(accentColor)
                    Text(L("ЖУРНАЛ ОПЕРАЦИЙ","OPERATION LOG"))
                        .nimeFont(size: 10, weight: .bold, design: .rounded)
                        .foregroundStyle(readableAccentText)
                    Spacer()
                    if !operationLog.lines.isEmpty {
                        Button(L("Очистить","Clear")) { showLogClearConfirmation = true }
                            .nimeFont(size: 10, weight: .semibold, design: .rounded)
                            .foregroundStyle(readableAccentText)
                            .accessibilityIdentifier("tweaks-log-clear-button")
                    }
                }
                ScrollView {
                    if operationLog.lines.isEmpty {
                        Text(L("Пока пусто. Операции с твиками появятся здесь.","Nothing here yet. Tweak operations will appear here."))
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
                    .accessibilityLabel(L("Закрыть", "Close"))
                    .accessibilityIdentifier("wallet-editor-close-button")
                }

                Text(L("Выбери фото, подвинь его пальцем и меняй масштаб щипком. В рамке видно ровно то, что попадёт на обложку карты.", "Pick a photo, drag it with your finger and pinch to zoom. The frame shows exactly what will appear on the card cover."))
                    .nimeFont(size: 12, weight: .medium, design: .rounded)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)

                cropPreview
                    .frame(maxWidth: .infinity)

                HStack(spacing: 10) {
                    GlassButton(prominent: true) {
                        showPhotoPicker = true
                    } label: {
                        Label(selectedImage == nil ? L("Выбрать фото", "Choose photo") : L("Другое фото", "Another photo"), systemImage: "photo.on.rectangle.angled")
                            .nimeFont(size: 12, weight: .semibold, design: .rounded)
                            .frame(maxWidth: .infinity, minHeight: 46)
                    }
                    .disabled(model.busy)
                    .accessibilityIdentifier("wallet-editor-choose-photo-button")

                    if selectedImage != nil {
                        GlassButton {
                            resetCrop()
                        } label: {
                            Label(L("Сброс", "Reset"), systemImage: "arrow.counterclockwise")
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
                        Text(model.busy ? (model.busyTitle.isEmpty ? L("Работаю…","Working…") : model.busyTitle) : L("Применить обложку", "Apply cover"))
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
                            Text(L("ОРИГИНАЛЫ СОХРАНЕНЫ В NIME", "ORIGINALS SAVED IN NIME"))
                                .nimeFont(size: 9, weight: .bold, design: .rounded)
                                .foregroundStyle(readableAccentText)
                            Text(L("Кнопка ниже запишет сохранённые оригиналы обложки обратно и проверит их байт в байт.", "The button below writes the saved cover originals back and verifies them byte for byte."))
                                .nimeFont(size: 11, weight: .medium, design: .rounded)
                                .foregroundStyle(.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                            GlassButton {
                                showRevertConfirmation = true
                            } label: {
                                Label(L("Вернуть как было", "Restore original"), systemImage: "arrow.uturn.backward")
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

                Text(L("Меняется только картинка обложки. Баланс, номер карты и платёжные данные остаются прежними. У Apple Card и Apple Cash статичной обложки нет.", "Only the cover image changes. Balance, card number and payment data stay the same. Apple Card and Apple Cash have no static cover."))
                    .nimeFont(size: 10, weight: .medium, design: .rounded)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(20)
            .frame(maxWidth: 640, alignment: .leading)
            .frame(maxWidth: .infinity, alignment: .center)
        }
        .nimeTransparentScrollSurface()
        .background(ThemeBackground(accent: themeManager.accentColor).ignoresSafeArea())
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
        .confirmationDialog(L("Вернуть оригинальную обложку?", "Restore original cover?"), isPresented: $showRevertConfirmation, titleVisibility: .visible) {
            Button(L("Вернуть как было", "Restore original"), role: .destructive) {
                model.restore(card: card)
            }
            Button(L("Отмена","Cancel"), role: .cancel) { }
        } message: {
            Text(L("NIME запишет сохранённые оригиналы файлов обложки и кэша этой карты и проверит результат.", "NIME will write the saved cover and cache originals for this card and verify the result."))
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
                            Text(L("Выбери фото для новой обложки", "Choose a photo for the new cover"))
                                .nimeFont(size: 12, weight: .semibold, design: .rounded)
                                .foregroundStyle(.white.opacity(0.9))
                        }
                        .padding(10)
                    }
            } else {
                VStack(spacing: 6) {
                    Image(systemName: "photo.badge.plus")
                        .nimeFont(size: 24, weight: .semibold)
                        .foregroundStyle(.white.opacity(0.75))
                    Text(L("Выбери фото для новой обложки", "Choose a photo for the new cover"))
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
