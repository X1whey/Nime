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
}
}
var passwordsScreen: some View {
    ZStack {
        passcodeApplyScreen
        if passcodeScreenMode == .editor {
            VStack(spacing: 0) {
                Spacer(minLength: 0)
                Capsule()
                    .fill(.white.opacity(0.28))
                    .frame(width: 44, height: 5)
                    .padding(.top, 8)
                PasscodeThemeEditorView(
                    editor: passcodeEditor,
                    model: model,
                    accentColor: accentColor,
                    onImportTheme: {
                        passcodeScreenMode = .apply
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
                            showPasscodeImporter = true
                        }
                    },
                    onOpenArchive: { url in
                        passcodeScreenMode = .apply
                        model.inspectPasscodeTheme(archive: url)
                    },
                    onClose: {
                        passcodeScreenMode = .apply
                    }
                )
                .frame(maxHeight: UIScreen.main.bounds.height * 0.9)
            }
            .ignoresSafeArea()
            .transition(.move(edge: .bottom))
            .animation(.easeInOut(duration: 0.22), value: passcodeScreenMode)
        }
    }
}
var passcodeApplyScreen: some View {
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
GlassButton(prominent: passcodeScreenMode == .apply, transparent: passcodeScreenMode != .apply) {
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
        GlassButton(prominent: passcodeScreenMode == .editor, transparent: passcodeScreenMode != .editor) {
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
.animation(reduceSectionAnimations ? nil : NIMEAnimation.ease(reduceMotion: reduceMotion), value: settingsSection)
Group {
if settingsSection == .customization {
customizationSettings.transition(.opacity)
} else if settingsSection == .engine {
engineSettings.transition(.opacity)
} else if settingsSection == .about {
aboutSettings.transition(.opacity)
} else {
generalSettings.transition(.opacity)
}
}
.animation(reduceSectionAnimations ? nil : NIMEAnimation.ease(reduceMotion: reduceMotion), value: settingsSection)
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
GlassCard(surface: .quiet) {
VStack(alignment: .leading, spacing: 17) {
settingHeading(L("СТЕКЛО", "GLASS"), symbol: "cube.fill")
settingToggle(L("Стекло в карточках", "Glass in cards"), subtitle: L("Панели и карточки на жидком стекле (iOS 26+)", "Panels and cards use Liquid Glass (iOS 26+)"), icon: "rectangle.stack.fill", isOn: $glassCardsEnabled)
settingsDivider
settingToggle(L("Стекло в кнопках и чипах", "Glass in controls"), subtitle: L("Контролы и пилюли на стекле", "Buttons and chips on glass"), icon: "hand.tap.fill", isOn: $glassControlsEnabled)
settingsDivider
customizationSlider(
title: L("Интенсивность акцента", "Glass tint intensity"),
subtitle: L("Насколько сильно стекло реагирует цветом интерфейса", "How strongly glass reflects the interface color"),
symbol: "color.swatch.fill",
value: $glassTintIntensity,
range: 0...1,
identifier: "glass-tint-intensity-slider"
)
settingsDivider
settingToggle(L("Уменьшать анимации", "Reduce animations"), subtitle: L("Меньше переходов и движения в интерфейсе", "Fewer transitions and motion in the interface"), icon: "slowmo", isOn: $reduceSectionAnimations)
}
}
}
}
private var aboutVersionText: String {
    let build = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "—"
    return "NIME · iOS \(UIDevice.current.systemVersion) · BUILD \(build)"
}

var generalSettings: some View {
VStack(alignment: .leading, spacing: 17) {
GlassCard {
VStack(spacing: 0) {
settingToggle(L("Тактильный отклик","Haptic feedback"), subtitle: L("Лёгкая вибрация кнопок","Light vibration on buttons"), icon: "waveform", isOn: $hapticsEnabled)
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
utilityRow(title: L("Скопировать журнал","Copy log"), detail: L("В буфер обмена для отправки в поддержку","Copy to clipboard for support"), icon: "doc.on.doc.fill", tint: accentColor, accessibilityID: "copy-log-button") {
haptic(.light)
UIPasteboard.general.string = model.logText
model.append(L("журнал скопирован в буфер обмена","log copied to clipboard"))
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
var aboutSettings: some View {
VStack(alignment: .leading, spacing: 17) {
GlassCard(surface: .quiet) {
VStack(alignment: .leading, spacing: 13) {
settingHeading(L("О ПРИЛОЖЕНИИ", "ABOUT"), symbol: "info.circle.fill")
Text(L("NIME — кастомизация iPhone через Hotd0g: обои PosterBoard, темы код-пароля, карты Wallet, статус-бар и другие инструменты.", "NIME is iPhone customization with Hotd0g: PosterBoard wallpapers, passcode themes, Wallet cards, status bar and more."))
.nimeFont(size: 13, weight: .medium, design: .rounded)
.foregroundStyle(.secondary)
.lineSpacing(2)
.fixedSize(horizontal: false, vertical: true)
settingsDivider
externalLinkRow(
title: L("Telegram автора", "Author Telegram"),
detail: "@clugg",
icon: "paperplane.fill",
url: URL(string: "https://t.me/clugg")!,
accessibilityID: "about-telegram-link"
)
settingsDivider
Text(aboutVersionText)
.nimeFont(size: 10, weight: .semibold, design: .rounded)
.foregroundStyle(.secondary)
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

private struct PasscodeEditorSheetStyle: ViewModifier {
@ViewBuilder
func body(content: Content) -> some View {
if #available(iOS 16.0, *) {
    content
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
} else {
content
}
}
}

extension View {
func passcodeEditorSheetStyle() -> some View {
modifier(PasscodeEditorSheetStyle())
}
}
