import SwiftUI
import UIKit

extension ContentView {
var engineSettings: some View {
VStack(alignment: .leading, spacing: pageSectionSpacing) {
GlassCard(surface: .featured) {
VStack(alignment: .leading, spacing: 14) {
settingHeading(L("СОСТОЯНИЕ HOTD0G","HOTD0G STATUS"), symbol: "bolt.horizontal.circle.fill")
HStack(spacing: 12) {
Image(systemName: model.busy ? "arrow.triangle.2.circlepath" : (model.status == "Hotd0g подключён" ? "checkmark.shield.fill" : "exclamationmark.shield.fill"))
.modifier(NIMEActivityRotation(isActive: model.busy))
.nimeSymbolContentTransition()
.nimeFont(size: 20, weight: .semibold)
.foregroundStyle(accentColor)
.frame(width: 44, height: 44)
.background(accentColor.opacity(0.14), in: RoundedRectangle(cornerRadius: 15, style: .continuous))
VStack(alignment: .leading, spacing: 4) {
Text(model.localizedStatus)
.nimeFont(size: 14, weight: .semibold, design: .rounded)
.foregroundStyle(.primary)
.nimeOpacityContentTransition()
Text(L("Hotd0g · проверка фактического доступа","Hotd0g · real access check"))
.nimeFont(size: 10, weight: .medium, design: .rounded)
.foregroundStyle(.secondary)
}
Spacer()
}
Text(model.connectionDetail)
.nimeFont(size: 11, weight: .medium, design: .rounded)
.foregroundStyle(model.engineConnected ? .secondary : readableAccentText)
.fixedSize(horizontal: false, vertical: true)
.accessibilityIdentifier("engine-connection-detail")
Text(L("Поддержка зависит от версии iOS, состояния устройства и наличия системного кэша. NIME проверяет доступ перед операцией и не считает неподтверждённый ответ успешным.","Support depends on the iOS version, device state and existing system cache. NIME checks access before each operation and does not treat an unconfirmed reply as success."))
.nimeFont(size: 11, weight: .medium, design: .rounded)
.foregroundStyle(.secondary)
.fixedSize(horizontal: false, vertical: true)
}
}
GlassButton(prominent: true) {
haptic(.light)
model.connect()
} label: {
HStack(spacing: 9) {
if model.busy {
ProgressView().tint(accentColor).transition(.opacity.combined(with: .scale))
} else {
Image(systemName: "bolt.fill").transition(.opacity.combined(with: .scale))
}
Text(model.busy ? L("Проверяю…","Checking…") : L("Проверить Hotd0g","Check Hotd0g"))
.nimeFont(size: 14, weight: .semibold)
.nimeOpacityContentTransition()
}
.frame(maxWidth: .infinity, minHeight: 50)
.contentShape(Capsule())
.animation(NIMEAnimation.spring(reduceMotion: reduceMotion), value: model.busy)
}
.disabled(model.busy)
.accessibilityIdentifier("engine-check-connection-button")
GlassCard(surface: .quiet) {
VStack(alignment: .leading, spacing: 11) {
settingHeading("POSTERBOARD", symbol: "rectangle.stack.fill")
Text(L("После установки обоев открой PosterBoard, закрой его через переключатель приложений и снова открой галерею обоев. Перезагрузка устройства обычно не требуется.","After applying wallpapers, open PosterBoard, close it from the app switcher and open the wallpaper gallery again. A full restart is usually not needed."))
.nimeFont(size: 11, weight: .medium, design: .rounded)
.foregroundStyle(.secondary)
.fixedSize(horizontal: false, vertical: true)
GlassButton {
haptic(.light)
let opened = Engine.openPosterBoard()
model.append(opened ? L("PosterBoard открыт через LaunchServices","PosterBoard opened via LaunchServices") : L("LaunchServices не смог открыть PosterBoard","LaunchServices could not open PosterBoard"))
} label: {
HStack(spacing: 8) {
Image(systemName: "arrow.up.right.square").foregroundStyle(accentColor).accessibilityHidden(true)
Text(L("Открыть PosterBoard","Open PosterBoard")).foregroundStyle(readableAccentText)
}
.nimeFont(size: 12, weight: .semibold, design: .rounded)
.padding(.horizontal, 12)
.padding(.vertical, 8)
}
}
}
if !model.logText.isEmpty {
GlassCard(surface: .quiet) {
VStack(alignment: .leading, spacing: 8) {
settingHeading(L("ПОСЛЕДНЯЯ ДИАГНОСТИКА","LATEST DIAGNOSTICS"), symbol: "waveform.path.ecg")
Text(model.logText.components(separatedBy: .newlines).last(where: { !$0.isEmpty }) ?? "—")
.nimeFont(size: 10, weight: .regular, design: .monospaced)
.foregroundStyle(.primary.opacity(0.86))
.lineLimit(3)
.fixedSize(horizontal: false, vertical: true)
.textSelection(.enabled)
}
}
}
}
}
var passwordsScreen: some View {
ScrollView(showsIndicators: false) {
VStack(alignment: .leading, spacing: pageSectionSpacing) {
pageTitle(L("Пароли","Passwords"), subtitle: L("Темы экрана ввода код-пароля","Passcode screen themes"))
GlassCard(surface: .featured) {
VStack(alignment: .leading, spacing: 13) {
settingHeading(L("ТЕМА КОД-ПАРОЛЯ","PASSCODE THEME"), symbol: "circle.grid.3x3.fill")
Text(L("Импортируй готовую тему .passthm или собери свою из фото. NIME проверит ZIP и PNG, затем запросит доступ Hotd0g только к найденному кэшу TelephonyUI.","Import a ready .passthm theme or build your own from a photo. NIME validates ZIP and PNG, then requests Hotd0g access only to the detected TelephonyUI cache."))
.nimeFont(size: 12, weight: .medium, design: .rounded)
.foregroundStyle(.secondary)
.fixedSize(horizontal: false, vertical: true)
Text(L("Сначала открой системный экран ввода код-пароля, чтобы iOS создала кэш клавиш, затем вернись сюда. NIME меняет только существующие файлы клавиш и подтверждает установку проверкой содержимого.","First open the system passcode screen so iOS creates the key cache, then return here. NIME changes only existing key files and confirms installation by verifying content."))
.nimeFont(size: 11, weight: .medium, design: .rounded)
.foregroundStyle(.secondary)
.fixedSize(horizontal: false, vertical: true)
HStack(spacing: 10) {
GlassButton(prominent: passcodeScreenMode == .apply) {
haptic(.light)
passcodeScreenMode = .apply
showPasscodeImporter = true
} label: {
Label(L("Готовая тема","Ready theme"), systemImage: "square.and.arrow.down")
.foregroundStyle(.white)
.nimeFont(size: 12, weight: .semibold)
.frame(maxWidth: .infinity, minHeight: 44)
}
.tint(passcodeScreenMode == .apply ? accentColor : .secondary)
.disabled(model.busy)
.accessibilityIdentifier("passcode-theme-import-button")
GlassButton(prominent: passcodeScreenMode == .editor) {
haptic(.light)
passcodeScreenMode = .editor
} label: {
Label(L("Редактор","Editor"), systemImage: "slider.horizontal.3")
.foregroundStyle(.white)
.nimeFont(size: 12, weight: .semibold)
.frame(maxWidth: .infinity, minHeight: 44)
}
.tint(passcodeScreenMode == .editor ? accentColor : .secondary)
.disabled(model.busy)
.accessibilityIdentifier("passcode-theme-editor-button")
}
if passcodeScreenMode == .apply {
if let preview = model.passcodePreview {
VStack(alignment: .leading, spacing: 12) {
Text(preview.archiveName)
.nimeFont(size: 13, weight: .semibold)
.foregroundStyle(.primary)
.lineLimit(2)
Text(L("TelephonyUI-\(preview.version) · файлов: \(preview.fileCount) · клавиш: \(preview.keys.count)", "TelephonyUI-\(preview.version) · files: \(preview.fileCount) · keys: \(preview.keys.count)"))
.nimeFont(size: 11, weight: .medium, design: .rounded)
.foregroundStyle(.secondary)
PasscodeThemePreviewView(keys: preview.keys)
GlassButton(prominent: true) {
haptic(.light)
model.applyLoadedPasscodeTheme()
} label: {
Label(L("Применить тему", "Apply theme"), systemImage: "checkmark.circle.fill")
.nimeFont(size: 13, weight: .semibold)
.frame(maxWidth: .infinity, minHeight: 48)
}
.disabled(model.busy)
.accessibilityIdentifier("passcode-theme-apply-button")
GlassButton {
haptic(.light)
passcodeEditor.adopt(keys: preview.keys)
passcodeScreenMode = .editor
} label: {
Label(L("Изменить в редакторе", "Edit in editor"), systemImage: "slider.horizontal.3")
.nimeFont(size: 12, weight: .semibold)
.frame(maxWidth: .infinity, minHeight: 42)
}
.disabled(model.busy)
.accessibilityIdentifier("passcode-theme-edit-button")
GlassButton {
haptic(.light)
model.clearPasscodePreview()
} label: {
Label(L("Выгрузить тему", "Unload theme"), systemImage: "xmark.circle")
.nimeFont(size: 12, weight: .semibold)
.frame(maxWidth: .infinity, minHeight: 42)
}
.disabled(model.busy)
.accessibilityIdentifier("passcode-theme-clear-button")
}
.padding(.top, 2)
}
if !model.passcodeSummary.isEmpty {
Text(model.passcodeSummary)
.nimeFont(size: 11, weight: .medium, design: .rounded)
.foregroundStyle(readableAccentText)
.fixedSize(horizontal: false, vertical: true)
.accessibilityIdentifier("passcode-theme-status")
}
}
}
}
PasscodeThemeEditorView(
editor: passcodeEditor,
model: model,
accentColor: accentColor,
onImportTheme: {
DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
showPasscodeImporter = true
}
},
onOpenArchive: { url in
model.inspectPasscodeTheme(archive: url)
},
onClose: { }
)
if !model.passcodeSummary.isEmpty {
Text(model.passcodeSummary)
.nimeFont(size: 11, weight: .medium, design: .rounded)
.foregroundStyle(readableAccentText)
.fixedSize(horizontal: false, vertical: true)
.padding(.horizontal, 4)
.accessibilityIdentifier("passcode-theme-status")
}
}
Text(L("После установки темы вернуть оригиналы и тему Apple можно во вкладке «Бэкапы».", "After installing a theme, restore originals and the Apple theme in the Backups tab."))
.nimeFont(size: 12, weight: .medium, design: .rounded)
.foregroundStyle(.secondary)
.fixedSize(horizontal: false, vertical: true)
.padding(.horizontal, 3)
}
.frame(maxWidth: 720, alignment: .leading)
.frame(maxWidth: .infinity, alignment: .center)
.padding(.horizontal, 20)
.padding(.top, floatingHeaderClearance)
}
.accessibilityIdentifier("passwords-scroll-view")
.nimeTransparentScrollSurface()
.safeAreaInset(edge: .bottom, spacing: 0) {
Color.clear.frame(height: bottomScrollClearance).accessibilityHidden(true)
}
}
var settingsScreen: some View {
ScrollView(showsIndicators: false) {
VStack(alignment: .leading, spacing: pageSectionSpacing) {
pageTitle(L("Настройки","Settings"), subtitle: settingsSection == .engine ? L("Диагностика и управление Hotd0g","Hotd0g diagnostics and control") : L("Подстрой приложение под себя","Tune the app to your taste"))
Picker(L("Раздел настроек","Settings section"), selection: $settingsSection) {
ForEach(SettingsSection.allCases) { section in
Text(section.title)
.nimeFont(size: 12, weight: .semibold, design: .rounded)
.tag(section)
.accessibilityIdentifier("settings-section-\(section.id)")
}
}
.pickerStyle(.segmented)
.accessibilityIdentifier("settings-section-picker")
.animation(NIMEAnimation.ease(reduceMotion: reduceMotion), value: settingsSection)
Group {
if settingsSection == .customization {
customizationSettings.transition(.opacity)
} else if settingsSection == .engine {
engineSettings.transition(.opacity)
} else {
generalSettings.transition(.opacity)
}
}
.animation(NIMEAnimation.ease(reduceMotion: reduceMotion), value: settingsSection)
}
.frame(maxWidth: 720, alignment: .leading)
.frame(maxWidth: .infinity, alignment: .center)
.padding(.horizontal, 20)
.padding(.top, floatingHeaderClearance)
}
.accessibilityIdentifier("settings-scroll-view")
.nimeTransparentScrollSurface()
.safeAreaInset(edge: .bottom, spacing: 0) {
Color.clear.frame(height: bottomScrollClearance).accessibilityHidden(true)
}
}
var customizationSettings: some View {
VStack(alignment: .leading, spacing: 17) {
GlassCard(surface: .featured) {
VStack(alignment: .leading, spacing: 15) {
settingHeading(L("ЦВЕТ ИНТЕРФЕЙСА","INTERFACE COLOR"), symbol: "paintpalette.fill")
ColorPicker(selection: customAccentBinding, supportsOpacity: false) {
VStack(alignment: .leading, spacing: 3) {
Text(L("Любой цвет", "Any color"))
.nimeFont(size: 14, weight: .semibold, design: .rounded)
.foregroundStyle(.primary)
Text(L("Нажми на круг и выбери цвет. Палитра фона и стекла построится из него.", "Tap the circle and pick a color. The background and glass palette is built from it."))
.nimeFont(size: 11, weight: .medium, design: .rounded)
.foregroundStyle(.secondary)
.fixedSize(horizontal: false, vertical: true)
}
}
.accessibilityLabel(L("Цвет интерфейса", "Interface color"))
.accessibilityIdentifier("custom-accent-color-picker")
if themeManager.hasCustomAccent {
Text("\(themeManager.customAccentHex ?? "") · " + L("цвет сразу применяется ко всему интерфейсу", "color applies to the whole interface immediately"))
.nimeFont(size: 10, weight: .medium, design: .monospaced)
.foregroundStyle(.secondary)
.accessibilityIdentifier("custom-accent-hex")
customizationSlider(
title: L("Яркость цвета","Color brightness"),
subtitle: L("Настрой светлоту, не меняя выбранный тон","Adjust lightness without changing the hue"),
symbol: "sun.max.fill",
value: customBrightnessBinding,
range: 0.35...1.0,
identifier: "custom-accent-brightness-slider"
)
Button(L("Вернуть системный синий","Restore system blue")) {
haptic(.light)
withAnimation(NIMEAnimation.ease(reduceMotion: reduceMotion, baseDuration: 0.35)) {
themeManager.resetAccent()
}
}
.nimeFont(size: 12, weight: .semibold, design: .rounded)
.foregroundStyle(readableAccentText)
.tint(accentColor)
.accessibilityIdentifier("reset-custom-accent-button")
} else {
Text(L("Сейчас выбран системный синий из палитры Apple.", "Currently using Apple's system blue."))
.nimeFont(size: 11, weight: .medium, design: .rounded)
.foregroundStyle(.secondary)
.fixedSize(horizontal: false, vertical: true)
}
}
}
GlassCard(surface: .quiet) {
VStack(alignment: .leading, spacing: 17) {
settingHeading(L("ОФОРМЛЕНИЕ","APPEARANCE"), symbol: "paintbrush.pointed")
customizationSlider(
title: L("Интенсивность волн","Wave intensity"),
subtitle: L("Яркость цветных световых лент фона","Brightness of colored background light ribbons"),
symbol: "water.waves",
value: $backgroundWaveIntensity,
range: 0.0...1.0,
identifier: "background-wave-intensity-slider"
)
}
}
}
}
var faceIDLockScreen: some View {
VStack(spacing: 16) {
Spacer(minLength: 40)
ZStack {
Circle().fill(accentColor.opacity(0.14)).frame(width: 92, height: 92)
Image(systemName: "faceid")
.nimeFont(size: 44, weight: .semibold)
.foregroundStyle(accentColor)
}
Text(L("Темы код-пароля защищены", "Passcode themes are protected"))
.nimeFont(size: 21, weight: .bold, design: .rounded)
.foregroundStyle(.primary)
Text(L("Подтверди личность, чтобы открыть редактор и применить тему.", "Confirm your identity to open the editor and apply a theme."))
.nimeFont(size: 13, weight: .medium, design: .rounded)
.foregroundStyle(.secondary)
.multilineTextAlignment(.center)
.fixedSize(horizontal: false, vertical: true)
.padding(.horizontal, 12)
GlassButton(prominent: true) {
haptic(.light)
authenticateForPasscode()
} label: {
Label(L("Открыть с Face ID", "Open with Face ID"), systemImage: "faceid")
.nimeFont(size: 14, weight: .semibold)
.frame(minWidth: 220, minHeight: 48)
}
.accessibilityIdentifier("faceid-unlock-button")
if !model.summary.isEmpty {
Text(model.summary)
.nimeFont(size: 11, weight: .medium, design: .rounded)
.foregroundStyle(.secondary)
.multilineTextAlignment(.center)
.fixedSize(horizontal: false, vertical: true)
.padding(.horizontal, 24)
}
Spacer(minLength: 40)
}
.frame(maxWidth: .infinity, maxHeight: .infinity)
.padding(.top, floatingHeaderClearance)
.onAppear {
if faceIDEnabled && !isPasscodeUnlocked { authenticateForPasscode() }
}
}
var generalSettings: some View {
VStack(alignment: .leading, spacing: 17) {
GlassCard {
VStack(spacing: 0) {
settingToggle(L("Тактильный отклик","Haptic feedback"), subtitle: L("Лёгкая вибрация кнопок","Light vibration on buttons"), icon: "waveform", isOn: $hapticsEnabled)
settingsDivider
settingToggle(L("Защита Face ID","Face ID protection"), subtitle: L("По желанию. Запрашивать Face ID перед входом в темы код-пароля","Optional. Ask for Face ID before opening passcode themes"), icon: "faceid", isOn: Binding(get: { faceIDEnabled }, set: { setFaceIDEnabled($0) }))
settingsDivider
settingToggle(L("Открыть PosterBoard после установки","Open PosterBoard after install"), subtitle: L("Предложить перейти к системным обоям","Offer to open the system wallpaper gallery"), icon: "rectangle.stack.fill", isOn: $autoOpenPosterBoard)
settingsDivider
settingToggle(L("Подтверждать очистку","Confirm clearing"), subtitle: L("Защита от случайного удаления","Protection against accidental deletion"), icon: "exclamationmark.shield.fill", isOn: $confirmReset)
settingsDivider
settingToggle(L("Сохранять журнал","Save log"), subtitle: L("Хранить диагностику между запусками","Keep diagnostics between launches"), icon: "doc.text.fill", isOn: $saveLogs)
}
}
GlassCard(surface: .quiet) {
VStack(alignment: .leading, spacing: 13) {
settingHeading(L("УТИЛИТЫ","UTILITIES"), symbol: "wrench.and.screwdriver.fill")
utilityRow(title: L("Удалить все обои","Delete all wallpapers"), detail: L("Включая системные Apple и сторонние","Including Apple system and third-party wallpapers"), icon: "trash.fill", tint: Color(red: 1, green: 0.35, blue: 0.42), accessibilityID: "clear-all-wallpapers-button") {
haptic(.light)
showClearAllWallpapersConfirmation = true
}
.confirmationDialog(L("Удалить вообще все обои?","Delete absolutely all wallpapers?"), isPresented: $showClearAllWallpapersConfirmation, titleVisibility: .visible) {
Button(L("Удалить все, включая системные Apple","Delete all, including Apple system wallpapers"), role: .destructive) {
haptic(.heavy)
model.resetAllWallpapers(engine: installEngine)
}
.accessibilityIdentifier("clear-all-wallpapers-confirm-button")
Button(L("Отмена","Cancel"), role: .cancel) { }
} message: {
Text(L("Это удалит все распознанные дескрипторы из хранилищ PosterBoard: NIME, сторонних приложений и системные/заводские Apple. Записи не входят в резервную копию NIME; восстановление может потребовать обновления iOS. Продолжайте только если готовы потерять их.","This deletes all recognized descriptors from PosterBoard storage: NIME, third-party apps and Apple system/factory records. They are not included in NIME backups; recovery may require updating iOS. Continue only if you accept losing them."))
}
settingsDivider
utilityRow(title: L("Очистить журнал","Clear log"), detail: L("Удалить сохранённую диагностику","Delete saved diagnostics"), icon: "trash.slash.fill", tint: Color(red: 1, green: 0.48, blue: 0.50)) {
haptic(.light)
model.clearLogs()
}
}
}
}
}
func customizationSlider(
title: String,
subtitle: String,
symbol: String,
value: Binding<Double>,
range: ClosedRange<Double>,
identifier: String
) -> some View {
VStack(alignment: .leading, spacing: 7) {
HStack(spacing: 9) {
Image(systemName: symbol)
.nimeFont(size: 14, weight: .semibold)
.foregroundStyle(accentColor)
.frame(width: 20)
Text(title)
.nimeFont(size: 13, weight: .semibold, design: .rounded)
.foregroundStyle(readableAccentText)
Spacer(minLength: 6)
Text("\(Int(value.wrappedValue * 100))%")
.nimeFont(size: 11, weight: .semibold, design: .monospaced)
.foregroundStyle(readableAccentText.opacity(0.88))
.accessibilityHidden(true)
.accessibilityIdentifier("\(identifier)-value")
}
Text(subtitle)
.nimeFont(size: 11, weight: .medium, design: .rounded)
.foregroundStyle(.secondary)
.fixedSize(horizontal: false, vertical: true)
Slider(value: value, in: range)
.tint(accentColor)
.accessibilityLabel(Text(title))
.accessibilityValue(Text("\(Int(value.wrappedValue * 100)) процентов"))
.accessibilityHint(Text(subtitle))
.accessibilityIdentifier(identifier)
}
}
var logsScreen: some View {
ScrollView(showsIndicators: false) {
VStack(alignment: .leading, spacing: pageSectionSpacing) {
pageTitle(L("Журнал", "Session Log"), subtitle: L("Диагностика установки и PosterBoard","Installation and PosterBoard diagnostics"))
GlassCard {
ScrollView {
Text(model.logText.isEmpty ? L("Пока пусто. После проверки или установки здесь появится журнал.","Empty for now. The log will appear here after a check or installation.") : model.logText)
.nimeFont(size: 11, weight: .regular, design: .monospaced)
.foregroundStyle(.primary.opacity(0.86))
.frame(maxWidth: .infinity, alignment: .leading)
.textSelection(.enabled)
}
.nimeTransparentScrollSurface()
.frame(height: 420)
}
GlassButton {
haptic(.light)
UIPasteboard.general.string = model.logText
model.append(L("журнал скопирован в буфер обмена","log copied to clipboard"))
} label: {
HStack(spacing: 8) {
Image(systemName: "doc.on.doc.fill")
.foregroundStyle(accentColor)
.accessibilityHidden(true)
Text(L("Скопировать журнал","Copy log"))
.foregroundStyle(readableAccentText)
}
.nimeFont(size: 13, weight: .semibold, design: .rounded)
.frame(maxWidth: .infinity)
.frame(minHeight: 48)
}
.disabled(model.logText.isEmpty)
.accessibilityIdentifier("copy-log-button")
}
.frame(maxWidth: 720, alignment: .leading)
.frame(maxWidth: .infinity, alignment: .center)
.padding(.horizontal, 20)
.padding(.top, floatingHeaderClearance)
.padding(.bottom, 16)
}
.nimeTransparentScrollSurface()
.safeAreaInset(edge: .bottom, spacing: 0) {
Color.clear.frame(height: bottomScrollClearance).accessibilityHidden(true)
}
}
func pageTitle(_ title: String, subtitle: String) -> some View {
VStack(alignment: .leading, spacing: 5) {
Text(title)
.nimeFont(size: 34, weight: .bold)
.foregroundStyle(.primary)
.fixedSize(horizontal: false, vertical: true)
Text(subtitle)
.nimeFont(size: 15)
.foregroundStyle(.secondary)
.fixedSize(horizontal: false, vertical: true)
}
.padding(.top, 12)
.padding(.bottom, 8)
}
func settingHeading(_ title: String, symbol: String) -> some View {
HStack(spacing: 7) {
Image(systemName: symbol)
.foregroundStyle(accentColor)
Text(title)
.foregroundStyle(readableAccentText)
}
.nimeFont(size: 10, weight: .bold, design: .rounded)
}
func settingToggle(_ title: String, subtitle: String, icon: String, isOn: Binding<Bool>) -> some View {
GlassToggleRow(title: title, subtitle: subtitle, icon: icon, isOn: isOn, tint: accentColor)
}
var settingsDivider: some View {
Rectangle()
.fill(Color.primary.opacity(0.10))
.frame(height: 1)
.padding(.leading, 35)
}
func externalLinkRow(title: String, detail: String, icon: String, url: URL, accessibilityID: String) -> some View {
Link(destination: url) {
HStack(spacing: 12) {
Image(systemName: icon)
.nimeFont(size: 15, weight: .semibold)
.foregroundStyle(accentColor)
.frame(width: 23)
.accessibilityHidden(true)
VStack(alignment: .leading, spacing: 3) {
Text(title)
.nimeFont(size: 13, weight: .semibold, design: .rounded)
.foregroundStyle(.primary)
Text(detail)
.nimeFont(size: 10, weight: .medium, design: .rounded)
.foregroundStyle(.secondary)
}
Spacer()
Image(systemName: "arrow.up.right")
.nimeFont(size: 10, weight: .semibold)
.foregroundStyle(.tertiary)
.accessibilityHidden(true)
}
.contentShape(Rectangle())
.frame(minHeight: 46)
}
.buttonStyle(NIMEPressButtonStyle(scale: 0.98))
.accessibilityElement(children: .combine)
.accessibilityIdentifier(accessibilityID)
}
func utilityRow(title: String, detail: String, icon: String, tint: Color? = nil, accessibilityID: String? = nil, action: @escaping () -> Void) -> some View {
Button(action: action) {
HStack(spacing: 12) {
Image(systemName: icon)
.nimeFont(size: 16, weight: .semibold)
.foregroundStyle(tint ?? accentColor)
.frame(width: 23)
.accessibilityHidden(true)
VStack(alignment: .leading, spacing: 3) {
Text(title)
.nimeFont(size: 13, weight: .semibold, design: .rounded)
.foregroundStyle(.primary)
Text(detail)
.nimeFont(size: 10, weight: .medium, design: .rounded)
.foregroundStyle(.secondary)
}
Spacer()
Image(systemName: "chevron.right")
.nimeFont(size: 10, weight: .bold)
.foregroundStyle(.tertiary)
.accessibilityHidden(true)
}
.contentShape(Rectangle())
}
.buttonStyle(NIMEPressButtonStyle(scale: 0.98))
.accessibilityIdentifier(accessibilityID ?? "")
}
func smallAction(title: String, icon: String, tint: Color, accessibilityID: String? = nil, action: @escaping () -> Void) -> some View {
GlassButton(action: action) {
HStack(spacing: 8) {
Image(systemName: icon)
.nimeFont(size: 12, weight: .semibold)
.foregroundStyle(tint)
.accessibilityHidden(true)
Text(title)
.nimeFont(size: 11, weight: .semibold, design: .rounded)
.foregroundStyle(readableAccentText)
.lineLimit(1)
}
.frame(maxWidth: .infinity)
.frame(minHeight: 46)
}
.disabled(model.busy)
.accessibilityIdentifier(accessibilityID ?? "small-action-\(title)")
}
func selectionHaptic() {
guard hapticsEnabled else { return }
hapticEvent = .selection
hapticTrigger &+= 1
}
func haptic(_ style: UIImpactFeedbackGenerator.FeedbackStyle) {
guard hapticsEnabled else { return }
switch style {
case .light: hapticEvent = .light
case .heavy: hapticEvent = .heavy
default: hapticEvent = .medium
}
hapticTrigger &+= 1
}
}
