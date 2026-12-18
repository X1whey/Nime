import SwiftUI
import Combine
import UniformTypeIdentifiers
import UIKit

extension Notification.Name {
static let nimeBackupsChanged = Notification.Name("nimeBackupsChanged")
}

struct ImportedArchiveReference: Equatable {
let fileURL: URL
let displayName: String
}
enum ImportedArchivePersistence {
static let fileNameKey = "lastImportedArchiveFileName"
static let displayNameKey = "lastImportedArchiveDisplayName"
static func restore(
from defaults: UserDefaults = .standard,
documentsDirectory: URL,
fileManager: FileManager = .default
) -> ImportedArchiveReference? {
guard let name = defaults.string(forKey: fileNameKey), isSafeLeaf(name) else { return nil }
let root = documentsDirectory.standardizedFileURL.resolvingSymlinksInPath()
let candidate = documentsDirectory.appendingPathComponent(name, isDirectory: false)
.standardizedFileURL.resolvingSymlinksInPath()
guard candidate.deletingLastPathComponent() == root else { return nil }
var isDirectory: ObjCBool = false
guard fileManager.fileExists(atPath: candidate.path, isDirectory: &isDirectory), !isDirectory.boolValue,
let displayName = defaults.string(forKey: displayNameKey), !displayName.isEmpty else { return nil }
return ImportedArchiveReference(fileURL: candidate, displayName: displayName)
}
static func remember(_ fileURL: URL, displayName: String, in defaults: UserDefaults = .standard) {
let name = fileURL.lastPathComponent
guard isSafeLeaf(name), !displayName.isEmpty else { return }
defaults.set(name, forKey: fileNameKey)
defaults.set(displayName, forKey: displayNameKey)
}
static func clear(from defaults: UserDefaults = .standard) {
defaults.removeObject(forKey: fileNameKey)
defaults.removeObject(forKey: displayNameKey)
}
private static func isSafeLeaf(_ name: String) -> Bool {
!name.isEmpty && name != "." && name != ".." && !name.contains("/") && !name.contains("\\")
}
}
final class AppModel: ObservableObject {
@Published var logText = ""
@Published var busy = false
@Published var engineConnected = Engine.connected
@Published var status = "Hotd0g не подключён"
@Published var connectionDetail = "Запусти проверку подключения, чтобы увидеть причину и доступный маршрут."
@Published var importedName: String?
@Published var currentArchiveInstalled = false
@Published var hasWallpaperBackup = false
@Published var hasPasscodeBackup = false
@Published var summary = ""
@Published var showRefreshHelp = false
@Published var passcodeSummary = L("Поддерживаются архивы .passthm с проверенными PNG клавиш.","Supported: .passthm archives with validated key PNGs.")
@Published var passcodePreview: PasscodeThemeInstaller.Preview?
@Published var wallpaperExportItem: PasscodeExportItem?
var statusIsError: Bool {
["Hotd0g недоступен", "файл не поддерживается", "не вышло"].contains(status)
}
var localizedStatus: String {
switch status {
case "Hotd0g подключён": return L("Hotd0g подключён", "Hotd0g connected")
case "Hotd0g не подключён": return L("Hotd0g не подключён", "Hotd0g not connected")
case "Hotd0g недоступен": return L("Hotd0g недоступен", "Hotd0g unavailable")
case "готово": return L("готово", "done")
case "не вышло": return L("не вышло", "failed")
case "устанавливаю…": return L("устанавливаю…", "installing…")
case "подключаюсь…": return L("подключаюсь…", "connecting…")
case "файл выбран": return L("файл выбран", "file selected")
case "файл не поддерживается": return L("файл не поддерживается", "unsupported file")
case "галерея очищена": return L("галерея очищена", "gallery cleared")
case "все обои удалены": return L("все обои удалены", "all wallpapers deleted")
default: return status
}
}
private var importedURL: URL?
private lazy var installer = Installer { [weak self] line in self?.append(line) }
private lazy var passcodeThemeInstaller = PasscodeThemeInstaller()
func refreshBackupAvailability() {
let wallpaper = Installer.hasManagedBackup()
let passcode = passcodeThemeInstaller.hasSavedOriginals()
if hasWallpaperBackup != wallpaper { hasWallpaperBackup = wallpaper }
if hasPasscodeBackup != passcode { hasPasscodeBackup = passcode }
}
init() {
UserDefaults.standard.register(defaults: ["saveLogs": true])
Engine.setLogHandler { [weak self] line in self?.append(line) }
let defaults = UserDefaults.standard
let documents = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
if let restored = ImportedArchivePersistence.restore(from: defaults, documentsDirectory: documents) {
importedURL = restored.fileURL
importedName = restored.displayName
} else if defaults.string(forKey: ImportedArchivePersistence.fileNameKey) != nil {
ImportedArchivePersistence.clear(from: defaults)
}
let build = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "?"
if UserDefaults.standard.bool(forKey: "saveLogs") {
logText = UserDefaults.standard.string(forKey: "savedLogs") ?? ""
}
append("Nime build \(build)")
refreshBackupAvailability()
}
func append(_ line: String) {
guard !line.isEmpty else { return }
DispatchQueue.main.async {
self.logText += line + "\n"
if self.logText.count > 40_000 {
self.logText = String(self.logText.suffix(20_000))
}
if UserDefaults.standard.bool(forKey: "saveLogs") {
UserDefaults.standard.set(self.logText, forKey: "savedLogs")
}
}
}
func clearLogs() {
logText = ""
UserDefaults.standard.removeObject(forKey: "savedLogs")
}
func exportImportedWallpapers() {
guard let importedURL = importedURL, let importedName = importedName else {
summary = L("Сначала импортируй архив обоев .tendies", "Import a .tendies wallpaper archive first")
return
}
let fm = FileManager.default
let temp = fm.temporaryDirectory
let safeName = importedName.isEmpty ? "Nime-wallpapers.tendies" : importedName
let destination = temp.appendingPathComponent(safeName)
do {
    if fm.fileExists(atPath: destination.path) { try fm.removeItem(at: destination) }
    try fm.copyItem(at: importedURL, to: destination)
    wallpaperExportItem = PasscodeExportItem(urls: [destination])
    append("обои подготовлены к экспорту: \(safeName)")
} catch {
    summary = L("Не удалось подготовить обои к экспорту: \(error.localizedDescription)", "Could not prepare wallpapers for export: \(error.localizedDescription)")
}
}
func connect() {
guard !busy else { return }
busy = true
status = "подключаюсь…"
DispatchQueue.global(qos: .userInitiated).async {
let result = Engine.connect()
DispatchQueue.main.async {
self.busy = false
self.engineConnected = result.ok
self.status = result.ok ? "Hotd0g подключён" : "Hotd0g недоступен"
self.connectionDetail = result.detail
self.append(result.detail)
}
}
}
func take(file url: URL) {
guard !busy else { return }
busy = true
status = "читаю выбранный файл…"
let previousArchive = importedURL
DispatchQueue.global(qos: .userInitiated).async {
let scoped = url.startAccessingSecurityScopedResource()
defer { if scoped { url.stopAccessingSecurityScopedResource() } }
let fm = FileManager.default
let documents = fm.urls(for: .documentDirectory, in: .userDomainMask)[0]
let destination = documents.appendingPathComponent(".nime-import-\(UUID().uuidString).tendies")
let staging = documents.appendingPathComponent(".nime-stage-\(UUID().uuidString)")
var coordinationError: NSError?
var copyError: Error?
NSFileCoordinator(filePresenter: nil).coordinate(readingItemAt: url,
options: [],
error: &coordinationError) { readableURL in
do {
try ZipExtractor.validate(archive: readableURL)
try fm.copyItem(at: readableURL, to: staging)
} catch {
copyError = error
}
}
do {
if let coordinationError { throw coordinationError }
if let copyError { throw copyError }
guard fm.fileExists(atPath: staging.path) else { throw CocoaError(.fileReadUnknown) }
if fm.fileExists(atPath: destination.path) { try fm.removeItem(at: destination) }
try fm.moveItem(at: staging, to: destination)
DispatchQueue.main.async {
self.busy = false
self.status = "файл выбран"
self.importedURL = destination
self.importedName = url.lastPathComponent
self.currentArchiveInstalled = false
ImportedArchivePersistence.remember(destination, displayName: url.lastPathComponent)
self.summary = ""
self.append("файл принят: \(url.lastPathComponent)")
if let previousArchive,
previousArchive.lastPathComponent.hasPrefix(".nime-import-"),
previousArchive.deletingLastPathComponent().standardizedFileURL == documents.standardizedFileURL {
DispatchQueue.global(qos: .utility).async { try? fm.removeItem(at: previousArchive) }
}
}
} catch {
try? fm.removeItem(at: staging)
DispatchQueue.main.async {
self.busy = false
self.status = "файл не поддерживается"
let importError = error is ZipExtractor.ZipError
? "Формат не подходит. Нужен архив .tendies с дескрипторами обоев."
: "Не удалось прочитать файл: \(error.localizedDescription)"
if let previousName = self.importedName {
self.summary = "\(importError) Предыдущий выбор сохранён: \(previousName)."
} else {
self.summary = importError
}
self.append("файл не принят: \(error.localizedDescription)")
}
}
}
}
func install(openPosterBoardAfterward: Bool, engine: InstallEngine) {
guard !busy, let archive = importedURL else { return }
busy = true
status = "устанавливаю…"
summary = "Проверяю архив и хранилище PosterBoard…"
DispatchQueue.global(qos: .userInitiated).async {
do {
let report = try self.installer.install(archive: archive, engine: engine)
DispatchQueue.main.async {
self.busy = false
self.engineConnected = Engine.connected
self.currentArchiveInstalled = true
self.refreshBackupAvailability()
self.status = "готово"
self.summary = "Установлено: \(report.installed) · В хранилище: \(report.descriptorsTotal)"
self.showRefreshHelp = openPosterBoardAfterward
if !report.warnings.isEmpty {
self.append("внимание: " + report.warnings.joined(separator: "; "))
}
}
} catch {
DispatchQueue.main.async {
self.busy = false
self.status = "не вышло"
self.summary = error.localizedDescription
self.append(error.localizedDescription)
}
}
}
}
func reset(engine: InstallEngine) {
guard !busy else { return }
busy = true
status = "очищаю галерею…"
DispatchQueue.global(qos: .userInitiated).async {
do {
let removed = try self.installer.reset(engine: engine)
DispatchQueue.main.async {
self.busy = false
self.engineConnected = Engine.connected
self.currentArchiveInstalled = false
self.refreshBackupAvailability()
self.status = "галерея очищена"
self.summary = removed > 0
? "Удалено дескрипторов, установленных этим приложением: \(removed). Чужие и системные обои не затронуты. Открой PosterBoard заново."
: "Нет записанных этим приложением дескрипторов для удаления. Чужие и системные обои не затронуты."
}
} catch {
DispatchQueue.main.async {
self.busy = false
self.status = "не вышло"
self.summary = error.localizedDescription
self.append(error.localizedDescription)
}
}
}
}
func resetAllWallpapers(engine: InstallEngine) {
guard !busy else { return }
busy = true
status = "удаляю все обои…"
DispatchQueue.global(qos: .userInitiated).async {
do {
let removed = try self.installer.resetAllWallpapers(engine: engine)
DispatchQueue.main.async {
self.busy = false
self.engineConnected = Engine.connected
self.currentArchiveInstalled = false
self.refreshBackupAvailability()
self.status = "все обои удалены"
self.summary = "Удалено дескрипторов во всех провайдерах PosterBoard: \(removed), включая системные и сторонние записи. Если системная галерея окажется пустой, потребуется восстановление/обновление iOS."
self.append(self.summary)
}
} catch {
DispatchQueue.main.async {
self.busy = false
self.status = "не вышло"
self.summary = error.localizedDescription
self.append(error.localizedDescription)
}
}
}
}
func inspectPasscodeTheme(archive: URL) {
guard !busy else { return }
busy = true
passcodeSummary = L("Проверяю тему и собираю предпросмотр…","Inspecting theme and building preview…")
DispatchQueue.global(qos: .userInitiated).async {
do {
let preview = try self.passcodeThemeInstaller.inspect(archive: archive)
DispatchQueue.main.async {
self.busy = false
self.passcodePreview = preview
self.passcodeSummary = "Тема загружена: \(preview.archiveName) · TelephonyUI-\(preview.version) · файлов \(preview.fileCount) · клавиш \(preview.keys.count)"
self.append("Тема код-пароля проверена: \(preview.archiveName), TelephonyUI-\(preview.version), файлов \(preview.fileCount), клавиш \(preview.keys.count)")
}
} catch {
DispatchQueue.main.async {
self.busy = false
self.passcodePreview = nil
self.passcodeSummary = error.localizedDescription
self.append("Тема код-пароля не прошла проверку: \(error.localizedDescription)")
}
}
}
}
func applyLoadedPasscodeTheme() {
guard !busy, let preview = passcodePreview else { return }
busy = true
passcodeSummary = L("Применяю тему и проверяю запись…","Applying theme and verifying writes…")
DispatchQueue.global(qos: .userInitiated).async {
do {
let report = try self.passcodeThemeInstaller.apply(payload: preview.payload)
DispatchQueue.main.async {
self.busy = false
self.engineConnected = Engine.connected
self.refreshBackupAvailability()
self.passcodeSummary = "Применено файлов: \(report.installedFiles) · пропущено: \(report.skippedFiles) · \(report.variant). \(report.detail)"
self.append("Тема код-пароля применена: \(report.variant), файлов \(report.installedFiles), пропущено \(report.skippedFiles)")
}
} catch {
DispatchQueue.main.async {
self.busy = false
self.passcodeSummary = error.localizedDescription
self.append("Тема код-пароля не применена: \(error.localizedDescription)")
}
}
}
}
func clearPasscodePreview() {
passcodePreview = nil
passcodeSummary = L("Тема выгружена. Выбери другой архив .passthm.", "Theme unloaded. Choose another .passthm archive.")
}
func applyCreatedPasscodeTheme(editor: PasscodeThemeEditorModel) {
guard !busy else { return }
let keys = editor.effectiveKeys
guard !keys.isEmpty else {
passcodeSummary = L("Добавь хотя бы одну клавишу перед установкой.", "Add at least one key before applying.")
return
}
let targetVersion = editor.targetVersion.code
let language = editor.languageTarget
let bold = editor.boldTarget
busy = true
passcodeSummary = L("Устанавливаю тему из редактора и проверяю запись…", "Applying editor theme and verifying writes…")
DispatchQueue.global(qos: .userInitiated).async {
do {
let report = try self.passcodeThemeInstaller.apply(keys: keys, telephonyVersion: targetVersion, language: language, bold: bold)
DispatchQueue.main.async {
self.busy = false
self.engineConnected = Engine.connected
self.refreshBackupAvailability()
self.passcodeSummary = "Применено файлов: \(report.installedFiles) · пропущено: \(report.skippedFiles) · \(report.variant). \(report.detail)"
self.append("Тема из редактора применена: \(report.variant), файлов \(report.installedFiles), пропущено \(report.skippedFiles)")
}
} catch {
DispatchQueue.main.async {
self.busy = false
self.passcodeSummary = error.localizedDescription
self.append("Тема из редактора не применена: \(error.localizedDescription)")
}
}
}
}
func loadCurrentPasscodeIntoEditor(editor: PasscodeThemeEditorModel) {
guard !busy else { return }
busy = true
passcodeSummary = L("Загружаю текущие клавиши из TelephonyUI…", "Loading current keys from TelephonyUI…")
DispatchQueue.global(qos: .userInitiated).async {
do {
let result = try self.passcodeThemeInstaller.loadCurrentKeys()
DispatchQueue.main.async {
self.busy = false
self.engineConnected = Engine.connected
editor.adopt(keys: result.keys)
self.passcodeSummary = "Загружено клавиш: \(result.keys.count) из TelephonyUI-\(result.version)."
self.append("Текущие клавиши код-пароля загружены из TelephonyUI-\(result.version): \(result.keys.count)")
}
} catch {
DispatchQueue.main.async {
self.busy = false
self.passcodeSummary = error.localizedDescription
self.append("Не удалось загрузить текущие клавиши: \(error.localizedDescription)")
}
}
}
}
func restorePasscodeTheme() {
guard !busy else { return }
busy = true
passcodeSummary = L("Сбрасываю кэш клавиш для темы Apple…","Resetting key cache for the Apple theme…")
DispatchQueue.global(qos: .userInitiated).async {
do {
let report = try self.passcodeThemeInstaller.restoreAppleTheme()
DispatchQueue.main.async {
self.busy = false
self.engineConnected = Engine.connected
self.refreshBackupAvailability()
self.passcodeSummary = report.detail
self.append("Сброшены файлы кэша клавиш для восстановления темы Apple: \(report.installedFiles)")
}
} catch {
DispatchQueue.main.async {
self.busy = false
self.passcodeSummary = error.localizedDescription
self.append("Восстановление клавиш не выполнено: \(error.localizedDescription)")
}
}
}
}
func bookRestart() {
    guard !busy else { return }
    busy = true
    passcodeSummary = L("Перезапускаю кэш клавиш (book restart)…","Restarting key cache (book restart)…")
    DispatchQueue.global(qos: .userInitiated).async {
        do {
            let report = try self.passcodeThemeInstaller.restoreAppleTheme()
            DispatchQueue.main.async {
                self.busy = false
                self.engineConnected = Engine.connected
                self.refreshBackupAvailability()
                self.passcodeSummary = report.detail
                self.append("Book restart: кэш клавиш сброшен, \(report.installedFiles) файл(ов). Перезапусти клавиатуру, чтобы iOS создала системные изображения.")
            }
        } catch {
            DispatchQueue.main.async {
                self.busy = false
                self.passcodeSummary = error.localizedDescription
                self.append("Book restart не выполнен: \(error.localizedDescription)")
            }
        }
    }
}

func restorePasscodeOriginals() {
guard !busy else { return }
busy = true
passcodeSummary = L("Возвращаю сохранённые оригиналы клавиш…","Restoring saved original key files…")
DispatchQueue.global(qos: .userInitiated).async {
do {
let report = try self.passcodeThemeInstaller.restoreOriginals()
DispatchQueue.main.async {
self.busy = false
self.engineConnected = Engine.connected
self.refreshBackupAvailability()
self.passcodeSummary = report.detail
self.append("Оригиналы клавиш код-пароля восстановлены: \(report.installedFiles)")
}
} catch {
DispatchQueue.main.async {
self.busy = false
self.passcodeSummary = error.localizedDescription
self.append("Восстановление оригиналов не выполнено: \(error.localizedDescription)")
}
}
}
}
}
enum MainTab: Hashable {
case tools
case backups
case about
}
enum ToolPage: String, Identifiable {
case wallpapers
case passcode
case tweaks
case journal
case settings
var id: String { rawValue }
var title: String {
switch self {
case .wallpapers: return L("Обои PosterBoard", "PosterBoard Wallpapers")
case .passcode: return L("Темы код-пароля", "Passcode Themes")
case .tweaks: return L("Твики и тюнинг", "Tweaks & Tuning")
case .journal: return L("Журнал", "Session Log")
case .settings: return L("Настройки", "Settings")
}
}
}
final class NIMESwipeBackHostView: UIView {
var onMoveToWindow: ((UIWindow?) -> Void)?
override func didMoveToWindow() {
super.didMoveToWindow()
onMoveToWindow?(window)
}
}

