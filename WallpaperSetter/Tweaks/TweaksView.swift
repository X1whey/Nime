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
    let onOpenHomeScreen: () -> Void
    let onOpenWallet: () -> Void
    let onOpenStatusBar: () -> Void
    let onOpenCommunityWallpapers: () -> Void
    let onOpenOperationLog: () -> Void
    let onOpenInspector: () -> Void
    let onOpenWiFiShare: () -> Void
    let onOpenGestalt: () -> Void
    let onOpenHelp: (TweakInfo) -> Void

    @EnvironmentObject private var themeManager: ThemeManager
    @EnvironmentObject private var helpNavigator: HelpNavigator
    @Environment(\.colorScheme) private var colorScheme

    private var accentColor: Color { themeManager.accentColor }
    private var readableAccentText: Color { NIMEReadableTextColor.foreground(for: colorScheme) }

    var body: some View {
        mainContent
    }

    private var mainContent: some View {
        ScrollView(showsIndicators: false) {
            VStack(alignment: .leading, spacing: 16) {
                pageTitle
                tabsCard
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
    }

    private var tabsCard: some View {
        GlassCard(surface: .featured) {
            VStack(alignment: .leading, spacing: 0) {
                TweakSectionHeader(title: L("Твики", "Tweaks"), symbol: "wand.and.stars", info: TweakCatalog.respringInfo)
                settingsDivider
                tweakTabRow(title: L("Рабочий стол", "Home Screen"), subtitle: L("Перезапуск рабочего стола", "Restart the home screen"), symbol: "arrow.clockwise", id: "tweaks-tab-home-screen") {
                    onOpenHomeScreen()
                }
                settingsDivider
                tweakTabRow(title: L("Кошелёк", "Wallet"), subtitle: L("Обложки карт Apple Wallet", "Apple Wallet card covers"), symbol: "creditcard.fill", id: "tweaks-tab-wallet") {
                    onOpenWallet()
                }
                settingsDivider
                tweakTabRow(title: L("Статус-бар", "Status Bar"), subtitle: L("Имя оператора, часы, батарея, полоски", "Carrier name, clock, battery, bars"), symbol: "battery.75", id: "tweaks-tab-status-bar") {
                    onOpenStatusBar()
                }
                settingsDivider
                tweakTabRow(title: L("Обои сообщества", "Community Wallpapers"), subtitle: L("Каталог .tendies, установка и удаление", "Community .tendies catalog, install and removal"), symbol: "photo.on.rectangle.angled", id: "tweaks-tab-community-wallpapers") {
                    onOpenCommunityWallpapers()
                }
                settingsDivider
                tweakTabRow(title: L("Журнал операций", "Operation Log"), subtitle: L("История операций с твиками", "Tweak operation history"), symbol: "list.bullet.rectangle.fill", id: "tweaks-tab-operation-log") {
                    onOpenOperationLog()
                }
                settingsDivider
                tweakTabRow(title: L("Инспектор IPA", "IPA Inspector"), subtitle: L("Чтение .ipa/.tipa/.deb без установки", "Read .ipa/.tipa/.deb without installing"), symbol: "doc.text.magnifyingglass", id: "tweaks-tab-inspector") {
                    onOpenInspector()
                }
                settingsDivider
                tweakTabRow(title: L("Wi-Fi шара", "Wi-Fi Share"), subtitle: L("Обмен файлами по локальной сети", "File sharing over local network"), symbol: "wifi", id: "tweaks-tab-wifi-share") {
                    onOpenWiFiShare()
                }
                settingsDivider
                tweakTabRow(title: L("Гештальт", "Gestalt"), subtitle: L("Редактор MobileGestalt CacheExtra", "MobileGestalt CacheExtra editor"), symbol: "gearshape.2.fill", id: "tweaks-tab-gestalt") {
                    onOpenGestalt()
                }
            }
        }
        .accessibilityIdentifier("tweak-section-tabs")
    }

    private func tweakTabRow(title: String, subtitle: String, symbol: String, id: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 12) {
                Image(systemName: symbol)
                    .nimeFont(size: 16, weight: .semibold)
                    .foregroundStyle(accentColor)
                    .frame(width: 26)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 3) {
                    Text(title)
                        .nimeFont(size: 14, weight: .semibold, design: .rounded)
                        .foregroundStyle(.primary)
                    Text(subtitle)
                        .nimeFont(size: 11, weight: .medium, design: .rounded)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.leading)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 6)
                Image(systemName: "chevron.right")
                    .nimeFont(size: 11, weight: .bold)
                    .foregroundStyle(.tertiary)
                    .accessibilityHidden(true)
            }
            .padding(.vertical, 13)
            .contentShape(Rectangle())
        }
        .buttonStyle(NIMEPressButtonStyle(scale: 0.97))
        .accessibilityIdentifier(id)
    }

    private var pageTitle: some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(L("КАСТОМИЗАЦИЯ","CUSTOMIZATION"))
                .nimeFont(size: 10, weight: .bold, design: .rounded)
                .foregroundStyle(readableAccentText)
            Text(L("Твики","Tweaks"))
                .nimeFont(size: 34, weight: .bold)
                .foregroundStyle(.primary)
            Text(L("Настройки телефона через Hotd0g: рабочий стол, Wallet и статус-бар","Phone customization via Hotd0g: home screen, Wallet and status bar"))
                .nimeFont(size: 14, weight: .medium, design: .rounded)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 2)
        }
        .padding(.top, 8)
        .padding(.bottom, 2)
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
    var onClose: () -> Void = {}
    @EnvironmentObject private var themeManager: ThemeManager
    @EnvironmentObject private var helpNavigator: HelpNavigator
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
                        onClose()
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
                            .nimeFont(size: 12, weight: .semibold, design: .rounded)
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
                    Text(L("Выбери фото для новой обложку", "Choose a photo for the new cover"))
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
