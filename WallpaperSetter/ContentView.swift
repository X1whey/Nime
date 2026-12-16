import SwiftUI
import Combine
import UniformTypeIdentifiers
import UIKit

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
    @Published var summary = ""
    @Published var showRefreshHelp = false
    @Published var passcodeSummary = L("Поддерживаются архивы .passthm с проверенными PNG клавиш.","Supported: .passthm archives with validated key PNGs.")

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

    func applyPasscodeTheme(archive: URL) {
        guard !busy else { return }
        busy = true
        passcodeSummary = L("Проверяю архив и доступ Hotd0g…","Checking archive and Hotd0g access…")
        DispatchQueue.global(qos: .userInitiated).async {
            do {
                let report = try self.passcodeThemeInstaller.apply(archive: archive)
                DispatchQueue.main.async {
                    self.busy = false
                    self.engineConnected = Engine.connected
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

enum ToolPage: String, Identifiable, Hashable {
    case wallpapers
    case passcode
    case tweaks
    case journal
    case diagnostics

    var id: String { rawValue }

    var title: String {
        switch self {
        case .wallpapers: return L("Обои PosterBoard", "PosterBoard Wallpapers")
        case .passcode: return L("Темы код-пароля", "Passcode Themes")
        case .tweaks: return L("Твики и тюнинг", "Tweaks & Tuning")
        case .journal: return L("Журнал", "Session Log")
        case .diagnostics: return L("Диагностика Hotd0g", "Hotd0g Diagnostics")
        }
    }
}

@available(iOS 16.0, *)
private struct ToolNavigationBarChrome: ViewModifier {
    let title: String

    func body(content: Content) -> some View {
        content
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar(.visible, for: .navigationBar)
            .toolbarBackground(.ultraThinMaterial, for: .navigationBar)
            .toolbarBackground(.visible, for: .navigationBar)
    }
}

private enum NIMEHapticEvent: Equatable {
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

private struct NIMEHaptics: ViewModifier {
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

    var id: String { rawValue }

    var title: String {
        switch self {
        case .general: return L("Основные", "General")
        case .customization: return L("Кастомизация", "Customization")
        case .engine: return L("Движок", "Engine")
        }
    }
}

struct ContentView: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var colorScheme
    @StateObject private var model = AppModel()
    @StateObject private var themeManager = ThemeManager()
    @State private var showImporter = false
    @State private var showPasscodeImporter = false
    @State private var selectedTab: MainTab = .tools
    @State private var toolPath: [ToolPage] = []
    @State private var settingsSection: SettingsSection = .general
    @AppStorage("appLanguage") private var appLanguage = AppLanguage.ru.rawValue
    @StateObject private var backupWallet = WalletTweaksModel()
    @StateObject private var backupStatusBar = StatusBarTweaksModel()
    @State private var showResetConfirmation = false
    @State private var showClearAllWallpapersConfirmation = false
    @State private var hapticTrigger = 0
    @State private var hapticEvent = NIMEHapticEvent.light
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.verticalSizeClass) private var verticalSizeClass
    @AppStorage("backgroundWaveIntensity") private var backgroundWaveIntensity = 0.82
    @AppStorage("hapticsEnabled") private var hapticsEnabled = true
    @AppStorage("autoOpenPosterBoard") private var autoOpenPosterBoard = true
    @AppStorage("confirmReset") private var confirmReset = true
    @AppStorage("saveLogs") private var saveLogs = true
    @AppStorage("passcodeGrantStrategy") private var passcodeGrantStrategy = PasscodeGrantStrategy.hotd0g.rawValue
    private var installEngine: InstallEngine { .hotd0g }
    private var palette: NIMETheme { themeManager.theme }
    private var languageBinding: Binding<String> {
        Binding(
            get: { appLanguage },
            set: { newValue in
                appLanguage = newValue
                UIAccessibility.post(notification: .announcement, argument: L("Язык изменён", "Language changed"))
            }
        )
    }
    private var accentColor: Color { themeManager.accentColor }
    private var customAccentBinding: Binding<Color> {
        Binding(
            get: { themeManager.accentColor },
            set: { color in
                var transaction = Transaction()
                transaction.animation = nil
                withTransaction(transaction) { themeManager.setCustomAccent(color) }
            }
        )
    }
    private var customBrightnessBinding: Binding<Double> {
        Binding(
            get: { themeManager.customAccentBrightness },
            set: { brightness in
                var transaction = Transaction()
                transaction.animation = nil
                withTransaction(transaction) { themeManager.setCustomAccentBrightness(brightness) }
            }
        )
    }
    /// Accent-colored labels use a softer neutral foreground for reliable contrast and lower OLED luminance.
    private var readableAccentText: Color {
        NIMEReadableTextColor.foreground(for: colorScheme)
    }
    private let bottomScrollClearance: CGFloat = 20
    private let pageSectionSpacing: CGFloat = 16
    /// Keeps the first heading below the floating capsule while letting later content scroll behind it.
    private var floatingHeaderClearance: CGFloat {
        if dynamicTypeSize.isAccessibilitySize { return verticalSizeClass == .compact ? 78 : 86 }
        return verticalSizeClass == .compact ? 46 : 54
    }
    private var activeTool: ToolPage? { toolPath.last }
    private var toolDetailTopPadding: CGFloat { dynamicTypeSize.isAccessibilitySize ? 12 : 8 }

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

                    backupsScreen
                        .modifier(TransparentTabPage())
                        .tabItem {
                            Label(L("Бэкапы", "Backups"), systemImage: "clock.arrow.circlepath")
                                .accessibilityIdentifier("tab-backups")
                        }
                        .tag(MainTab.backups)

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
                // Theme changes must not inherit a tab-transition animation: the tint is shared by every tab.
                .transaction { transaction in transaction.animation = nil }
                .animation(NIMEAnimation.spring(reduceMotion: reduceMotion), value: selectedTab)

                if !(selectedTab == .tools && activeTool != nil) {
                    header
                        .padding(.horizontal, 20)
                        .padding(.top, 8)
                        .zIndex(2)
                }
        }
        .background {
            ThemeBackground(theme: palette, accent: accentColor)
                .ignoresSafeArea(.all)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
                .accessibilityIdentifier("theme-background-layer")
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .id(appLanguage)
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
                    case .selected(let url): model.applyPasscodeTheme(archive: url)
                    case .failed(let error): model.passcodeSummary = "Не удалось открыть тему: \(error.localizedDescription)"
                    case .cancelled: break
                    }
                }
            }
            .ignoresSafeArea()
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
            if selectedTab != .tools { toolPath.removeAll() }
            selectionHaptic()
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

    private var header: some View {
        GlassNavigation(
            title: "NIME",
            subtitle: L("Студия кастомизации", "Customization studio"),
            isBusy: model.busy,
            isReady: model.engineConnected,
            tint: accentColor
        )
    }

    @ViewBuilder
    private var toolsTabContent: some View {
        if #available(iOS 16.0, *) {
            modernToolsNavigation
        } else {
            legacyToolsNavigation
        }
    }

    @available(iOS 16.0, *)
    private var modernToolsNavigation: some View {
        NavigationStack(path: $toolPath) {
            toolsHome
                .toolbar(.hidden, for: .navigationBar)
                .navigationDestination(for: ToolPage.self) { tool in
                    toolDetail(tool)
                        .modifier(ToolNavigationBarChrome(title: tool.title))
                }
        }
        .tint(accentColor)
    }

    @ViewBuilder
    private var legacyToolsNavigation: some View {
        if let tool = activeTool {
            toolDetail(tool)
        } else {
            toolsHome
        }
    }

    @ViewBuilder
    private func toolDetail(_ tool: ToolPage) -> some View {
        switch tool {
        case .wallpapers: homeScreen
        case .passcode: passwordsScreen
        case .tweaks:
            TweaksView(
                topInset: toolDetailTopPadding,
                onOpenWallpapers: { toolPath = [.wallpapers] },
                onOpenPasswords: { toolPath = [.passcode] }
            )
        case .journal: logsScreen
        case .diagnostics: settingsScreen
        }
    }

    private var toolsHome: some View {
        ScrollView(showsIndicators: false) {
            VStack(alignment: .leading, spacing: pageSectionSpacing) {
                VStack(alignment: .leading, spacing: 5) {
                    Text(L("ИНСТРУМЕНТЫ", "TOOLS"))
                        .nimeFont(size: 10, weight: .bold, design: .rounded)
                        .foregroundStyle(readableAccentText)
                    Text(L("Все инструменты", "All tools"))
                        .nimeFont(size: 34, weight: .bold)
                        .foregroundStyle(.primary)
                    Text(L("Обои, темы код-пароля, твики и диагностика в одном месте", "Wallpapers, passcode themes, tweaks and diagnostics in one place"))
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
                        toolLink(.diagnostics, icon: "bolt.horizontal.circle.fill", detail: L("Состояние Hotd0g, PosterBoard и Настройки", "Hotd0g, PosterBoard and Settings"))
                        settingsDivider
                        toolLink(.journal, icon: "doc.text.fill", detail: L("Что сделала каждая операция", "What each operation did"))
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

    private func toolLink(_ tool: ToolPage, icon: String, detail: String) -> some View {
        Button {
            haptic(.light)
            toolPath.append(tool)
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
                        .nimeFont(size: 10, weight: .medium, design: .rounded)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.leading)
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
        .buttonStyle(.plain)
        .accessibilityIdentifier("tool-link-\(tool.rawValue)")
    }

    private var backupsScreen: some View {
        ScrollView(showsIndicators: false) {
            VStack(alignment: .leading, spacing: pageSectionSpacing) {
                pageTitle(L("Бэкапы", "Backups"), subtitle: L("Сохранённые оригиналы и быстрый возврат", "Saved originals and quick restore"))

                GlassCard(surface: .featured) {
                    VStack(alignment: .leading, spacing: 0) {
                        settingHeading(L("ОБОИ POSTERBOARD", "POSTERBOARD WALLPAPERS"), symbol: "photo.on.rectangle")
                        settingsDivider
                        Text(L("Удалённые обои возвращаются только если они были установлены через NIME и есть в его manifest. Сброс галереи необратим без обновления iOS.", "Removed wallpapers can only be restored if NIME installed them and they exist in its manifest. Gallery reset requires an iOS update to fully undo."))
                            .nimeFont(size: 11, weight: .medium, design: .rounded)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                            .padding(.top, 10)
                            .padding(.bottom, 10)
                        GlassButton {
                            haptic(.light)
                            selectedTab = .tools
                            toolPath = [.wallpapers]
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
                            .nimeFont(size: 11, weight: .medium, design: .rounded)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                            .padding(.vertical, 10)
                        HStack(spacing: 10) {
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
                                .nimeFont(size: 11, weight: .medium, design: .rounded)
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
                            .nimeFont(size: 11, weight: .medium, design: .rounded)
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
                                .nimeFont(size: 11, weight: .medium, design: .rounded)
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
                            .nimeFont(size: 11, weight: .medium, design: .rounded)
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
                                .nimeFont(size: 11, weight: .medium, design: .rounded)
                                .foregroundStyle(backupStatusBar.messageIsError ? Color(red: 1, green: 0.42, blue: 0.44) : .secondary)
                                .fixedSize(horizontal: false, vertical: true)
                                .padding(.top, 10)
                        }
                    }
                }

                Text(L("Бэкапы хранятся внутри NIME и системных каталогов. Не удаляй приложение до возврата оригиналов.", "Backups live inside NIME and system folders. Keep the app installed until originals are restored."))
                    .nimeFont(size: 11, weight: .medium, design: .rounded)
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

    private var aboutScreen: some View {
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
                            .nimeFont(size: 12, weight: .medium, design: .rounded)
                            .foregroundStyle(.secondary)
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

                customizationSettings
                generalSettings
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

    private var homeScreen: some View {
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
                            toolPath = [.diagnostics]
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
            .padding(.top, toolDetailTopPadding)
        }
        .nimeTransparentScrollSurface()
        .safeAreaInset(edge: .bottom, spacing: 0) {
            Color.clear.frame(height: bottomScrollClearance).accessibilityHidden(true)
        }
    }

    private var engineSettings: some View {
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

    private var passwordsScreen: some View {
        ScrollView(showsIndicators: false) {
            VStack(alignment: .leading, spacing: pageSectionSpacing) {
                pageTitle(L("Пароли","Passwords"), subtitle: L("Темы экрана ввода код-пароля","Passcode screen themes"))
                GlassCard(surface: .featured) {
                    VStack(alignment: .leading, spacing: 13) {
                        settingHeading(L("ТЕМА КОД-ПАРОЛЯ","PASSCODE THEME"), symbol: "circle.grid.3x3.fill")
                        Text(L("Импортируй совместимую тему .passthm. Перед установкой NIME проверит структуру ZIP и изображения, затем запросит доступ Hotd0g только к найденному кэшу TelephonyUI.","Import a compatible .passthm theme. NIME validates the ZIP structure and images, then requests Hotd0g access only to the detected TelephonyUI cache."))
                            .nimeFont(size: 12, weight: .medium, design: .rounded)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                        Text(L("Сначала открой системный экран ввода код-пароля, чтобы iOS создала кэш клавиш, затем вернись сюда. Поддержка зависит от версии iOS и состояния устройства.","First open the system passcode screen so iOS creates the key cache, then return here. Support depends on the iOS version and device state."))
                            .nimeFont(size: 11, weight: .medium, design: .rounded)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                        VStack(alignment: .leading, spacing: 6) {
                            Text(L("СПОСОБ ДОСТУПА HOTD0G","HOTD0G ACCESS METHOD"))
                                .font(.system(size: 10, weight: .bold, design: .rounded))
                                .foregroundStyle(.secondary)
                            Picker(L("Способ доступа","Access method"), selection: $passcodeGrantStrategy) {
                                ForEach(PasscodeGrantStrategy.allCases) { strategy in
                                    Text(strategy.title).tag(strategy.rawValue)
                                }
                            }
                            .pickerStyle(.menu)
                            Text(L("NIME меняет только существующие файлы клавиш в кэше TelephonyUI. Если вариант из темы отсутствует в кэше, он пропускается. Установка подтверждается только после проверки содержимого и записи.","NIME changes only existing key files in the TelephonyUI cache. Theme variants missing from the cache are skipped. Installation is confirmed only after content verification and writing."))
                                .nimeFont(size: 10, weight: .medium, design: .rounded)
                                .foregroundStyle(.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        GlassButton(prominent: true) {
                            haptic(.light)
                            showPasscodeImporter = true
                        } label: {
                            Label(L("Выбрать тему .passthm","Choose .passthm theme"), systemImage: "square.and.arrow.down")
                                .nimeFont(size: 13, weight: .semibold)
                                .frame(maxWidth: .infinity, minHeight: 48)
                        }
                        .disabled(model.busy)
                        .accessibilityIdentifier("passcode-theme-import-button")

                        if !model.passcodeSummary.isEmpty {
                            Text(model.passcodeSummary)
                                .nimeFont(size: 11, weight: .medium, design: .rounded)
                                .foregroundStyle(readableAccentText)
                                .fixedSize(horizontal: false, vertical: true)
                                .accessibilityIdentifier("passcode-theme-status")
                        }
                    }
                }
                GlassCard(surface: .quiet) {
                    VStack(alignment: .leading, spacing: 11) {
                        settingHeading(L("ВОССТАНОВЛЕНИЕ","RESTORE"), symbol: "arrow.uturn.backward.circle.fill")
                        Text(L("Сброс удаляет только кэшированные файлы клавиш TelephonyUI. После открытия экрана код-пароля iOS должна заново создать стандартные изображения Apple — это не зависит от того, какое приложение установило тему.","Reset deletes only cached TelephonyUI key files. After opening the passcode screen, iOS should recreate the standard Apple images. This does not depend on which app installed the theme."))
                            .nimeFont(size: 11, weight: .medium, design: .rounded)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                        GlassButton {
                            haptic(.light)
                            model.restorePasscodeOriginals()
                        } label: {
                            Label(L("Вернуть оригиналы из копии NIME","Restore originals from NIME backup"), systemImage: "arrow.counterclockwise")
                                .nimeFont(size: 12, weight: .semibold, design: .rounded)
                                .padding(.horizontal, 12)
                                .padding(.vertical, 9)
                        }
                        .disabled(model.busy)
                        .accessibilityIdentifier("passcode-theme-restore-originals-button")
                        GlassButton {
                            haptic(.light)
                            model.restorePasscodeTheme()
                        } label: {
                            Label(L("Вернуть тему Apple","Restore Apple theme"), systemImage: "arrow.uturn.backward")
                                .nimeFont(size: 12, weight: .semibold, design: .rounded)
                                .padding(.horizontal, 12)
                                .padding(.vertical, 9)
                        }
                        .disabled(model.busy)
                        .accessibilityIdentifier("passcode-theme-restore-button")
                    }
                }
            }
            .frame(maxWidth: 720, alignment: .leading)
            .frame(maxWidth: .infinity, alignment: .center)
            .padding(.horizontal, 20)
            .padding(.top, toolDetailTopPadding)
        }
        .accessibilityIdentifier("passwords-scroll-view")
        .nimeTransparentScrollSurface()
        .safeAreaInset(edge: .bottom, spacing: 0) {
            Color.clear.frame(height: bottomScrollClearance).accessibilityHidden(true)
        }
    }

    private var settingsScreen: some View {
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
            .padding(.top, toolDetailTopPadding)
        }
        .accessibilityIdentifier("settings-scroll-view")
        .nimeTransparentScrollSurface()
        .safeAreaInset(edge: .bottom, spacing: 0) {
            Color.clear.frame(height: bottomScrollClearance).accessibilityHidden(true)
        }
    }

    private var customizationSettings: some View {
        VStack(alignment: .leading, spacing: 17) {
            GlassCard(surface: .featured) {
                VStack(alignment: .leading, spacing: 15) {
                    settingHeading(L("ЦВЕТ ИНТЕРФЕЙСА","INTERFACE COLOR"), symbol: "paintpalette.fill")
                    Picker(L("Цвет интерфейса","Interface color"), selection: selectedThemeBinding) {
                        ForEach(NIMETheme.allCases) { theme in
                            Text(theme.rawValue == NIMETheme.custom.rawValue ? L("Свой","Custom") : theme.rawValue)
                                .nimeFont(size: 10, weight: .semibold, design: .rounded)
                                .minimumScaleFactor(0.78)
                                .lineLimit(1)
                                .tag(theme)
                                .accessibilityIdentifier("theme-\(theme.id)")
                        }
                    }
                    .pickerStyle(.segmented)
                    .accessibilityLabel(L("Готовая палитра или собственный цвет","Preset palette or custom color"))
                    .accessibilityIdentifier("theme-picker")

                    ColorPicker(L("Свой оттенок","Custom tint"), selection: customAccentBinding, supportsOpacity: false)
                        .nimeFont(size: 13, weight: .semibold, design: .rounded)
                        .accessibilityIdentifier("custom-accent-color-picker")

                    if themeManager.hasCustomAccent {
                        Text("\(themeManager.customAccentHex ?? "") · " + L("цвет сразу применяется ко всему интерфейсу", "color applies to the whole interface immediately"))
                            .nimeFont(size: 10, weight: .medium, design: .monospaced)
                            .foregroundStyle(.secondary)
                            .accessibilityIdentifier("custom-accent-hex")
                        customizationSlider(
                            title: L("Яркость оттенка","Tint brightness"),
                            subtitle: L("Настрой светлоту, не меняя выбранный тон","Adjust lightness without changing the hue"),
                            symbol: "sun.max.fill",
                            value: customBrightnessBinding,
                            range: 0.35...1.0,
                            identifier: "custom-accent-brightness-slider"
                        )
                        Button(L("Сбросить свой цвет","Reset custom color")) { selectTheme(.ice) }
                            .nimeFont(size: 12, weight: .semibold, design: .rounded)
                            .foregroundStyle(readableAccentText)
                            .tint(accentColor)
                            .accessibilityIdentifier("reset-custom-accent-button")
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

    private var generalSettings: some View {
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
                VStack(alignment: .leading, spacing: 11) {
                    settingHeading(L("ДВИЖОК","ENGINE"), symbol: "cpu.fill")
                    Text(L("Для диагностики и управления открой внутреннюю вкладку Hotd0g.","Open Hotd0g diagnostics to check status and control the engine."))
                        .nimeFont(size: 11, weight: .medium, design: .rounded)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                    utilityRow(title: L("Настройки Hotd0g","Hotd0g settings"), detail: L("Статус подключения и диагностика","Connection status and diagnostics"), icon: "gearshape.fill", accessibilityID: "open-hotd0g-settings-button") {
                        settingsSection = .engine
                    }
                }
            }

            GlassCard(surface: .quiet) {
                VStack(alignment: .leading, spacing: 13) {
                    settingHeading(L("УТИЛИТЫ","UTILITIES"), symbol: "wrench.and.screwdriver.fill")
                    utilityRow(title: L("Подключить Hotd0g","Connect Hotd0g"), detail: L("Проверить системный канал","Check the system channel"), icon: "bolt.horizontal.circle.fill") {
                        haptic(.light)
                        model.connect()
                    }
                    settingsDivider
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

            GlassCard(surface: .quiet) {
                VStack(alignment: .leading, spacing: 11) {
                    settingHeading(L("О ПРОЕКТЕ","ABOUT"), symbol: "info.circle.fill")
                    HStack {
                        Text(L("Автор","Author"))
                            .nimeFont(size: 13, weight: .semibold, design: .rounded)
                            .foregroundStyle(.primary)
                        Spacer()
                        Text("@clugg")
                            .nimeFont(size: 12, weight: .medium, design: .rounded)
                            .foregroundStyle(.secondary)
                    }
                    settingsDivider
                    externalLinkRow(
                        title: L("Telegram автора", "Author Telegram"),
                        detail: L("Связаться с @clugg","Contact @clugg"),
                        icon: "paperplane.fill",
                        url: URL(string: "https://t.me/clugg")!,
                        accessibilityID: "author-telegram-link"
                    )
                    settingsDivider
                    externalLinkRow(
                        title: L("GitHub проекта", "Project GitHub"),
                        detail: L("Исходный код и обновления", "Source code and updates"),
                        icon: "chevron.left.forwardslash.chevron.right",
                        url: URL(string: "https://github.com/X1whey/Nime")!,
                        accessibilityID: "project-github-link"
                    )
                }
            }

            Text("NIME  ·  PosterBoard Studio  ·  BUILD \(Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "—")")
                .nimeFont(size: 9, weight: .bold, design: .rounded)
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 10)
        }
    }

    private func customizationSlider(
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

    private var logsScreen: some View {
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
            .padding(.top, toolDetailTopPadding)
            .padding(.bottom, 16)
        }
        .nimeTransparentScrollSurface()
        .safeAreaInset(edge: .bottom, spacing: 0) {
            Color.clear.frame(height: bottomScrollClearance).accessibilityHidden(true)
        }
    }

    private func pageTitle(_ title: String, subtitle: String) -> some View {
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

    private var selectedThemeBinding: Binding<NIMETheme> {
        Binding(
            get: { themeManager.theme },
            set: { selectTheme($0) }
        )
    }

    /// The single UI entry point for theme changes; ThemeManager owns and persists the value.
    private func selectTheme(_ theme: NIMETheme) {
        haptic(.light)
        guard palette != theme else { return }
        // Publish theme changes without animation so TabView never displays a stale tint while switching tabs.
        var transaction = Transaction()
        transaction.animation = nil
        withTransaction(transaction) {
            themeManager.select(theme)
        }
    }

    private func settingHeading(_ title: String, symbol: String) -> some View {
        HStack(spacing: 7) {
            Image(systemName: symbol)
                .foregroundStyle(accentColor)
            Text(title)
                .foregroundStyle(readableAccentText)
        }
        .nimeFont(size: 10, weight: .bold, design: .rounded)
    }

    private func settingToggle(_ title: String, subtitle: String, icon: String, isOn: Binding<Bool>) -> some View {
        GlassToggleRow(title: title, subtitle: subtitle, icon: icon, isOn: isOn, tint: accentColor)
    }

    private var settingsDivider: some View {
        Rectangle()
            .fill(palette.separatorColor)
            .frame(height: 1)
            .padding(.leading, 35)
    }

    private func externalLinkRow(title: String, detail: String, icon: String, url: URL, accessibilityID: String) -> some View {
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
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier(accessibilityID)
    }

    private func utilityRow(title: String, detail: String, icon: String, tint: Color? = nil, accessibilityID: String? = nil, action: @escaping () -> Void) -> some View {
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
        .buttonStyle(.plain)
        .accessibilityIdentifier(accessibilityID ?? "")
    }

    private func smallAction(title: String, icon: String, tint: Color, accessibilityID: String? = nil, action: @escaping () -> Void) -> some View {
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

    private func selectionHaptic() {
        guard hapticsEnabled else { return }
        hapticEvent = .selection
        hapticTrigger &+= 1
    }

    private func haptic(_ style: UIImpactFeedbackGenerator.FeedbackStyle) {
        guard hapticsEnabled else { return }
        switch style {
        case .light: hapticEvent = .light
        case .heavy: hapticEvent = .heavy
        default: hapticEvent = .medium
        }
        hapticTrigger &+= 1
    }
}