/// Native UIKit interactive right-swipe back over the left half of the screen.
/// Uses UIPanGestureRecognizer so the page follows the finger while the system drives the animation.
struct NIMEEdgeSwipeBack: UIViewRepresentable {
let onChanged: (CGFloat) -> Void
let onEnded: (CGFloat, CGFloat) -> Void
let onCancelled: () -> Void
func makeCoordinator() -> Coordinator { Coordinator(onChanged: onChanged, onEnded: onEnded, onCancelled: onCancelled) }
func makeUIView(context: Context) -> NIMESwipeBackHostView {
let view = NIMESwipeBackHostView()
view.backgroundColor = .clear
view.isUserInteractionEnabled = false
let coordinator = context.coordinator
view.onMoveToWindow = { [weak coordinator] window in
coordinator?.attach(to: window)
}
coordinator.attach(to: view.window)
return view
}
func updateUIView(_ uiView: NIMESwipeBackHostView, context: Context) {
context.coordinator.onChanged = onChanged
context.coordinator.onEnded = onEnded
context.coordinator.onCancelled = onCancelled
let coordinator = context.coordinator
uiView.onMoveToWindow = { [weak coordinator] window in
coordinator?.attach(to: window)
}
coordinator.attach(to: uiView.window)
}
static func dismantleUIView(_ uiView: NIMESwipeBackHostView, coordinator: Coordinator) {
uiView.onMoveToWindow = nil
coordinator.detach()
}
final class Coordinator: NSObject, UIGestureRecognizerDelegate {
var onChanged: (CGFloat) -> Void
var onEnded: (CGFloat, CGFloat) -> Void
var onCancelled: () -> Void
private weak var attachedWindow: UIWindow?
private var recognizer: UIPanGestureRecognizer?
init(onChanged: @escaping (CGFloat) -> Void, onEnded: @escaping (CGFloat, CGFloat) -> Void, onCancelled: @escaping () -> Void) {
self.onChanged = onChanged
self.onEnded = onEnded
self.onCancelled = onCancelled
}
func attach(to window: UIWindow?) {
guard let window else { detach(); return }
if attachedWindow === window && recognizer != nil { return }
detach()
let pan = UIPanGestureRecognizer(target: self, action: #selector(handle(_:)))
pan.minimumNumberOfTouches = 1
pan.maximumNumberOfTouches = 1
pan.cancelsTouchesInView = false
pan.delaysTouchesBegan = false
pan.delegate = self
window.addGestureRecognizer(pan)
attachedWindow = window
recognizer = pan
}
func detach() {
if let recognizer, let attachedWindow {
attachedWindow.removeGestureRecognizer(recognizer)
}
recognizer = nil
attachedWindow = nil
}
@objc private func handle(_ gesture: UIPanGestureRecognizer) {
guard let view = gesture.view else { return }
let width = max(view.bounds.width, 1)
switch gesture.state {
case .began:
onChanged(0)
case .changed:
let progress = max(0, min(1, gesture.translation(in: view).x / width))
onChanged(progress)
case .ended:
let progress = max(0, min(1, gesture.translation(in: view).x / width))
let velocity = gesture.velocity(in: view).x
onEnded(progress, velocity)
case .cancelled, .failed:
onCancelled()
default:
break
}
}
func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
guard gestureRecognizer === recognizer, let view = gestureRecognizer.view else { return false }
// Never start a back swipe from a slider, switch, stepper, button or text field.
var candidate = touch.view
while let current = candidate {
if current is UIControl { return false }
let name = String(describing: type(of: current)).lowercased()
if name.contains("slider") || name.contains("stepper") || name.contains("switch") || name.contains("textfield") {
return false
}
candidate = current.superview
}
return touch.location(in: view).x <= view.bounds.width / 2
}
func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
guard let pan = gestureRecognizer as? UIPanGestureRecognizer, let view = pan.view else { return false }
let velocity = pan.velocity(in: view)
return velocity.x > 0 && abs(velocity.x) > abs(velocity.y)
}
func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer) -> Bool {
true
}
}
}

