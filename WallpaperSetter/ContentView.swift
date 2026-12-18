import SwiftUI
import UIKit
import Combine
import LocalAuthentication

struct ContentView: View {
@Environment(\.accessibilityReduceMotion) var reduceMotion
@Environment(\.colorScheme) var colorScheme
@Environment(\.scenePhase) var scenePhase
@StateObject var model = AppModel()
@StateObject var themeManager = ThemeManager()
@State var showImporter = false
@State var showPasscodeImporter = false
@State var passcodeScreenMode: PasscodeScreenMode = .apply
@StateObject var passcodeEditor = PasscodeThemeEditorModel()
@State var selectedTab: MainTab = .tools
@State var activeTool: ToolPage?
@State var toolSwipeProgress: CGFloat = 0
@State var isInteractiveToolClose = false
@State var settingsSection: SettingsSection = .general
@StateObject var backupWallet = WalletTweaksModel()
@StateObject var backupStatusBar = StatusBarTweaksModel()
@State var showResetConfirmation = false
@State var showClearAllWallpapersConfirmation = false
@State var hapticTrigger = 0
@State var hapticEvent = NIMEHapticEvent.light
@Environment(\.dynamicTypeSize) var dynamicTypeSize
@Environment(\.verticalSizeClass) var verticalSizeClass
@AppStorage("backgroundWaveIntensity") var backgroundWaveIntensity = 0.82
@AppStorage("hapticsEnabled") var hapticsEnabled = true
@AppStorage("autoOpenPosterBoard") var autoOpenPosterBoard = true
@AppStorage("confirmReset") var confirmReset = true
@AppStorage("saveLogs") var saveLogs = true
@AppStorage("glassCardsEnabled") var glassCardsEnabled = true
@AppStorage("glassControlsEnabled") var glassControlsEnabled = true
@AppStorage("reduceSectionAnimations") var reduceSectionAnimations = false
@AppStorage("glassTintIntensity") var glassTintIntensity = 0.35
@AppStorage("faceIDEnabled") var faceIDEnabled = false
@State var isPasscodeUnlocked = false
var installEngine: InstallEngine { .hotd0g }
var accentColor: Color { themeManager.accentColor }
var customAccentBinding: Binding<Color> {
Binding(
get: { themeManager.accentColor },
set: { color in
withAnimation(NIMEAnimation.ease(reduceMotion: reduceMotion, baseDuration: 0.35)) {
themeManager.setAccent(color)
}
}
)
}
var customBrightnessBinding: Binding<Double> {
Binding(
get: { themeManager.customAccentBrightness },
set: { brightness in
withAnimation(NIMEAnimation.ease(reduceMotion: reduceMotion, baseDuration: 0.2)) {
themeManager.setAccentBrightness(brightness)
}
}
)
}
var readableAccentText: Color {
NIMEReadableTextColor.foreground(for: colorScheme)
}
var screenWidth: CGFloat { UIScreen.main.bounds.width }
var hasAnyBackup: Bool {
model.hasWallpaperBackup || model.hasPasscodeBackup || backupWallet.hasAnyBackup || backupStatusBar.store.hasBackup()
}
let bottomScrollClearance: CGFloat = 20
let pageSectionSpacing: CGFloat = 16
var floatingHeaderClearance: CGFloat {
if dynamicTypeSize.isAccessibilitySize { return verticalSizeClass == .compact ? 78 : 86 }
return verticalSizeClass == .compact ? 46 : 54
}
var body: some View {
ZStack(alignment: .top) {
TabView(selection: $selectedTab) {
toolsTabContent
.modifier(TransparentTabPage())
.tabItem {
Label(L("Инструменты", "Tools"), systemImage: "square.grid.2x2")
.accessibilityIdentifier("tab-tools")
}
.tag(MainTab.tools)
if hasAnyBackup {
backupsScreen
.modifier(TransparentTabPage())
.tabItem {
Label(L("Бэкапы", "Backups"), systemImage: "clock.arrow.circlepath")
.accessibilityIdentifier("tab-backups")
}
.tag(MainTab.backups)
}
aboutScreen
.modifier(TransparentTabPage())
.tabItem {
Label(L("О приложении", "About"), systemImage: "info.circle")
.accessibilityIdentifier("tab-about")
}
.tag(MainTab.about)
}
.frame(maxWidth: .infinity, maxHeight: .infinity)
.background(Color.clear)
.modifier(TransparentTabBarBackground())
.tint(accentColor)
.animation(NIMEAnimation.tab(reduceMotion: reduceMotion), value: selectedTab)
header
.padding(.horizontal, 20)
.padding(.top, 8)
.zIndex(2)
}
.overlay(alignment: .leading) {
if selectedTab == .tools && activeTool != nil {
NIMEEdgeSwipeBack(
onChanged: { progress in
guard activeTool != nil else { return }
toolSwipeProgress = progress
},
onEnded: { progress, velocityX in
handleToolSwipeEnded(progress: progress, velocityX: velocityX)
},
onCancelled: {
handleToolSwipeCancelled()
}
)
.frame(width: 20)
.frame(maxHeight: .infinity)
.accessibilityHidden(true)
}
}
.background {
ThemeBackground(accent: accentColor)
.ignoresSafeArea(.all)
.allowsHitTesting(false)
.accessibilityHidden(true)
.accessibilityIdentifier("theme-background-layer")
}
.frame(maxWidth: .infinity, maxHeight: .infinity)
.id(AppLanguage.current.rawValue)
.tint(accentColor)
.animation(NIMEAnimation.spring(reduceMotion: reduceMotion), value: model.busy)
.animation(NIMEAnimation.ease(reduceMotion: reduceMotion, baseDuration: 0.28), value: model.importedName)
.environmentObject(themeManager)
.modifier(NIMEHaptics(event: hapticEvent, trigger: hapticTrigger))
.sheet(isPresented: $showImporter) {
TendiesDocumentPicker { selection in
showImporter = false
DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) {
switch selection {
case .selected(let url): model.take(file: url)
case .failed(let error):
model.summary = "Не удалось открыть файл: \(error.localizedDescription)"
model.append("выбор файла: \(error.localizedDescription)")
case .cancelled: break
}
}
}
.ignoresSafeArea()
}
.sheet(isPresented: $showPasscodeImporter) {
TendiesDocumentPicker { selection in
showPasscodeImporter = false
DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) {
switch selection {
case .selected(let url):
passcodeScreenMode = .apply
model.inspectPasscodeTheme(archive: url)
case .failed(let error): model.passcodeSummary = "Не удалось открыть тему: \(error.localizedDescription)"
case .cancelled: break
}
}
}
.ignoresSafeArea()
}
.sheet(item: $passcodeEditor.exportItem) { item in
PasscodeShareSheet(items: item.urls)
}
.sheet(item: $model.wallpaperExportItem) { item in
PasscodeShareSheet(items: item.urls)
}
.alert(L("Открыть PosterBoard","Open PosterBoard"), isPresented: $model.showRefreshHelp) {
Button(L("Открыть PosterBoard","Open PosterBoard")) {
haptic(.light)
let opened = Engine.openPosterBoard()
model.append(opened ? L("PosterBoard открыт через LaunchServices","PosterBoard opened via LaunchServices") : L("LaunchServices не смог открыть PosterBoard","LaunchServices could not open PosterBoard"))
}
Button(L("Позже","Later"), role: .cancel) { }
} message: {
Text(L("После запуска закрой PosterBoard через переключатель приложений и открой галерею обоев на экране блокировки. Перезагрузка всего устройства не требуется","After launch, close PosterBoard from the app switcher and open the wallpaper gallery on the lock screen. A full restart is not needed."))
}
.confirmationDialog(L("Удалить обои, установленные приложением?","Delete wallpapers installed by this app?"), isPresented: $showResetConfirmation, titleVisibility: .visible) {
Button(L("Очистить галерею","Clear gallery"), role: .destructive) {
haptic(.heavy)
model.reset(engine: installEngine)
}
.accessibilityIdentifier("reset-confirm-button")
Button(L("Отмена","Cancel"), role: .cancel) { }
.accessibilityIdentifier("reset-cancel-button")
} message: {
Text(L("Будут удалены только дескрипторы, записанные этим приложением и сохранённые в его manifest. Системные и сторонние записи не из manifest останутся нетронутыми.","Only descriptors written by this app and stored in its manifest will be removed. System and third-party records will stay untouched."))
}
.onChange(of: selectedTab) { _ in
if selectedTab != .tools {
activeTool = nil
toolSwipeProgress = 0
}
selectionHaptic()
}
.onChange(of: activeTool) { tool in
if tool != .passcode { isPasscodeUnlocked = false }
}
.onChange(of: scenePhase) { phase in
if phase != .active { isPasscodeUnlocked = false }
}
.onReceive(NotificationCenter.default.publisher(for: .nimeBackupsChanged)) { _ in
model.refreshBackupAvailability()
backupWallet.objectWillChange.send()
backupStatusBar.objectWillChange.send()
}
.onChange(of: hasAnyBackup) { hasBackup in
if !hasBackup && selectedTab == .backups {
selectedTab = .tools
}
}
.onAppear {
model.refreshBackupAvailability()
}
.onChange(of: settingsSection) { _ in
selectionHaptic()
}
.onChange(of: saveLogs) { enabled in
if !enabled { UserDefaults.standard.removeObject(forKey: "savedLogs") }
}
.onChange(of: model.summary) { summary in
guard !summary.isEmpty else { return }
UIAccessibility.post(notification: .announcement, argument: summary)
}
}
func setFaceIDEnabled(_ enabled: Bool) {
if !enabled {
faceIDEnabled = false
isPasscodeUnlocked = false
return
}
let context = LAContext()
var error: NSError?
guard context.canEvaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, error: &error) else {
model.summary = L("Face ID недоступен на этом устройстве.", "Face ID is not available on this device.")
faceIDEnabled = false
return
}
context.evaluatePolicy(.deviceOwnerAuthenticationWithBiometrics,
                       localizedReason: L("Включить защиту тем код-пароля", "Enable passcode theme protection")) { success, authError in
DispatchQueue.main.async {
if success {
faceIDEnabled = true
isPasscodeUnlocked = true
model.summary = L("Защита Face ID включена.", "Face ID protection enabled.")
} else {
faceIDEnabled = false
model.summary = authError?.localizedDescription ?? L("Face ID не подтверждён.", "Face ID was not confirmed.")
}
}
}
}
func authenticateForPasscode() {
let context = LAContext()
var error: NSError?
guard context.canEvaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, error: &error) else {
model.summary = L("Face ID недоступен на этом устройстве.", "Face ID is not available on this device.")
return
}
context.evaluatePolicy(.deviceOwnerAuthenticationWithBiometrics,
                       localizedReason: L("Открыть темы код-пароля", "Open passcode themes")) { success, authError in
DispatchQueue.main.async {
if success {
isPasscodeUnlocked = true
} else {
isPasscodeUnlocked = false
model.summary = authError?.localizedDescription ?? L("Face ID не подтверждён.", "Face ID was not confirmed.")
}
}
}
}
var header: some View {
GlassNavigation(
title: "NIME",
subtitle: L("Студия кастомизации", "Customization studio"),
isBusy: model.busy,
isReady: model.engineConnected,
tint: accentColor,
onBack: (selectedTab == .tools && activeTool != nil) ? { closeTool() } : nil
)
}
func openTool(_ tool: ToolPage) {
haptic(.light)
isInteractiveToolClose = false
toolSwipeProgress = 0
withAnimation(NIMEAnimation.navigation(reduceMotion: reduceMotion)) {
activeTool = tool
}
}
func closeTool() {
selectionHaptic()
toolSwipeProgress = 0
withAnimation(NIMEAnimation.navigation(reduceMotion: reduceMotion)) {
activeTool = nil
}
}
func handleToolSwipeEnded(progress: CGFloat, velocityX: CGFloat) {
guard activeTool != nil else {
toolSwipeProgress = 0
return
}
let shouldClose = progress > 0.5 || velocityX > 800
if shouldClose {
withAnimation(NIMEAnimation.navigation(reduceMotion: reduceMotion)) {
toolSwipeProgress = 1
}
DispatchQueue.main.asyncAfter(deadline: .now() + 0.34) {
guard activeTool != nil else {
toolSwipeProgress = 0
return
}
isInteractiveToolClose = true
var transaction = Transaction()
transaction.disablesAnimations = true
withTransaction(transaction) {
activeTool = nil
toolSwipeProgress = 0
}
DispatchQueue.main.asyncAfter(deadline: .now() + 0.04) {
isInteractiveToolClose = false
}
}
} else {
withAnimation(NIMEAnimation.navigation(reduceMotion: reduceMotion)) {
toolSwipeProgress = 0
}
}
}
func handleToolSwipeCancelled() {
withAnimation(NIMEAnimation.navigation(reduceMotion: reduceMotion)) {
toolSwipeProgress = 0
}
}
@ViewBuilder
var toolsTabContent: some View {
ZStack(alignment: .topLeading) {
if let tool = activeTool {
if toolSwipeProgress > 0 {
toolsHome
.offset(x: -screenWidth * (1 - toolSwipeProgress) * 0.3)
.allowsHitTesting(false)
.accessibilityHidden(true)
}
toolDetail(tool)
.id(tool)
.offset(x: toolSwipeProgress * screenWidth)
.shadow(color: Color.black.opacity(Double(0.18 * toolSwipeProgress)), radius: 18, x: -6)
.transition(.asymmetric(
insertion: .move(edge: .trailing).combined(with: .opacity),
removal: .move(edge: .trailing).combined(with: .opacity)
))
} else {
toolsHome
.transition(isInteractiveToolClose ? .identity : .asymmetric(
insertion: .move(edge: .leading).combined(with: .opacity),
removal: .move(edge: .leading).combined(with: .opacity)
))
}
}
.animation((toolSwipeProgress > 0 || isInteractiveToolClose) ? nil : NIMEAnimation.navigation(reduceMotion: reduceMotion), value: activeTool)
}
@ViewBuilder
func toolDetail(_ tool: ToolPage) -> some View {
switch tool {
case .wallpapers: homeScreen
case .passcode:
passwordsScreen
case .tweaks:
TweaksView(
topInset: floatingHeaderClearance,
onOpenWallpapers: { openTool(.wallpapers) },
onOpenPasswords: { openTool(.passcode) }
)
case .journal: settingsScreen
case .settings: settingsScreen
}
}
var toolsHome: some View {
ScrollView(showsIndicators: false) {
VStack(alignment: .leading, spacing: pageSectionSpacing) {
VStack(alignment: .leading, spacing: 5) {
Text(L("ИНСТРУМЕНТЫ", "TOOLS"))
.nimeFont(size: 10, weight: .bold, design: .rounded)
.foregroundStyle(readableAccentText)
Text(L("Все инструменты", "All tools"))
.nimeFont(size: 34, weight: .bold)
.foregroundStyle(.primary)
Text(L("Обои, темы код-пароля, твики и настройки в одном месте", "Wallpapers, passcode themes, tweaks and settings in one place"))
.nimeFont(size: 14, weight: .medium, design: .rounded)
.foregroundStyle(.secondary)
.fixedSize(horizontal: false, vertical: true)
}
.padding(.top, 8)
GlassCard(surface: .featured) {
VStack(alignment: .leading, spacing: 0) {
settingHeading(L("ВНЕШНИЙ ВИД", "APPEARANCE"), symbol: "paintbrush.pointed.fill")
settingsDivider
toolLink(.wallpapers, icon: "photo.on.rectangle", detail: L(".tendies · импорт и установка обоев", ".tendies · import and install wallpapers"))
settingsDivider
toolLink(.passcode, icon: "circle.grid.3x3.fill", detail: L(".passthm · клавиши экрана блокировки", ".passthm · lock screen keypad"))
settingsDivider
toolLink(.tweaks, icon: "wand.and.stars", detail: L("Wallet, статус-бар, respring и другое", "Wallet, status bar, respring and more"))
}
}
.accessibilityIdentifier("tools-section-appearance")
GlassCard(surface: .quiet) {
VStack(alignment: .leading, spacing: 0) {
settingHeading(L("СИСТЕМА", "SYSTEM"), symbol: "gearshape.2.fill")
settingsDivider
toolLink(.settings, icon: "gearshape.fill", detail: L("Оформление, поведение и движок Hotd0g", "Appearance, behavior and Hotd0g engine"))
settingsDivider
toolLink(.journal, icon: "doc.text.fill", detail: L("История операций и копирование лога", "Operation history and copy log"))
}
}
.accessibilityIdentifier("tools-section-system")
Text(L("Все изменения выполняются через Hotd0g. Перед записью NIME сохраняет оригиналы в резервную копию.", "NIME performs every change through Hotd0g. Originals are backed up before writing."))
.nimeFont(size: 11, weight: .medium, design: .rounded)
.foregroundStyle(.secondary)
.fixedSize(horizontal: false, vertical: true)
.padding(.horizontal, 3)
}
.frame(maxWidth: 720, alignment: .leading)
.frame(maxWidth: .infinity, alignment: .center)
.padding(.horizontal, 20)
.padding(.top, floatingHeaderClearance + 10)
.padding(.bottom, 24)
}
.accessibilityIdentifier("tools-scroll-view")
.nimeTransparentScrollSurface()
.safeAreaInset(edge: .bottom, spacing: 0) {
Color.clear.frame(height: bottomScrollClearance).accessibilityHidden(true)
}
}
func toolLink(_ tool: ToolPage, icon: String, detail: String) -> some View {
Button {
openTool(tool)
} label: {
HStack(spacing: 12) {
Image(systemName: icon)
.nimeFont(size: 16, weight: .semibold)
.foregroundStyle(accentColor)
.frame(width: 26)
.accessibilityHidden(true)
VStack(alignment: .leading, spacing: 3) {
Text(tool.title)
.nimeFont(size: 14, weight: .semibold, design: .rounded)
.foregroundStyle(.primary)
Text(detail)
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
.accessibilityIdentifier("tool-link-\(tool.rawValue)")
}
}
