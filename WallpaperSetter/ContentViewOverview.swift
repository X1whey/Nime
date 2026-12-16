import SwiftUI
import UIKit

extension ContentView {
var backupsScreen: some View {
ScrollView(showsIndicators: false) {
VStack(alignment: .leading, spacing: pageSectionSpacing) {
pageTitle(L("Бэкапы", "Backups"), subtitle: L("Сохранённые оригиналы и быстрый возврат", "Saved originals and quick restore"))
GlassCard(surface: .featured) {
VStack(alignment: .leading, spacing: 0) {
settingHeading(L("ОБОИ POSTERBOARD", "POSTERBOARD WALLPAPERS"), symbol: "photo.on.rectangle")
settingsDivider
Text(L("Удалённые обои возвращаются только если они были установлены через NIME и есть в его manifest. Сброс галереи необратим без обновления iOS.", "Removed wallpapers can only be restored if NIME installed them and they exist in its manifest. Gallery reset requires an iOS update to fully undo."))
.nimeFont(size: 12, weight: .medium, design: .rounded)
.foregroundStyle(.secondary)
.fixedSize(horizontal: false, vertical: true)
.padding(.top, 10)
.padding(.bottom, 10)
GlassButton {
haptic(.light)
activeTool = .wallpapers
selectedTab = .tools
} label: {
Label(L("Открыть обои", "Open wallpapers"), systemImage: "arrow.right.circle")
.nimeFont(size: 12, weight: .semibold, design: .rounded)
.frame(maxWidth: .infinity, minHeight: 44)
}
.accessibilityIdentifier("backup-open-wallpapers")
}
}
GlassCard {
VStack(alignment: .leading, spacing: 0) {
settingHeading(L("ТЕМЫ КОД-ПАРОЛЯ", "PASSCODE THEMES"), symbol: "circle.grid.3x3.fill")
settingsDivider
Text(L("NIME хранит копию оригинальных файлов клавиш. Можно вернуть их из копии или сбросить кэш для темы Apple.", "NIME keeps a copy of the original key images. Restore them from the backup or reset the cache for the Apple theme."))
.nimeFont(size: 12, weight: .medium, design: .rounded)
.foregroundStyle(.secondary)
.fixedSize(horizontal: false, vertical: true)
.padding(.vertical, 10)
VStack(spacing: 10) {
GlassButton {
haptic(.light)
model.restorePasscodeOriginals()
} label: {
Label(L("Вернуть оригиналы", "Restore originals"), systemImage: "arrow.counterclockwise")
.nimeFont(size: 12, weight: .semibold, design: .rounded)
.frame(maxWidth: .infinity, minHeight: 44)
}
.disabled(model.busy)
.accessibilityIdentifier("backup-restore-passcode-originals")
GlassButton {
haptic(.light)
model.restorePasscodeTheme()
} label: {
Label(L("Тема Apple", "Apple theme"), systemImage: "arrow.uturn.backward")
.nimeFont(size: 12, weight: .semibold, design: .rounded)
.frame(maxWidth: .infinity, minHeight: 44)
}
.disabled(model.busy)
.accessibilityIdentifier("backup-restore-passcode-apple")
}
if !model.passcodeSummary.isEmpty {
Text(model.passcodeSummary)
.nimeFont(size: 12, weight: .medium, design: .rounded)
.foregroundStyle(.secondary)
.fixedSize(horizontal: false, vertical: true)
.padding(.top, 10)
.accessibilityIdentifier("backup-passcode-status")
}
}
}
GlassCard(surface: .quiet) {
VStack(alignment: .leading, spacing: 0) {
settingHeading(L("КАРТЫ WALLET", "WALLET CARDS"), symbol: "creditcard.fill")
settingsDivider
Text(backupWallet.hasAnyBackup
? L("Сохранено карт: \(backupWallet.store.backedUpCardIDs.count).", "Saved cards: \(backupWallet.store.backedUpCardIDs.count).")
: L("Сохранённых обложек карт пока нет.", "No saved card artwork yet."))
.nimeFont(size: 12, weight: .medium, design: .rounded)
.foregroundStyle(.secondary)
.fixedSize(horizontal: false, vertical: true)
.padding(.vertical, 10)
GlassButton {
haptic(.light)
backupWallet.restoreAll()
} label: {
Label(L("Вернуть все карты", "Restore all cards"), systemImage: "arrow.uturn.backward")
.nimeFont(size: 12, weight: .semibold, design: .rounded)
.frame(maxWidth: .infinity, minHeight: 44)
}
.disabled(!backupWallet.hasAnyBackup || backupWallet.busy)
.accessibilityIdentifier("backup-restore-wallet")
if let message = backupWallet.message, !message.isEmpty {
Text(message)
.nimeFont(size: 12, weight: .medium, design: .rounded)
.foregroundStyle(backupWallet.messageIsError ? Color(red: 1, green: 0.42, blue: 0.44) : .secondary)
.fixedSize(horizontal: false, vertical: true)
.padding(.top, 10)
}
}
}
GlassCard(surface: .quiet) {
VStack(alignment: .leading, spacing: 0) {
settingHeading(L("СТАТУС-БАР", "STATUS BAR"), symbol: "antenna.radiowaves.left.and.right")
settingsDivider
Text(backupStatusBar.store.hasBackup()
? L("Сохранён оригинал статус-бара.", "Original status bar is saved.")
: L("Сохранённых изменений статус-бара нет.", "No saved status bar changes."))
.nimeFont(size: 12, weight: .medium, design: .rounded)
.foregroundStyle(.secondary)
.fixedSize(horizontal: false, vertical: true)
.padding(.vertical, 10)
GlassButton {
haptic(.light)
backupStatusBar.revertAll()
} label: {
Label(L("Вернуть статус-бар", "Restore status bar"), systemImage: "arrow.uturn.backward")
.nimeFont(size: 12, weight: .semibold, design: .rounded)
.frame(maxWidth: .infinity, minHeight: 44)
}
.disabled(!backupStatusBar.store.hasBackup() || backupStatusBar.busy)
.accessibilityIdentifier("backup-restore-statusbar")
if let message = backupStatusBar.message, !message.isEmpty {
Text(message)
.nimeFont(size: 12, weight: .medium, design: .rounded)
.foregroundStyle(backupStatusBar.messageIsError ? Color(red: 1, green: 0.42, blue: 0.44) : .secondary)
.fixedSize(horizontal: false, vertical: true)
.padding(.top, 10)
}
}
}
Text(L("Бэкапы хранятся внутри NIME и системных каталогов. Не удаляй приложение до возврата оригиналов.", "Backups live inside NIME and system folders. Keep the app installed until originals are restored."))
.nimeFont(size: 12, weight: .medium, design: .rounded)
.foregroundStyle(.secondary)
.fixedSize(horizontal: false, vertical: true)
.padding(.horizontal, 3)
}
.frame(maxWidth: 720, alignment: .leading)
.frame(maxWidth: .infinity, alignment: .center)
.padding(.horizontal, 20)
.padding(.top, floatingHeaderClearance)
.padding(.bottom, 24)
}
.accessibilityIdentifier("backups-scroll-view")
.nimeTransparentScrollSurface()
.safeAreaInset(edge: .bottom, spacing: 0) {
Color.clear.frame(height: bottomScrollClearance).accessibilityHidden(true)
}
}
var aboutScreen: some View {
ScrollView(showsIndicators: false) {
VStack(alignment: .leading, spacing: pageSectionSpacing) {
pageTitle(L("О приложении", "About"), subtitle: L("NIME · кастомизация iPhone через Hotd0g", "NIME · iPhone customization with Hotd0g"))
GlassCard(surface: .featured) {
VStack(alignment: .leading, spacing: 13) {
settingHeading(L("ЯЗЫК", "LANGUAGE"), symbol: "globe")
Picker(L("Язык интерфейса", "Interface language"), selection: languageBinding) {
ForEach(AppLanguage.allCases) { language in
Text(language.title).tag(language.rawValue)
}
}
.pickerStyle(.segmented)
.accessibilityIdentifier("language-picker")
Text(L("Язык меняется сразу и сохраняется.", "The language changes immediately and is saved."))
.nimeFont(size: 11, weight: .medium, design: .rounded)
.foregroundStyle(.secondary)
}
}
GlassCard {
VStack(alignment: .leading, spacing: 11) {
settingHeading(L("NIME", "NIME"), symbol: "sparkles")
Text(L("Обои PosterBoard, темы код-пароля, карты Wallet, статус-бар и другие инструменты в одном приложении.", "PosterBoard wallpapers, passcode themes, Wallet cards, status bar and other tools in one app."))
.nimeFont(size: 13, weight: .medium, design: .rounded)
.foregroundStyle(.secondary)
.lineSpacing(2)
.fixedSize(horizontal: false, vertical: true)
settingsDivider
externalLinkRow(
title: L("GitHub проекта", "Project GitHub"),
detail: L("Исходный код и обновления", "Source code and updates"),
icon: "chevron.left.forwardslash.chevron.right",
url: URL(string: "https://github.com/X1whey/Nime")!,
accessibilityID: "about-github-link"
)
settingsDivider
externalLinkRow(
title: L("Telegram автора", "Author Telegram"),
detail: "@clugg",
icon: "paperplane.fill",
url: URL(string: "https://t.me/clugg")!,
accessibilityID: "about-telegram-link"
)
settingsDivider
Text("NIME · iOS \(UIDevice.current.systemVersion) · BUILD \(Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "—")")
.nimeFont(size: 10, weight: .semibold, design: .rounded)
.foregroundStyle(.secondary)
}
}
}
.frame(maxWidth: 720, alignment: .leading)
.frame(maxWidth: .infinity, alignment: .center)
.padding(.horizontal, 20)
.padding(.top, floatingHeaderClearance)
.padding(.bottom, 24)
}
.accessibilityIdentifier("about-scroll-view")
.nimeTransparentScrollSurface()
.safeAreaInset(edge: .bottom, spacing: 0) {
Color.clear.frame(height: bottomScrollClearance).accessibilityHidden(true)
}
}
var homeScreen: some View {
ScrollView(showsIndicators: false) {
VStack(alignment: .leading, spacing: 16) {
VStack(alignment: .leading, spacing: 5) {
Text(L("КОЛЛЕКЦИЯ","COLLECTION"))
.nimeFont(size: 10, weight: .bold, design: .rounded)
.foregroundStyle(readableAccentText)
Text(L("Твои обои","Your wallpapers"))
.nimeFont(size: 35, weight: .heavy, design: .rounded)
.foregroundStyle(.primary)
Text(L("Импортируй и применяй обои в формате .tendies","Import and apply wallpapers in .tendies format"))
.nimeFont(size: 14, weight: .medium, design: .rounded)
.lineSpacing(3)
.foregroundStyle(.secondary)
.padding(.top, 3)
}
.padding(.top, 8)
HStack(alignment: .firstTextBaseline) {
Text(L("Мои обои","My wallpapers"))
.nimeFont(size: 29, weight: .bold)
.foregroundStyle(.primary)
Spacer()
Text(model.importedName == nil ? L("0 ФАЙЛОВ","0 FILES") : L("1 ФАЙЛ","1 FILE"))
.nimeFont(size: 9, weight: .bold, design: .monospaced)
.foregroundStyle(.secondary)
}
.padding(.top, 1)
if let name = model.importedName {
GlassCard {
VStack(alignment: .leading, spacing: 12) {
HStack(spacing: 13) {
Image(systemName: "doc.zipper")
.nimeFont(size: 20, weight: .semibold)
.foregroundStyle(accentColor)
.frame(width: 48, height: 48)
.background(accentColor.opacity(0.14), in: RoundedRectangle(cornerRadius: 15, style: .continuous))
VStack(alignment: .leading, spacing: 4) {
Text(name)
.nimeFont(size: 13, weight: .semibold, design: .rounded)
.foregroundStyle(.primary)
.lineLimit(2)
.fixedSize(horizontal: false, vertical: true)
Text(model.currentArchiveInstalled ? L("Установка подтверждена","Installation confirmed") : L("Импортировано · не установлено","Imported · not installed"))
.nimeFont(size: 10, weight: .medium, design: .rounded)
.foregroundStyle(.secondary)
.nimeOpacityContentTransition()
}
Spacer(minLength: 0)
Image(systemName: model.currentArchiveInstalled ? "checkmark.circle.fill" : "arrow.down.circle.fill")
.nimeFont(size: 18)
.foregroundStyle(model.currentArchiveInstalled ? Color.green : accentColor)
.nimeSymbolContentTransition()
}
GlassButton {
haptic(.light)
showImporter = true
} label: {
Label(L("Выбрать другие обои","Choose other wallpapers"), systemImage: "arrow.triangle.2.circlepath")
.nimeFont(size: 11, weight: .semibold, design: .rounded)
.foregroundStyle(readableAccentText)
.padding(.horizontal, 12)
.padding(.vertical, 7)
}
.accessibilityIdentifier("replace-wallpaper-button")
}
}
.transition(.move(edge: .bottom).combined(with: .opacity))
} else {
GlassCard(surface: .featured) {
VStack(spacing: 12) {
Image(systemName: "photo.on.rectangle")
.nimeFont(size: 32, weight: .light)
.foregroundStyle(accentColor)
Text(L("Здесь пока пусто","Nothing here yet"))
.nimeFont(size: 16, weight: .semibold)
.foregroundStyle(.primary)
Text(L("Добавь первый набор обоев","Add your first wallpaper set"))
.nimeFont(size: 12, weight: .regular)
.foregroundStyle(.secondary)
GlassButton {
haptic(.light)
showImporter = true
} label: {
Label(L("Выбрать обои","Choose wallpapers"), systemImage: "folder.badge.plus")
.nimeFont(size: 12, weight: .semibold, design: .rounded)
.foregroundStyle(readableAccentText)
.padding(.horizontal, 14)
.padding(.vertical, 9)
.background(accentColor.opacity(0.12), in: Capsule())
}
.accessibilityIdentifier("empty-state-import-button")
}
.frame(maxWidth: .infinity)
.frame(minHeight: 150)
}
.transition(.opacity.combined(with: .scale(scale: 0.97)))
}
if !model.summary.isEmpty {
Text(model.summary)
.nimeFont(size: 11, weight: .medium, design: .rounded)
.foregroundStyle(model.statusIsError ? Color(red: 1, green: 0.42, blue: 0.44) : .secondary)
.fixedSize(horizontal: false, vertical: true)
.padding(.horizontal, 3)
.transition(.move(edge: .top).combined(with: .opacity))
}
if model.importedName != nil {
GlassButton(prominent: true) {
haptic(.medium)
model.install(openPosterBoardAfterward: autoOpenPosterBoard, engine: installEngine)
} label: {
HStack(spacing: 10) {
if model.busy { ProgressView() }
else { Image(systemName: "sparkles.rectangle.stack.fill") }
Text(model.busy ? L("Устанавливаю…","Installing…") : L("Применить обои","Apply wallpapers"))
.nimeFont(size: 14, weight: .semibold)
.nimeOpacityContentTransition()
Spacer()
Image(systemName: "arrow.right")
.nimeFont(size: 13, weight: .semibold)
.accessibilityHidden(true)
}
.frame(maxWidth: .infinity, minHeight: 54)
.contentShape(Capsule())
}
.disabled(model.busy)
.transition(.move(edge: .bottom).combined(with: .opacity))
}
AdaptiveGlassContainer(spacing: 10) {
HStack(spacing: 10) {
smallAction(title: L("Очистить","Clear"), icon: "trash", tint: Color(red: 1, green: 0.45, blue: 0.48), accessibilityID: "home-reset-button") {
haptic(.light)
if confirmReset { showResetConfirmation = true } else { model.reset(engine: installEngine) }
}
smallAction(title: "PosterBoard", icon: "rectangle.stack.fill", tint: accentColor, accessibilityID: "home-posterboard-button") {
haptic(.light)
let opened = Engine.openPosterBoard()
model.append(opened ? L("PosterBoard открыт через LaunchServices","PosterBoard opened via LaunchServices") : L("LaunchServices не смог открыть PosterBoard","LaunchServices could not open PosterBoard"))
}
}
}
if !model.busy && model.status != "готово" {
HStack(spacing: 8) {
Circle()
.fill(model.status == "Hotd0g подключён" ? Color.green : accentColor)
.frame(width: 7, height: 7)
Text(model.localizedStatus)
.nimeFont(size: 10, weight: .medium, design: .rounded)
.foregroundStyle(.secondary)
.nimeOpacityContentTransition()
Spacer()
Button(L("Диагностика","Diagnostics")) {
haptic(.light)
activeTool = .settings
settingsSection = .engine
}
.nimeFont(size: 10, weight: .semibold, design: .rounded)
.foregroundStyle(readableAccentText)
}
.padding(.horizontal, 3)
}
Spacer(minLength: 10)
}
.frame(maxWidth: 720, alignment: .leading)
.frame(maxWidth: .infinity, alignment: .center)
.padding(.horizontal, 20)
.padding(.top, floatingHeaderClearance + 10)
}
.nimeTransparentScrollSurface()
.safeAreaInset(edge: .bottom, spacing: 0) {
Color.clear.frame(height: bottomScrollClearance).accessibilityHidden(true)
}
}
}
