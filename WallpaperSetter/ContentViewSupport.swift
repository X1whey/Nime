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
static func isSafeLeaf(_ name: String) -> Bool {
!name.isEmpty && name != "." && name != ".." && !name.contains("/") && !name.contains("\\")
}
}
final class AppModel: ObservableObject {
@Published var logText = ""
@Published var busy = false
@Published var engineConnected = Engine.connected
@Published var status = "Hotd0g не подключён"
@Published var connectionDetail = "Запусти проверку подключения, чтобы увидеть причину и доступный маршрут."
@Published var hotd0gErrorDetail = ""
@Published var showHotd0gErrorAlert = false
@Published var importedName: String?
@Published var importedPreview: UIImage?
@Published var currentArchiveInstalled = false
@Published var hasWallpaperBackup = false
@Published var hasPasscodeBackup = false
@Published var summary = ""
@Published var showRefreshHelp = false
@Published var passcodeSummary = L("Поддерживаются архивы .passthm с проверенными PNG клавиш.","Supported: .passthm archives with validated key PNGs.")
@Published var passcodeNotice: String?
@Published var passcodeInspecting = false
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
private var applySuccessNotice: String {
L("Тема успешно применена. Зажми кнопку громкости и кнопку включения, затем выйди из меню.", "Theme applied successfully. Hold the volume button and the power button, then exit the menu.")
}
private var applyPhoneSuccessNotice: String {
L("Тема Телефона успешно применена. Открой «Телефон» и переключи светлую/тёмную тему, не закрывай «Телефон» принудительно. Если клавиши не появились — перезагрузи iPhone.", "Phone theme applied successfully. Open Phone and switch light/dark appearance; do not force-quit Phone. If the keys do not appear, restart the iPhone.")
}
private var importedURL: URL?
private var didAutoConnectHotd0g = false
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
if let restoredURL = importedURL {
    DispatchQueue.global(qos: .utility).async {
        let preview = WallpaperPreviewExtractor.previewImage(archive: restoredURL)
        DispatchQueue.main.async {
            if self.importedURL == restoredURL { self.importedPreview = preview }
        }
    }
}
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
let leafName = importedName.isEmpty ? "" : URL(fileURLWithPath: importedName).lastPathComponent
let safeName = ImportedArchivePersistence.isSafeLeaf(leafName) ? leafName : "Nime-wallpapers.tendies"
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
if !result.ok {
self.hotd0gErrorDetail = result.detail
self.showHotd0gErrorAlert = true
}
self.append(result.detail)
}
}
}
func autoConnectHotd0g(force: Bool = false) {
if force {
    guard !busy else { return }
} else {
    guard !didAutoConnectHotd0g, !busy else { return }
}
didAutoConnectHotd0g = true
busy = true
status = "подключаюсь…"
DispatchQueue.global(qos: .userInitiated).async {
    var result = (ok: false, detail: "Hotd0g не ответил")
    for attempt in 1...3 {
        result = Engine.connect()
        if result.ok { break }
        if attempt < 3 { Thread.sleep(forTimeInterval: 0.35) }
    }
    DispatchQueue.main.async {
        self.busy = false
        self.engineConnected = result.ok
        self.connectionDetail = result.detail
        if result.ok {
            self.status = "Hotd0g подключён"
            self.append("Hotd0g автозапуск: \(result.detail)")
        } else {
            self.status = "Hotd0g недоступен"
            self.hotd0gErrorDetail = result.detail
            self.showHotd0gErrorAlert = true
            self.append("Hotd0g автозапуск не удался после 3 попыток: \(result.detail)")
        }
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
let preview = WallpaperPreviewExtractor.previewImage(archive: destination)
DispatchQueue.main.async {
self.busy = false
self.status = "файл выбран"
self.importedURL = destination
self.importedName = url.lastPathComponent
self.importedPreview = preview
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
? L("Формат не подходит. Нужен архив .tendies с дескрипторами обоев.", "Unsupported format. A .tendies archive with wallpaper descriptors is required.")
: L("Не удалось прочитать файл: \(error.localizedDescription)", "Could not read the file: \(error.localizedDescription)")
if let previousName = self.importedName {
self.summary = L("\(importError) Предыдущий выбор сохранён: \(previousName).", "\(importError) The previous selection is kept: \(previousName).")
} else {
self.summary = importError
}
self.append("файл не принят: \(error.localizedDescription)")
}
}
}
}
func install(openPosterBoardAfterward: Bool, engine: InstallEngine, archive providedArchive: URL? = nil) {
        guard !busy else { return }
        let archive = providedArchive ?? importedURL
        guard let archive else { return }
        busy = true
status = "устанавливаю…"
summary = L("Проверяю архив и хранилище PosterBoard…", "Checking the archive and PosterBoard storage…")
DispatchQueue.global(qos: .userInitiated).async {
do {
let report = try self.installer.install(archive: archive, engine: engine)
DispatchQueue.main.async {
self.busy = false
self.engineConnected = Engine.connected
self.currentArchiveInstalled = true
self.refreshBackupAvailability()
self.status = "готово"
self.summary = L("Установлено: \(report.installed) · В хранилище: \(report.descriptorsTotal)", "Installed: \(report.installed) · In storage: \(report.descriptorsTotal)")
if openPosterBoardAfterward {
var opened = Engine.openPosterBoard()
if !opened {
// PosterBoard can refuse LaunchServices while it is in the foreground; try again shortly.
DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) {
let second = Engine.openPosterBoard()
self.append(second ? "PosterBoard открыт через LaunchServices" : "LaunchServices не смог открыть PosterBoard")
self.showRefreshHelp = !second
}
} else {
self.append("PosterBoard открыт через LaunchServices")
}
}
if !report.warnings.isEmpty {
self.append("внимание: " + report.warnings.joined(separator: "; "))
}
NimeSoundPlayer.shared.play(event: .importFinished)
}
} catch {
DispatchQueue.main.async {
self.busy = false
self.status = "не вышло"
self.summary = error.localizedDescription
self.append(error.localizedDescription)
NimeSoundPlayer.shared.play(event: .verifyFailed)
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
? L("Удалено дескрипторов, установленных этим приложением: \(removed). Чужие и системные обои не затронуты. Открой PosterBoard заново.", "Removed descriptors installed by this app: \(removed). Other apps' and system wallpapers were not touched. Open PosterBoard again.")
: L("Нет записанных этим приложением дескрипторов для удаления. Чужие и системные обои не затронуты.", "There are no descriptors recorded by this app to remove. Other apps' and system wallpapers were not touched.")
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
self.summary = L("Удалено дескрипторов во всех провайдерах PosterBoard: \(removed), включая системные и сторонние записи. Если системная галерея окажется пустой, потребуется восстановление/обновление iOS.", "Removed descriptors across all PosterBoard providers: \(removed), including system and third-party records. If the system gallery is empty, an iOS restore or update may be required.")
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
func inspectPasscodeTheme(archive: URL, editor: PasscodeThemeEditorModel? = nil) {
guard !passcodeInspecting else { return }
passcodeInspecting = true
passcodeNotice = nil
passcodeSummary = L("Проверяю тему и собираю предпросмотр…","Inspecting theme and building preview…")
editor?.errorMessage = nil
DispatchQueue.global(qos: .userInitiated).async {
do {
let preview = try self.passcodeThemeInstaller.inspect(archive: archive)
DispatchQueue.main.async {
self.passcodeInspecting = false
self.passcodePreview = preview
if let editor {
if preview.keys.isEmpty {
editor.errorMessage = L("В теме не найдено клавиш код-пароля.", "No passcode keys were found in this theme.")
} else {
editor.adopt(normalized: preview.normalized)
}
}
self.passcodeSummary = L("Тема загружена: \(preview.archiveName) · TelephonyUI-\(preview.version) · формат: \(preview.normalized.format.rawValue) · клавиш \(preview.keys.count)", "Theme loaded: \(preview.archiveName) · TelephonyUI-\(preview.version) · format: \(preview.normalized.format.rawValue) · keys \(preview.keys.count)")
self.append("Тема код-пароля проверена: \(preview.archiveName), TelephonyUI-\(preview.version), файлов \(preview.fileCount), клавиш \(preview.keys.count)")
}
} catch {
DispatchQueue.main.async {
self.passcodeInspecting = false
self.passcodePreview = nil
self.passcodeSummary = error.localizedDescription
editor?.errorMessage = error.localizedDescription
self.append("Тема код-пароля не прошла проверку: \(error.localizedDescription)")
}
}
}
}
func applyLoadedPasscodeTheme() {
guard !busy, let preview = passcodePreview else { return }
busy = true
passcodeNotice = nil
passcodeSummary = L("Применяю тему и проверяю запись…","Applying theme and verifying writes…")
DispatchQueue.global(qos: .userInitiated).async {
do {
let report = try self.passcodeThemeInstaller.apply(payload: preview.payload)
DispatchQueue.main.async {
self.busy = false
self.engineConnected = Engine.connected
self.refreshBackupAvailability()
self.passcodeNotice = self.applySuccessNotice
self.passcodeSummary = L("Применено файлов: \(report.installedFiles) · пропущено: \(report.skippedFiles) · \(report.variant). \(report.detail)", "Applied files: \(report.installedFiles) · skipped: \(report.skippedFiles) · \(report.variant). \(report.detail)")
self.append("Тема код-пароля применена: \(report.variant), файлов \(report.installedFiles), пропущено \(report.skippedFiles)")
NimeSoundPlayer.shared.play(event: .actionDone)
}
} catch {
DispatchQueue.main.async {
self.busy = false
self.passcodeNotice = nil
self.passcodeSummary = error.localizedDescription
self.append("Тема код-пароля не применена: \(error.localizedDescription)")
}
}
}
}
func clearPasscodePreview() {
passcodePreview = nil
passcodeNotice = nil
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
passcodeNotice = nil
editor.errorMessage = nil
passcodeSummary = L("Устанавливаю тему из редактора и проверяю запись…", "Applying editor theme and verifying writes…")
DispatchQueue.global(qos: .userInitiated).async {
do {
let report = try self.passcodeThemeInstaller.apply(keys: keys, telephonyVersion: targetVersion, language: language, bold: bold)
DispatchQueue.main.async {
self.busy = false
self.engineConnected = Engine.connected
self.refreshBackupAvailability()
self.passcodeNotice = self.applySuccessNotice
self.passcodeSummary = L("Применено файлов: \(report.installedFiles) · пропущено: \(report.skippedFiles) · \(report.variant). \(report.detail)", "Applied files: \(report.installedFiles) · skipped: \(report.skippedFiles) · \(report.variant). \(report.detail)")
self.append("Тема из редактора применена: \(report.variant), файлов \(report.installedFiles), пропущено \(report.skippedFiles)")
NimeSoundPlayer.shared.play(event: .actionDone)
}
} catch {
DispatchQueue.main.async {
self.busy = false
self.passcodeNotice = nil
self.passcodeSummary = error.localizedDescription
self.append("Тема из редактора не применена: \(error.localizedDescription)")
}
}
}
}
func applyCreatedPasscodeThemeToPhone(editor: PasscodeThemeEditorModel) {
guard !busy else { return }
let keys = editor.effectiveKeys
guard !keys.isEmpty else {
let error = L("Добавь хотя бы одну клавишу перед установкой.", "Add at least one key before applying.")
passcodeSummary = error
editor.errorMessage = error
return
}
let language = editor.languageTarget
let bold = editor.boldTarget
busy = true
passcodeNotice = nil
editor.errorMessage = nil
passcodeSummary = L("Устанавливаю тему в Телефон и проверяю запись…", "Applying theme to Phone and verifying writes…")
DispatchQueue.global(qos: .userInitiated).async {
do {
let report = try self.passcodeThemeInstaller.applyToPhone(keys: keys, language: language, bold: bold)
DispatchQueue.main.async {
self.busy = false
self.engineConnected = Engine.connected
self.refreshBackupAvailability()
self.passcodeNotice = self.applyPhoneSuccessNotice
self.passcodeSummary = L("Телефон: применено файлов: \(report.installedFiles) · пропущено: \(report.skippedFiles) · \(report.variant). \(report.detail)", "Phone: applied files: \(report.installedFiles) · skipped: \(report.skippedFiles) · \(report.variant). \(report.detail)")
self.append("Тема применена в Телефон: \(report.variant), файлов \(report.installedFiles), пропущено \(report.skippedFiles)")
}
} catch {
DispatchQueue.main.async {
self.busy = false
self.passcodeNotice = nil
self.passcodeSummary = error.localizedDescription
editor.errorMessage = error.localizedDescription
self.append("Тема не применена в Телефон: \(error.localizedDescription)")
}
}
}
}
func loadCurrentPasscodeIntoEditor(editor: PasscodeThemeEditorModel) {
guard !busy else { return }
busy = true
passcodeNotice = nil
passcodeSummary = L("Загружаю текущие клавиши из TelephonyUI…", "Loading current keys from TelephonyUI…")
DispatchQueue.global(qos: .userInitiated).async {
do {
let result = try self.passcodeThemeInstaller.loadCurrentKeys()
DispatchQueue.main.async {
self.busy = false
self.engineConnected = Engine.connected
editor.adopt(keys: result.keys)
self.passcodeSummary = L("Загружено клавиш: \(result.keys.count) из TelephonyUI-\(result.version).", "Loaded keys: \(result.keys.count) from TelephonyUI-\(result.version).")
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
passcodeNotice = nil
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
    passcodeNotice = nil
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
}

enum MainTab: Hashable {
case tools
case backups
case settings
}
enum ToolPage: String, Identifiable {
    case wallpapers
    case passcode
    case passcodeCatalog
    case tweaks
    case communityWallpapers
    case homeScreen
    case wallet
    case statusBar
    case operationLog
    case inspector
    case wifiShare
    case gestalt
    case help
var id: String { rawValue }
var title: String {
switch self {
case .wallpapers: return L("Обои PosterBoard", "PosterBoard Wallpapers")
case .passcode: return L("Темы код-пароля", "Passcode Themes")
case .passcodeCatalog: return L("Каталог тем пароля", "Passcode Theme Catalog")
case .tweaks: return L("Твики", "Tweaks")
    case .communityWallpapers: return L("Обои сообщества", "Community Wallpapers")
    case .homeScreen: return L("Рабочий стол", "Home Screen")
    case .wallet: return L("Кошелёк", "Wallet")
    case .statusBar: return L("Статус-бар", "Status Bar")
    case .operationLog: return L("Журнал операций", "Operation Log")
    case .inspector: return L("Инспектор IPA", "IPA Inspector")
    case .wifiShare: return L("Wi-Fi шара", "Wi-Fi Share")
    case .gestalt: return L("Гештальт", "Gestalt")
    case .help: return L("Справка", "Help")
}
}
}
final class HelpNavigator: ObservableObject {
    @Published var info: TweakInfo?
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
case log = "log"
case about = "about"
var id: String { rawValue }
var title: String {
switch self {
case .general: return L("Основные", "General")
case .customization: return L("Кастомизация", "Customization")
case .engine: return L("Движок", "Engine")
case .log: return L("Журнал", "Session Log")
case .about: return L("О приложении", "About")
}
}
}
