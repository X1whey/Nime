import SwiftUI
import UIKit
import Combine

struct ContentView: View {
@Environment(\.accessibilityReduceMotion) var reduceMotion
@Environment(\.colorScheme) var colorScheme
@StateObject var model = AppModel()
@StateObject var themeManager = ThemeManager()
@State var showImporter = false
@State var showPasscodeImporter = false
@State var passcodeScreenMode: PasscodeScreenMode = .apply
@StateObject var passcodeEditor = PasscodeThemeEditorModel()
@State var selectedTab: MainTab = .tools
@State var activeTool: ToolPage?
@State var navHistory: [NIMENavigationLocation] = []
@State var lastToolsTabTap = Date.distantPast
@State var helpInfo: TweakInfo?
@StateObject var helpNavigator = HelpNavigator()
@State var settingsSection: SettingsSection = .general
@StateObject var backupWallet = WalletTweaksModel()
@StateObject var backupStatusBar = StatusBarTweaksModel()
@State var showResetConfirmation = false
@State var logCopyConfirmation: String? = nil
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
var tabSelection: Binding<MainTab> {
Binding(
get: { selectedTab },
set: { tab in
if tab == .tools {
handleToolsTabTap()
} else {
selectMainTab(tab)
}
}
)
}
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
TabView(selection: tabSelection) {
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
settingsScreen
.modifier(TransparentTabPage())
.tabItem {
Label(L("Настройки", "Settings"), systemImage: "gearshape.fill")
.accessibilityIdentifier("tab-settings")
}
.tag(MainTab.settings)
}
.frame(maxWidth: .infinity, maxHeight: .infinity)
.background(Color.clear)
.modifier(TransparentTabBarBackground())
.tint(accentColor)
}
.overlay(alignment: .top) {
header
.padding(.horizontal, 20)
.padding(.top, 8)
.alert(L("Hotd0g не запустился","Hotd0g failed to start"), isPresented: $model.showHotd0gErrorAlert) {
Button(L("Повторить","Retry")) {
haptic(.light)
model.autoConnectHotd0g(force: true)
}
Button("OK", role: .cancel) { }
} message: {
Text(model.hotd0gErrorDetail)
}
.allowsHitTesting(true)
.zIndex(10)
}
.background {
NIMETabTapCatcher(onToolsTabTap: { handleToolsTabTap() })
.frame(width: 1, height: 1)
.allowsHitTesting(false)
.accessibilityHidden(true)
}
.background {
ThemeBackground(accent: accentColor)
.ignoresSafeArea(.all)
.allowsHitTesting(false)
.accessibilityHidden(true)
.accessibilityIdentifier("theme-background-layer")
}
.background {
Color.clear
.frame(width: 1, height: 1)
.sheet(isPresented: $showPasscodeImporter) {
TendiesDocumentPicker { selection in
showPasscodeImporter = false
DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) {
switch selection {
case .selected(let url):
passcodeScreenMode = .apply
model.inspectPasscodeTheme(archive: url, editor: passcodeEditor)
case .failed(let error): model.passcodeSummary = L("Не удалось открыть тему: \(error.localizedDescription)", "Could not open the theme: \(error.localizedDescription)")
case .cancelled: break
}
}
}
.ignoresSafeArea()
}
}
.frame(maxWidth: .infinity, maxHeight: .infinity)
.id(AppLanguage.current.rawValue)
.tint(accentColor)
.animation(NIMEAnimation.spring(reduceMotion: reduceMotion), value: model.busy)
.animation(NIMEAnimation.ease(reduceMotion: reduceMotion, baseDuration: 0.28), value: model.importedName)
.environmentObject(themeManager)
.environmentObject(helpNavigator)
.modifier(NIMEHaptics(event: hapticEvent, trigger: hapticTrigger))
.sheet(isPresented: $showImporter) {
TendiesDocumentPicker { selection in
showImporter = false
DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) {
switch selection {
case .selected(let url): model.take(file: url)
case .failed(let error):
model.summary = L("Не удалось открыть файл: \(error.localizedDescription)", "Could not open the file: \(error.localizedDescription)")
model.append(L("выбор файла: \(error.localizedDescription)", "file selection: \(error.localizedDescription)"))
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
navHistory.removeAll()
}
}
.onReceive(NotificationCenter.default.publisher(for: .nimeBackupsChanged)) { _ in
model.refreshBackupAvailability()
backupWallet.objectWillChange.send()
backupStatusBar.objectWillChange.send()
}
.onChange(of: hasAnyBackup) { hasBackup in
if !hasBackup && selectedTab == .backups {
navHistory.removeAll()
selectedTab = .tools
}
}
.onAppear {
model.refreshBackupAvailability()
model.autoConnectHotd0g()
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
var header: some View {
GlassNavigation(
isBusy: model.busy,
isReady: model.engineConnected,
tint: accentColor,
onBack: (selectedTab == .tools && activeTool != nil) ? { closeTool() } : nil
)
.onChange(of: helpNavigator.info) { info in
    guard let info else { return }
    helpInfo = info
    openTool(.help)
    helpNavigator.info = nil
}
}
func showTool(_ tool: ToolPage?) {
withAnimation(NIMEAnimation.navigation(reduceMotion: reduceMotion)) {
activeTool = tool
}
}
func selectMainTab(_ tab: MainTab) {
guard tab != .tools else {
handleToolsTabTap()
return
}
guard selectedTab != tab || activeTool != nil else { return }
var reset = Transaction()
reset.disablesAnimations = true
withTransaction(reset) {
navHistory.removeAll()
activeTool = nil
}
withAnimation(NIMEAnimation.tab(reduceMotion: reduceMotion)) {
selectedTab = tab
}
selectionHaptic()
}
func openTool(_ tool: ToolPage) {
haptic(.light)
if activeTool != tool {
navHistory.append(NIMENavigationLocation(tab: .tools, tool: activeTool))
}
showTool(tool)
}
func openToolFromAnotherTab(_ tool: ToolPage) {
navHistory.removeAll()
withAnimation(NIMEAnimation.navigation(reduceMotion: reduceMotion)) {
selectedTab = .tools
activeTool = tool
}
}
func handleToolsTabTap() {
let now = Date()
if now.timeIntervalSince(lastToolsTabTap) < 0.25 { return }
lastToolsTabTap = now
if selectedTab != .tools {
var reset = Transaction()
reset.disablesAnimations = true
withTransaction(reset) {
navHistory.removeAll()
activeTool = nil
}
withAnimation(NIMEAnimation.tab(reduceMotion: reduceMotion)) {
selectedTab = .tools
}
selectionHaptic()
return
}
guard activeTool != nil else { return }
selectionHaptic()
if let previous = navHistory.popLast() {
showTool(previous.tool)
} else {
showTool(nil)
}
}
func closeTool() {
handleToolsTabTap()
}
func closePasscodeCatalog() {
if let previous = navHistory.popLast() {
showTool(previous.tool)
} else {
showTool(.passcode)
}
}
@ViewBuilder
var toolsTabContent: some View {
ZStack(alignment: .topLeading) {
if let tool = activeTool {
toolDetail(tool)
.id(tool)
.transition(.asymmetric(
insertion: .opacity,
removal: .opacity
))
} else {
toolsHome
.transition(.asymmetric(
insertion: .opacity,
removal: .opacity
))
}
}
.animation(NIMEAnimation.ease(reduceMotion: reduceMotion, baseDuration: 0.2), value: activeTool)
}
@ViewBuilder
func toolDetail(_ tool: ToolPage) -> some View {
switch tool {
case .wallpapers: homeScreen
case .passcode:
passwordsScreen
case .passcodeCatalog:
    PasscodeCatalogView(
        topInset: floatingHeaderClearance,
        accentColor: accentColor,
        onPickArchive: { url in
            model.inspectPasscodeTheme(archive: url, editor: passcodeEditor)
            closePasscodeCatalog()
        },
        onClose: { closePasscodeCatalog() }
    )
case .tweaks:
        TweaksView(
            topInset: floatingHeaderClearance,
            onOpenWallpapers: { openTool(.wallpapers) },
            onOpenPasswords: { openTool(.passcode) },
            onOpenHomeScreen: { openTool(.homeScreen) },
            onOpenWallet: { openTool(.wallet) },
            onOpenStatusBar: { openTool(.statusBar) },
            onOpenCommunityWallpapers: { openTool(.communityWallpapers) },
            onOpenOperationLog: { openTool(.operationLog) },
            onOpenInspector: { openTool(.inspector) },
            onOpenWiFiShare: { openTool(.wifiShare) },
            onOpenGestalt: { openTool(.gestalt) },
            onOpenHelp: { info in helpInfo = info; openTool(.help) }
        )
    case .communityWallpapers:
        CommunityWallpapersView(
            model: model,
            accentColor: accentColor,
            onImportFile: { showImporter = true }
        )
    case .homeScreen:
        HomeScreenView(topInset: floatingHeaderClearance)
    case .wallet:
        WalletScreen(topInset: floatingHeaderClearance, model: backupWallet)
    case .statusBar:
        FacetStatusBarScreen(topInset: floatingHeaderClearance)
    case .operationLog:
        OperationLogScreen(topInset: floatingHeaderClearance)
    case .inspector:
        IPAInspectorView(onClose: { openTool(.tweaks) })
    case .wifiShare:
        WiFiShareView(topInset: floatingHeaderClearance, onClose: { openTool(.tweaks) })
    case .gestalt:
        GestaltEditorView(topInset: floatingHeaderClearance, onClose: { openTool(.tweaks) })
    case .help:
        TweakHelpScreen(info: helpInfo ?? TweakInfo(id: "help", title: "", whatItDoes: "", whatChanges: "", supportedVersions: "", risk: .low, howToUndo: ""), topInset: floatingHeaderClearance)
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
Text(L("Обои, темы код-пароля и твики в одном месте", "Wallpapers, passcode themes and tweaks in one place"))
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
toolLink(.tweaks, icon: "wand.and.stars", detail: L("Рабочий стол, Wallet и статус-бар", "Home screen, Wallet and status bar"))
}
}
.accessibilityIdentifier("tools-section-appearance")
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