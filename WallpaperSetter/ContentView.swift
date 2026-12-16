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
    @Published var passcodeSummary = "Поддерживаются архивы .passthm с проверенными PNG клавиш."

    var statusIsError: Bool {
        ["Hotd0g недоступен", "файл не поддерживается", "не вышло"].contains(status)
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
        passcodeSummary = "Проверяю архив и доступ Hotd0g…"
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
        passcodeSummary = "Сбрасываю кэш клавиш для темы Apple…"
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
        passcodeSummary = "Возвращаю сохранённые оригиналы клавиш…"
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
    case home
    case passwords
    case settings
    case logs
    case tweaks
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
    case general = "Основные"
    case customization = "Кастомизация"
    case engine = "Движок"

    var id: String { rawValue }
}

struct ContentView: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var colorScheme
    @StateObject private var model = AppModel()
    @StateObject private var themeManager = ThemeManager()
    @State private var showImporter = false
    @State private var showPasscodeImporter = false
    @State private var selectedTab: MainTab = .home
    @State private var settingsSection: SettingsSection = .general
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

    var body: some View {
        ZStack(alignment: .top) {
            TabView(selection: $selectedTab) {
                    homeScreen
                        .modifier(TransparentTabPage())
                        .tabItem {
                            Label("Обои", systemImage: "photo.on.rectangle")
                                .accessibilityIdentifier("tab-home")
                        }
                        .tag(MainTab.home)

                    passwordsScreen
                        .modifier(TransparentTabPage())
                        .tabItem {
                            Label("Пароли", systemImage: "circle.grid.3x3.fill")
                                .accessibilityIdentifier("tab-passwords")
                        }
                        .tag(MainTab.passwords)

                    settingsScreen
                        .modifier(TransparentTabPage())
                        .tabItem {
                            Label("Настройки", systemImage: "gearshape.fill")
                                .accessibilityIdentifier("tab-settings")
                        }
                        .tag(MainTab.settings)

                    logsScreen
                        .modifier(TransparentTabPage())
                        .tabItem {
                            Label("Журнал", systemImage: "doc.text.fill")
                                .accessibilityIdentifier("tab-logs")
                        }
                        .tag(MainTab.logs)

                    TweaksView(
                        topInset: floatingHeaderClearance,
                        onOpenWallpapers: { selectedTab = .home },
                        onOpenPasswords: { selectedTab = .passwords }
                    )
                        .modifier(TransparentTabPage())
                        .tabItem {
                            Label("Твики", systemImage: "wand.and.stars")
                                .accessibilityIdentifier("tab-tweaks")
                        }
                        .tag(MainTab.tweaks)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(Color.clear)
                .modifier(TransparentTabBarBackground())
                .tint(accentColor)
                // Theme changes must not inherit a tab-transition animation: the tint is shared by every tab.
                .transaction { transaction in transaction.animation = nil }
                .animation(NIMEAnimation.spring(reduceMotion: reduceMotion), value: selectedTab)

                header
                    .padding(.horizontal, 20)
                    .padding(.top, 8)
                    .zIndex(2)
        }
        .background {
            ThemeBackground(theme: palette, accent: accentColor)
                .ignoresSafeArea(.all)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
                .accessibilityIdentifier("theme-background-layer")
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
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
        .alert("Открыть PosterBoard", isPresented: $model.showRefreshHelp) {
            Button("Открыть PosterBoard") {
                haptic(.light)
                let opened = Engine.openPosterBoard()
                model.append(opened ? "PosterBoard открыт через LaunchServices" : "LaunchServices не смог открыть PosterBoard")
            }
            Button("Позже", role: .cancel) { }
        } message: {
            Text("После запуска закрой PosterBoard через переключатель приложений и открой галерею обоев на экране блокировки. Перезагрузка всего устройства не требуется")
        }
        .confirmationDialog("Удалить обои, установленные приложением?", isPresented: $showResetConfirmation, titleVisibility: .visible) {
            Button("Очистить галерею", role: .destructive) {
                haptic(.heavy)
                model.reset(engine: installEngine)
            }
            .accessibilityIdentifier("reset-confirm-button")
            Button("Отмена", role: .cancel) { }
                .accessibilityIdentifier("reset-cancel-button")
        } message: {
            Text("Будут удалены только дескрипторы, записанные этим приложением и сохранённые в его manifest. Системные и сторонние записи не из manifest останутся нетронутыми.")
        }
        .onChange(of: selectedTab) { _ in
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
        GlassNavigation(title: "NIME", subtitle: "Студия обоев", isBusy: model.busy, isReady: model.engineConnected, tint: accentColor)
    }

    private var homeScreen: some View {
        ScrollView(showsIndicators: false) {
            VStack(alignment: .leading, spacing: 16) {
                VStack(alignment: .leading, spacing: 5) {
                    Text("КОЛЛЕКЦИЯ")
                        .nimeFont(size: 10, weight: .bold, design: .rounded)
                        .foregroundStyle(readableAccentText)
                    Text("Твои обои")
                        .nimeFont(size: 35, weight: .heavy, design: .rounded)
                        .foregroundStyle(.primary)
                    Text("Импортируй и применяй обои в формате .tendies")
                        .nimeFont(size: 14, weight: .medium, design: .rounded)
                        .lineSpacing(3)
                        .foregroundStyle(.secondary)
                        .padding(.top, 3)
                }
                .padding(.top, 8)

                HStack(alignment: .firstTextBaseline) {
                    Text("Мои обои")
                        .nimeFont(size: 29, weight: .bold)
                        .foregroundStyle(.primary)
                    Spacer()
                    Text(model.importedName == nil ? "0 ФАЙЛОВ" : "1 ФАЙЛ")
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
                                    Text(model.currentArchiveInstalled ? "Установка подтверждена" : "Импортировано · не установлено")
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
                                Label("Выбрать другие обои", systemImage: "arrow.triangle.2.circlepath")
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
                            Text("Здесь пока пусто")
                                .nimeFont(size: 16, weight: .semibold)
                                .foregroundStyle(.primary)
                            Text("Добавь первый набор обоев")
                                .nimeFont(size: 12, weight: .regular)
                                .foregroundStyle(.secondary)
                            GlassButton {
                                haptic(.light)
                                showImporter = true
                            } label: {
                                Label("Выбрать обои", systemImage: "folder.badge.plus")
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
                            Text(model.busy ? "Устанавливаю…" : "Применить обои")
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
                        smallAction(title: "Очистить", icon: "trash", tint: Color(red: 1, green: 0.45, blue: 0.48), accessibilityID: "home-reset-button") {
                            haptic(.light)
                            if confirmReset { showResetConfirmation = true } else { model.reset(engine: installEngine) }
                        }
                        smallAction(title: "PosterBoard", icon: "rectangle.stack.fill", tint: accentColor, accessibilityID: "home-posterboard-button") {
                            haptic(.light)
                            let opened = Engine.openPosterBoard()
                            model.append(opened ? "PosterBoard открыт через LaunchServices" : "LaunchServices не смог открыть PosterBoard")
                        }
                    }
                }

                if !model.busy && model.status != "готово" {
                    HStack(spacing: 8) {
                        Circle()
                            .fill(model.status == "Hotd0g подключён" ? Color.green : accentColor)
                            .frame(width: 7, height: 7)
                        Text(model.status)
                            .nimeFont(size: 10, weight: .medium, design: .rounded)
                            .foregroundStyle(.secondary)
                            .nimeOpacityContentTransition()
                        Spacer()
                        Button("Диагностика") {
                            haptic(.light)
                            selectedTab = .settings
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

    private var engineSettings: some View {
        VStack(alignment: .leading, spacing: pageSectionSpacing) {
            GlassCard(surface: .featured) {
                VStack(alignment: .leading, spacing: 14) {
                    settingHeading("СОСТОЯНИЕ HOTD0G", symbol: "bolt.horizontal.circle.fill")
                    HStack(spacing: 12) {
                        Image(systemName: model.busy ? "arrow.triangle.2.circlepath" : (model.status == "Hotd0g подключён" ? "checkmark.shield.fill" : "exclamationmark.shield.fill"))
                            .modifier(NIMEActivityRotation(isActive: model.busy))
                            .nimeSymbolContentTransition()
                            .nimeFont(size: 20, weight: .semibold)
                            .foregroundStyle(accentColor)
                            .frame(width: 44, height: 44)
                            .background(accentColor.opacity(0.14), in: RoundedRectangle(cornerRadius: 15, style: .continuous))
                        VStack(alignment: .leading, spacing: 4) {
                            Text(model.status)
                                .nimeFont(size: 14, weight: .semibold, design: .rounded)
                                .foregroundStyle(.primary)
                                .nimeOpacityContentTransition()
                            Text("Hotd0g · проверка фактического доступа")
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
                    Text("Поддержка зависит от версии iOS, состояния устройства и наличия системного кэша. NIME проверяет доступ перед операцией и не считает неподтверждённый ответ успешным.")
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
                    Text(model.busy ? "Проверяю…" : "Проверить Hotd0g")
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
                    Text("После установки обоев открой PosterBoard, закрой его через переключатель приложений и снова открой галерею обоев. Перезагрузка устройства обычно не требуется.")
                        .nimeFont(size: 11, weight: .medium, design: .rounded)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                    GlassButton {
                        haptic(.light)
                        let opened = Engine.openPosterBoard()
                        model.append(opened ? "PosterBoard открыт через LaunchServices" : "LaunchServices не смог открыть PosterBoard")
                    } label: {
                        HStack(spacing: 8) {
                            Image(systemName: "arrow.up.right.square").foregroundStyle(accentColor).accessibilityHidden(true)
                            Text("Открыть PosterBoard").foregroundStyle(readableAccentText)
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
                        settingHeading("ПОСЛЕДНЯЯ ДИАГНОСТИКА", symbol: "waveform.path.ecg")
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
                pageTitle("Пароли", subtitle: "Темы экрана ввода код-пароля")
                GlassCard(surface: .featured) {
                    VStack(alignment: .leading, spacing: 13) {
                        settingHeading("ТЕМА КОД-ПАРОЛЯ", symbol: "circle.grid.3x3.fill")
                        Text("Импортируй совместимую тему .passthm. Перед установкой NIME проверит структуру ZIP и изображения, затем запросит доступ Hotd0g только к найденному кэшу TelephonyUI.")
                            .nimeFont(size: 12, weight: .medium, design: .rounded)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                        Text("Сначала открой системный экран ввода код-пароля, чтобы iOS создала кэш клавиш, затем вернись сюда. Поддержка зависит от версии iOS и состояния устройства.")
                            .nimeFont(size: 11, weight: .medium, design: .rounded)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                        VStack(alignment: .leading, spacing: 6) {
                            Text("СПОСОБ ДОСТУПА HOTD0G")
                                .font(.system(size: 10, weight: .bold, design: .rounded))
                                .foregroundStyle(.secondary)
                            Picker("Способ доступа", selection: $passcodeGrantStrategy) {
                                ForEach(PasscodeGrantStrategy.allCases) { strategy in
                                    Text(strategy.title).tag(strategy.rawValue)
                                }
                            }
                            .pickerStyle(.menu)
                            Text("NIME меняет только существующие файлы клавиш в кэше TelephonyUI. Если вариант из темы отсутствует в кэше, он пропускается. Установка подтверждается только после проверки содержимого и записи.")
                                .nimeFont(size: 10, weight: .medium, design: .rounded)
                                .foregroundStyle(.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        GlassButton(prominent: true) {
                            haptic(.light)
                            showPasscodeImporter = true
                        } label: {
                            Label("Выбрать тему .passthm", systemImage: "square.and.arrow.down")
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
                        settingHeading("ВОССТАНОВЛЕНИЕ", symbol: "arrow.uturn.backward.circle.fill")
                        Text("Сброс удаляет только кэшированные файлы клавиш TelephonyUI. После открытия экрана код-пароля iOS должна заново создать стандартные изображения Apple — это не зависит от того, какое приложение установило тему.")
                            .nimeFont(size: 11, weight: .medium, design: .rounded)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                        GlassButton {
                            haptic(.light)
                            model.restorePasscodeOriginals()
                        } label: {
                            Label("Вернуть оригиналы из копии NIME", systemImage: "arrow.counterclockwise")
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
                            Label("Вернуть тему Apple", systemImage: "arrow.uturn.backward")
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
            .padding(.top, floatingHeaderClearance)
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
                pageTitle("Настройки", subtitle: settingsSection == .engine ? "Диагностика и управление Hotd0g" : "Подстрой приложение под себя")

                Picker("Раздел настроек", selection: $settingsSection) {
                    ForEach(SettingsSection.allCases) { section in
                        Text(section.rawValue)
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

    private var customizationSettings: some View {
        VStack(alignment: .leading, spacing: 17) {
            GlassCard(surface: .featured) {
                VStack(alignment: .leading, spacing: 15) {
                    settingHeading("ЦВЕТ ИНТЕРФЕЙСА", symbol: "paintpalette.fill")
                    Picker("Цвет интерфейса", selection: selectedThemeBinding) {
                        ForEach(NIMETheme.allCases) { theme in
                            Text(theme.rawValue == NIMETheme.custom.rawValue ? "Свой" : theme.rawValue)
                                .nimeFont(size: 10, weight: .semibold, design: .rounded)
                                .minimumScaleFactor(0.78)
                                .lineLimit(1)
                                .tag(theme)
                                .accessibilityIdentifier("theme-\(theme.id)")
                        }
                    }
                    .pickerStyle(.segmented)
                    .accessibilityLabel("Готовая палитра или собственный цвет")
                    .accessibilityIdentifier("theme-picker")

                    ColorPicker("Свой оттенок", selection: customAccentBinding, supportsOpacity: false)
                        .nimeFont(size: 13, weight: .semibold, design: .rounded)
                        .accessibilityIdentifier("custom-accent-color-picker")

                    if themeManager.hasCustomAccent {
                        Text("\(themeManager.customAccentHex ?? "") · цвет сразу применяется ко всему интерфейсу")
                            .nimeFont(size: 10, weight: .medium, design: .monospaced)
                            .foregroundStyle(.secondary)
                            .accessibilityIdentifier("custom-accent-hex")
                        customizationSlider(
                            title: "Яркость оттенка",
                            subtitle: "Настрой светлоту, не меняя выбранный тон",
                            symbol: "sun.max.fill",
                            value: customBrightnessBinding,
                            range: 0.35...1.0,
                            identifier: "custom-accent-brightness-slider"
                        )
                        Button("Сбросить свой цвет") { selectTheme(.ice) }
                            .nimeFont(size: 12, weight: .semibold, design: .rounded)
                            .foregroundStyle(readableAccentText)
                            .tint(accentColor)
                            .accessibilityIdentifier("reset-custom-accent-button")
                    }
                }
            }

            GlassCard(surface: .quiet) {
                VStack(alignment: .leading, spacing: 17) {
                    settingHeading("ОФОРМЛЕНИЕ", symbol: "paintbrush.pointed")
                    customizationSlider(
                        title: "Интенсивность волн",
                        subtitle: "Яркость цветных световых лент фона",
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
                    settingToggle("Тактильный отклик", subtitle: "Лёгкая вибрация кнопок", icon: "waveform", isOn: $hapticsEnabled)
                    settingsDivider
                    settingToggle("Открыть PosterBoard после установки", subtitle: "Предложить перейти к системным обоям", icon: "rectangle.stack.fill", isOn: $autoOpenPosterBoard)
                    settingsDivider
                    settingToggle("Подтверждать очистку", subtitle: "Защита от случайного удаления", icon: "exclamationmark.shield.fill", isOn: $confirmReset)
                    settingsDivider
                    settingToggle("Сохранять журнал", subtitle: "Хранить диагностику между запусками", icon: "doc.text.fill", isOn: $saveLogs)
                }
            }

            GlassCard(surface: .quiet) {
                VStack(alignment: .leading, spacing: 11) {
                    settingHeading("ДВИЖОК", symbol: "cpu.fill")
                    Text("Для диагностики и управления открой внутреннюю вкладку Hotd0g.")
                        .nimeFont(size: 11, weight: .medium, design: .rounded)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                    utilityRow(title: "Настройки Hotd0g", detail: "Статус подключения и диагностика", icon: "gearshape.fill", accessibilityID: "open-hotd0g-settings-button") {
                        settingsSection = .engine
                    }
                }
            }

            GlassCard(surface: .quiet) {
                VStack(alignment: .leading, spacing: 13) {
                    settingHeading("УТИЛИТЫ", symbol: "wrench.and.screwdriver.fill")
                    utilityRow(title: "Подключить Hotd0g", detail: "Проверить системный канал", icon: "bolt.horizontal.circle.fill") {
                        haptic(.light)
                        model.connect()
                    }
                    settingsDivider
                    utilityRow(title: "Удалить все обои", detail: "Включая системные Apple и сторонние", icon: "trash.fill", tint: Color(red: 1, green: 0.35, blue: 0.42), accessibilityID: "clear-all-wallpapers-button") {
                        haptic(.light)
                        showClearAllWallpapersConfirmation = true
                    }
                    .confirmationDialog("Удалить вообще все обои?", isPresented: $showClearAllWallpapersConfirmation, titleVisibility: .visible) {
                        Button("Удалить все, включая системные Apple", role: .destructive) {
                            haptic(.heavy)
                            model.resetAllWallpapers(engine: installEngine)
                        }
                        .accessibilityIdentifier("clear-all-wallpapers-confirm-button")
                        Button("Отмена", role: .cancel) { }
                    } message: {
                        Text("Это удалит все распознанные дескрипторы из хранилищ PosterBoard: NIME, сторонних приложений и системные/заводские Apple. Записи не входят в резервную копию NIME; восстановление может потребовать обновления iOS. Продолжайте только если готовы потерять их.")
                    }
                    settingsDivider
                    utilityRow(title: "Очистить журнал", detail: "Удалить сохранённую диагностику", icon: "trash.slash.fill", tint: Color(red: 1, green: 0.48, blue: 0.50)) {
                        haptic(.light)
                        model.clearLogs()
                    }
                }
            }

            GlassCard(surface: .quiet) {
                VStack(alignment: .leading, spacing: 11) {
                    settingHeading("О ПРОЕКТЕ", symbol: "info.circle.fill")
                    HStack {
                        Text("Автор")
                            .nimeFont(size: 13, weight: .semibold, design: .rounded)
                            .foregroundStyle(.primary)
                        Spacer()
                        Text("@clugg")
                            .nimeFont(size: 12, weight: .medium, design: .rounded)
                            .foregroundStyle(.secondary)
                    }
                    settingsDivider
                    externalLinkRow(
                        title: "Telegram автора",
                        detail: "Связаться с @clugg",
                        icon: "paperplane.fill",
                        url: URL(string: "https://t.me/clugg")!,
                        accessibilityID: "author-telegram-link"
                    )
                    settingsDivider
                    externalLinkRow(
                        title: "GitHub проекта",
                        detail: "Исходный код и обновления",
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
                pageTitle("Журнал", subtitle: "Диагностика установки и PosterBoard")

                GlassCard {
                    ScrollView {
                        Text(model.logText.isEmpty ? "Пока пусто. После проверки или установки здесь появится журнал." : model.logText)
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
                    model.append("журнал скопирован в буфер обмена")
                } label: {
                    HStack(spacing: 8) {
                        Image(systemName: "doc.on.doc.fill")
                            .foregroundStyle(accentColor)
                            .accessibilityHidden(true)
                        Text("Скопировать журнал")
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