enum NIMEHapticEvent: Equatable {
case light
case medium
case heavy
case selection
@available(iOS 17.0, *)
var feedback: SensoryFeedback {
switch self {
case .light: .impact(weight: .light)
case .medium: .impact(weight: .medium)
case .heavy: .impact(weight: .heavy)
case .selection: .selection
}
}
func playUIKitFeedback() {
switch self {
case .selection:
UISelectionFeedbackGenerator().selectionChanged()
case .light:
UIImpactFeedbackGenerator(style: .light).impactOccurred()
case .medium:
UIImpactFeedbackGenerator(style: .medium).impactOccurred()
case .heavy:
UIImpactFeedbackGenerator(style: .heavy).impactOccurred()
}
}
}
struct NIMEHaptics: ViewModifier {
let event: NIMEHapticEvent
let trigger: Int
@ViewBuilder
func body(content: Content) -> some View {
if #available(iOS 17.0, *) {
content.sensoryFeedback(event.feedback, trigger: trigger)
} else {
content.onChange(of: trigger) { _ in event.playUIKitFeedback() }
}
}
}
enum SettingsSection: String, CaseIterable, Identifiable {
case general = "general"
case customization = "customization"
case engine = "engine"
case about = "about"
var id: String { rawValue }
var title: String {
switch self {
case .general: return L("Основные", "General")
case .customization: return L("Кастомизация", "Customization")
case .engine: return L("Движок", "Engine")
case .about: return L("О приложении", "About")
}
}
}
