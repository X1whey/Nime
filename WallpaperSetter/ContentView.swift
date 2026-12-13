import SwiftUI
import UniformTypeIdentifiers
import UIKit

final class AppModel: ObservableObject {
    @Published var logText = ""
    @Published var busy = false
    @Published var status = "движок не подключён"
    @Published var importedName: String?
    @Published var summary = ""
    @Published var showRefreshHelp = false
    @Published var passcodeThemeName: String?
    @Published var passcodeThemeAssetCount = 0
    @Published var passcodeThemeBusy = false
    @Published var passcodeThemeSummary = ""
    @Published var hasPasscodeThemeBackup = false

    private var importedURL: URL?
    private var passcodeThemeURL: URL?
    private lazy var installer = Installer { [weak self] line in self?.append(line) }
    private lazy var passcodeThemeInstaller = PasscodeThemeInstaller { [weak self] line in self?.append(line) }

    init() {
        UserDefaults.standard.register(defaults: ["saveLogs": true])
        Engine.setLogHandler { [weak self] line in self?.append(line) }
        let build = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "?"
        if UserDefaults.standard.bool(forKey: "saveLogs") {
            logText = UserDefaults.standard.string(forKey: "savedLogs") ?? ""
        }
        let documents = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        let savedTheme = documents.appendingPathComponent("PasscodeThemes/selected.passthm")
        if FileManager.default.fileExists(atPath: savedTheme.path) {
            passcodeThemeURL = savedTheme
            passcodeThemeName = UserDefaults.standard.string(forKey: "selectedPasscodeThemeName") ?? savedTheme.lastPathComponent
        }
        append("WallpaperSetter build \(build)")
        DispatchQueue.main.async { self.hasPasscodeThemeBackup = self.passcodeThemeInstaller.hasBackup }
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
                self.status = result.ok ? "движок подключён" : "движок недоступен"
                self.append(result.detail)
            }
        }
    }

    func take(file url: URL) {
        guard !busy else { return }
        busy = true
        status = "читаю выбранный файл…"

        DispatchQueue.global(qos: .userInitiated).async {
            let scoped = url.startAccessingSecurityScopedResource()
            defer { if scoped { url.stopAccessingSecurityScopedResource() } }

            let fm = FileManager.default
            let documents = fm.urls(for: .documentDirectory, in: .userDomainMask)[0]
            let destination = documents.appendingPathComponent(url.lastPathComponent)
            let staging = documents.appendingPathComponent(".import-\(UUID().uuidString)")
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
                    self.importedName = destination.lastPathComponent
                    self.summary = ""
                    self.append("файл принят: \(destination.lastPathComponent)")
                }
            } catch {
                try? fm.removeItem(at: staging)
                DispatchQueue.main.async {
                    self.busy = false
                    self.status = "файл не поддерживается"
                    if error is ZipExtractor.ZipError {
                        self.summary = "Формат не подходит. Нужен архив tendies/ZIP с дескрипторами обоев."
                    } else {
                        self.summary = "Не удалось прочитать файл: \(error.localizedDescription)"
                    }
                    self.append("файл не принят: \(error.localizedDescription)")
                }
            }
        }
    }

    func takePasscodeTheme(file url: URL) {
        guard !busy, !passcodeThemeBusy else { return }
        passcodeThemeBusy = true
        passcodeThemeSummary = "Проверяю архив .passthm…"

        DispatchQueue.global(qos: .userInitiated).async {
            let scoped = url.startAccessingSecurityScopedResource()
            defer { if scoped { url.stopAccessingSecurityScopedResource() } }
            let fileManager = FileManager.default
            let documents = fileManager.urls(for: .documentDirectory, in: .userDomainMask)[0]
            let themeDirectory = documents.appendingPathComponent("PasscodeThemes", isDirectory: true)
            let staging = themeDirectory.appendingPathComponent(".import-\(UUID().uuidString).passthm")
            let validation = fileManager.temporaryDirectory.appendingPathComponent("passthm-check-\(UUID().uuidString)", isDirectory: true)

            do {
                try fileManager.createDirectory(at: themeDirectory, withIntermediateDirectories: true)
                try fileManager.copyItem(at: url, to: staging)
                let assets = try PasscodeThemePackage.read(archive: staging, to: validation)
                try? fileManager.removeItem(at: validation)
                let destination = themeDirectory.appendingPathComponent("selected.passthm")
                if fileManager.fileExists(atPath: destination.path) { try fileManager.removeItem(at: destination) }
                try fileManager.moveItem(at: staging, to: destination)
                DispatchQueue.main.async {
                    self.passcodeThemeBusy = false
                    self.passcodeThemeURL = destination
                    self.passcodeThemeName = url.lastPathComponent
                    UserDefaults.standard.set(url.lastPathComponent, forKey: "selectedPasscodeThemeName")
                    self.passcodeThemeAssetCount = assets.count
                    self.passcodeThemeSummary = "Архив проверен · подготовлено клавиш: \(assets.count)"
                    self.append(".passthm принят: \(url.lastPathComponent), клавиш: \(assets.count)")
                }
            } catch {
                try? fileManager.removeItem(at: staging)
                try? fileManager.removeItem(at: validation)
                DispatchQueue.main.async {
                    self.passcodeThemeBusy = false
                    self.passcodeThemeSummary = "Не удалось открыть .passthm: \(error.localizedDescription)"
                    self.append(".passthm не принят: \(error.localizedDescription)")
                }
            }
        }
    }

    func applyPasscodeTheme() {
        guard !busy, !passcodeThemeBusy, let archive = passcodeThemeURL else { return }
        passcodeThemeBusy = true
        passcodeThemeSummary = "Создаю резервную копию и проверяю доступ к клавиатуре…"
        DispatchQueue.global(qos: .userInitiated).async {
            do {
                let report = try self.passcodeThemeInstaller.apply(archive: archive)
                DispatchQueue.main.async {
                    self.passcodeThemeBusy = false
                    self.hasPasscodeThemeBackup = true
                    self.passcodeThemeSummary = "Записано клавиш: \(report.filesWritten) · каталоги: \(report.directories.joined(separator: ", ")). Перезагрузи устройство для обновления клавиатуры."
                }
            } catch {
                DispatchQueue.main.async {
                    self.passcodeThemeBusy = false
                    self.hasPasscodeThemeBackup = self.passcodeThemeInstaller.hasBackup
                    self.passcodeThemeSummary = error.localizedDescription
                    self.append("применение .passthm не удалось: \(error.localizedDescription)")
                }
            }
        }
    }

    func revertPasscodeTheme() {
        guard !busy, !passcodeThemeBusy else { return }
        passcodeThemeBusy = true
        passcodeThemeSummary = "Восстанавливаю исходные изображения клавиатуры…"
        DispatchQueue.global(qos: .userInitiated).async {
            do {
                let report = try self.passcodeThemeInstaller.revert()
                DispatchQueue.main.async {
                    self.passcodeThemeBusy = false
                    self.hasPasscodeThemeBackup = self.passcodeThemeInstaller.hasBackup
                    if report.directoriesStillPending.isEmpty {
                        self.passcodeThemeSummary = "Стандартная клавиатура восстановлена · файлов: \(report.filesRestored). Перезагрузи устройство для обновления."
                    } else {
                        self.passcodeThemeSummary = "Откат частичный. Восстановлено: \(report.directoriesRestored.joined(separator: ", ")). Нет доступа к: \(report.directoriesStillPending.joined(separator: ", ")). Повтори позже."
                    }
                }
            } catch {
                DispatchQueue.main.async {
                    self.passcodeThemeBusy = false
                    self.hasPasscodeThemeBackup = self.passcodeThemeInstaller.hasBackup
                    self.passcodeThemeSummary = error.localizedDescription
                    self.append("откат .passthm не удался: \(error.localizedDescription)")
                }
            }
        }
    }

    func install(openPosterBoardAfterward: Bool, engine: InstallEngine) {
        guard !busy, !passcodeThemeBusy, let archive = importedURL else { return }
        busy = true
        status = "устанавливаю…"
        summary = "Проверяю архив и хранилище PosterBoard…"
        DispatchQueue.global(qos: .userInitiated).async {
            do {
                let report = try self.installer.install(archive: archive, engine: engine)
                DispatchQueue.main.async {
                    self.busy = false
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
        guard !busy, !passcodeThemeBusy else { return }
        busy = true
        status = "очищаю галерею…"
        DispatchQueue.global(qos: .userInitiated).async {
            do {
                try self.installer.reset(engine: engine)
                DispatchQueue.main.async {
                    self.busy = false
                    self.status = "галерея очищена"
                    self.summary = "Дескрипторы удалены. Открой галерею обоев заново; полная перезагрузка не нужна."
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
}

enum MainTab: Hashable {
    case home
    case engine
    case settings
    case logs
}

enum SettingsSection: String, CaseIterable, Identifiable {
    case general = "Основные"
    case customization = "Кастомизация"

    var id: String { rawValue }
}

struct ContentView: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var colorScheme
    @StateObject private var model = AppModel()
    @StateObject private var themeManager = ThemeManager()
    @State private var showImporter = false
    @State private var showPasscodeThemeImporter = false
    @State private var selectedTab: MainTab = .home
    @State private var settingsSection: SettingsSection = .general
    @State private var showResetConfirmation = false
    @AppStorage("glassTransparency") private var glassTransparency = 0.72
    @AppStorage("backgroundWaveIntensity") private var backgroundWaveIntensity = 0.82
    @AppStorage("appTextScale") private var appTextScale = 1.0
    @AppStorage("hapticsEnabled") private var hapticsEnabled = true
    @AppStorage("autoOpenPosterBoard") private var autoOpenPosterBoard = true
    @AppStorage("confirmReset") private var confirmReset = true
    @AppStorage("saveLogs") private var saveLogs = true
    @AppStorage("installEngine") private var installEngineRaw = InstallEngine.automatic.rawValue

    private var installEngine: InstallEngine { InstallEngine(rawValue: installEngineRaw) ?? .automatic }
    private var palette: NIMETheme { themeManager.theme }
    /// Accent-colored labels use a softer neutral foreground for reliable contrast and lower OLED luminance.
    private var readableAccentText: Color {
        colorScheme == .dark
            ? Color(red: 0.87, green: 0.88, blue: 0.91)
            : Color(red: 0.20, green: 0.21, blue: 0.24)
    }
    private let bottomScrollClearance: CGFloat = 104

    var body: some View {
        ZStack {
            ThemeBackground(theme: palette)
                .ignoresSafeArea()
                .allowsHitTesting(false)
                .accessibilityHidden(true)
                .accessibilityIdentifier("theme-background-layer")
                .zIndex(0)

            VStack(spacing: 0) {
                header
                    .padding(.horizontal, 20)
                    .padding(.top, 8)

                TabView(selection: $selectedTab) {
                    homeScreen
                        .modifier(TransparentTabPage())
                        .tabItem {
                            Label("Обои", systemImage: "photo.on.rectangle")
                                .accessibilityIdentifier("tab-home")
                        }
                        .tag(MainTab.home)

                    engineScreen
                        .modifier(TransparentTabPage())
                        .tabItem {
                            Label("Движок", systemImage: "bolt.fill")
                                .accessibilityIdentifier("tab-engine")
                        }
                        .tag(MainTab.engine)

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
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(Color.clear)
                .modifier(TransparentTabBarBackground())
                .tint(palette.color)
                .animation(reduceMotion ? nil : .spring(response: 0.34, dampingFraction: 0.88), value: selectedTab)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .tint(palette.color)
        .animation(reduceMotion ? nil : .spring(response: 0.36, dampingFraction: 0.84), value: model.busy)
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.28), value: model.importedName)
        .environmentObject(themeManager)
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
        .sheet(isPresented: $showPasscodeThemeImporter) {
            TendiesDocumentPicker { selection in
                showPasscodeThemeImporter = false
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) {
                    switch selection {
                    case .selected(let url): model.takePasscodeTheme(file: url)
                    case .failed(let error): model.passcodeThemeSummary = "Не удалось открыть файл: \(error.localizedDescription)"
                    case .cancelled: break
                    }
                }
            }
            .ignoresSafeArea()
        }
        .alert("Открыть Wallpaper Studio", isPresented: $model.showRefreshHelp) {
            Button("Открыть PosterBoard") {
                haptic(.light)
                let opened = Engine.openPosterBoard()
                model.append(opened ? "PosterBoard открыт через LaunchServices" : "LaunchServices не смог открыть PosterBoard")
            }
            Button("Позже", role: .cancel) { }
        } message: {
            Text("После запуска закрой PosterBoard через переключатель приложений и открой галерею обоев на экране блокировки. Перезагрузка всего устройства не требуется")
        }
        .confirmationDialog("Удалить все сторонние дескрипторы?", isPresented: $showResetConfirmation, titleVisibility: .visible) {
            Button("Очистить галерею", role: .destructive) {
                haptic(.heavy)
                model.reset(engine: installEngine)
            }
            Button("Отмена", role: .cancel) { }
        } message: {
            Text("Это удалит сторонние дескрипторы обоев из поддерживаемых разделов PosterBoard")
        }
        .onChange(of: saveLogs) { enabled in
            if !enabled { UserDefaults.standard.removeObject(forKey: "savedLogs") }
        }
        .onChange(of: model.summary) { summary in
            guard !summary.isEmpty else { return }
            UIAccessibility.post(notification: .announcement, argument: summary)
        }
        .onChange(of: model.passcodeThemeSummary) { summary in
            guard !summary.isEmpty else { return }
            UIAccessibility.post(notification: .announcement, argument: summary)
        }
    }

    private var header: some View {
        GlassNavigation(title: "AETHER", subtitle: "Wallpaper Studio", isBusy: model.busy || model.passcodeThemeBusy, tint: palette.color)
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
                .padding(.top, 10)

                GlassButton(prominent: true) {
                    haptic(.light)
                    showImporter = true
                } label: {
                    HStack(spacing: 15) {
                        Image(systemName: "plus")
                            .nimeFont(size: 20, weight: .semibold)
                            .accessibilityHidden(true)
                        VStack(alignment: .leading, spacing: 4) {
                            Text(model.importedName == nil ? "Импортировать .tendies" : "Выбрать другой файл")
                                .nimeFont(size: 15, weight: .semibold)
                            Text(model.importedName ?? "Выбрать файл из «Файлов»")
                                .nimeFont(size: 11, weight: .medium)
                                .lineLimit(2)
                                .fixedSize(horizontal: false, vertical: true)
                                .opacity(0.8)
                        }
                        Spacer(minLength: 0)
                        Image(systemName: "arrow.up.right")
                            .nimeFont(size: 15, weight: .semibold)
                            .accessibilityHidden(true)
                    }
                    .frame(maxWidth: .infinity, minHeight: 66)
                    .contentShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                }
                .disabled(model.busy || model.passcodeThemeBusy)
                .opacity(model.busy || model.passcodeThemeBusy ? 0.60 : 1)

                HStack(alignment: .firstTextBaseline) {
                    Text("Мои обои")
                        .nimeFont(size: 22, weight: .bold)
                        .foregroundStyle(.primary)
                    Spacer()
                    Text(model.importedName == nil ? "0 ФАЙЛОВ" : "1 ФАЙЛ")
                        .nimeFont(size: 9, weight: .bold, design: .monospaced)
                        .foregroundStyle(.secondary)
                }
                .padding(.top, 1)

                if let name = model.importedName {
                    GlassCard {
                        HStack(spacing: 13) {
                            Image(systemName: "doc.zipper")
                                .nimeFont(size: 20, weight: .semibold)
                                .foregroundStyle(palette.color)
                                .frame(width: 48, height: 48)
                                .background(palette.color.opacity(0.14), in: RoundedRectangle(cornerRadius: 15, style: .continuous))
                            VStack(alignment: .leading, spacing: 4) {
                                Text(name)
                                    .nimeFont(size: 13, weight: .semibold, design: .rounded)
                                    .foregroundStyle(.primary)
                                    .lineLimit(2)
                                    .fixedSize(horizontal: false, vertical: true)
                                Text(model.status == "готово" ? "Установка подтверждена" : "Импортировано · не установлено")
                                    .nimeFont(size: 10, weight: .medium, design: .rounded)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer(minLength: 0)
                            Image(systemName: model.status == "готово" ? "checkmark.circle.fill" : "arrow.down.circle.fill")
                                .nimeFont(size: 18)
                                .foregroundStyle(model.status == "готово" ? Color.green : palette.color)
                        }
                    }
                } else {
                    GlassCard(surface: .featured) {
                        VStack(spacing: 12) {
                            Image(systemName: "photo.on.rectangle")
                                .nimeFont(size: 32, weight: .light)
                                .foregroundStyle(palette.color)
                            Text("Здесь пока пусто")
                                .nimeFont(size: 16, weight: .semibold)
                                .foregroundStyle(.primary)
                            Text("Добавь первый набор обоев")
                                .nimeFont(size: 12, weight: .regular)
                                .foregroundStyle(.secondary)
                        }
                        .frame(maxWidth: .infinity)
                        .frame(minHeight: 150)
                    }
                }

                if !model.summary.isEmpty {
                    Text(model.summary)
                        .nimeFont(size: 11, weight: .medium, design: .rounded)
                        .foregroundStyle(model.status == "не вышло" ? Color(red: 1, green: 0.42, blue: 0.44) : .secondary)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.horizontal, 3)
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
                            Spacer()
                            Image(systemName: "arrow.right")
                                .nimeFont(size: 13, weight: .semibold)
                                .accessibilityHidden(true)
                        }
                        .frame(maxWidth: .infinity, minHeight: 54)
                        .contentShape(Capsule())
                    }
                    .disabled(model.busy || model.passcodeThemeBusy)
                }

                passcodeThemeCard

                AdaptiveGlassContainer(spacing: 10) {
                    HStack(spacing: 10) {
                        smallAction(title: "Очистить", icon: "trash", tint: Color(red: 1, green: 0.45, blue: 0.48)) {
                            haptic(.light)
                            if confirmReset { showResetConfirmation = true } else { model.reset(engine: installEngine) }
                        }
                        smallAction(title: "PosterBoard", icon: "rectangle.stack.fill", tint: palette.color) {
                            haptic(.light)
                            let opened = Engine.openPosterBoard()
                            model.append(opened ? "PosterBoard открыт через LaunchServices" : "LaunchServices не смог открыть PosterBoard")
                        }
                    }
                }

                if !model.busy && model.status != "готово" {
                    HStack(spacing: 8) {
                        Circle()
                            .fill(model.status == "движок подключён" ? Color.green : palette.color)
                            .frame(width: 7, height: 7)
                        Text(model.status)
                            .nimeFont(size: 10, weight: .medium, design: .rounded)
                            .foregroundStyle(.secondary)
                        Spacer()
                        Button("Диагностика") {
                            haptic(.light)
                            selectedTab = .engine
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
        }
        .nimeTransparentScrollSurface()
        .safeAreaInset(edge: .bottom, spacing: 0) {
            Color.clear.frame(height: bottomScrollClearance).accessibilityHidden(true)
        }
    }

    private var passcodeThemeCard: some View {
        GlassCard(surface: .featured) {
            VStack(alignment: .leading, spacing: 12) {
                settingHeading("КЛАВИАТУРА КОД-ПАРОЛЯ", symbol: "circle.grid.3x3.fill")
                Text("Тема .passthm меняет только изображения цифровых клавиш. Код-пароль и настройки защиты не меняются. Перед установкой сохраняется резервная копия; применение зависит от доступности системного кэша на этой версии iOS.")
                    .nimeFont(size: 12, weight: .medium, design: .rounded)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)

                if let themeName = model.passcodeThemeName {
                    HStack(spacing: 8) {
                        Image(systemName: "keyboard")
                            .foregroundStyle(palette.color)
                            .accessibilityHidden(true)
                        VStack(alignment: .leading, spacing: 3) {
                            Text(themeName)
                                .nimeFont(size: 13, weight: .semibold, design: .rounded)
                                .foregroundStyle(.primary)
                                .lineLimit(2)
                                .fixedSize(horizontal: false, vertical: true)
                            if model.passcodeThemeAssetCount > 0 {
                                Text("Клавиш подготовлено: \(model.passcodeThemeAssetCount)")
                                    .nimeFont(size: 10, weight: .medium, design: .rounded)
                                    .foregroundStyle(.secondary)
                            }
                        }
                        Spacer(minLength: 0)
                    }
                }

                GlassButton {
                    haptic(.light)
                    showPasscodeThemeImporter = true
                } label: {
                    HStack(spacing: 8) {
                        Image(systemName: "folder.badge.plus")
                            .accessibilityHidden(true)
                        Text(model.passcodeThemeName == nil ? "Выбрать .passthm" : "Выбрать другую тему")
                            .nimeFont(size: 13, weight: .semibold, design: .rounded)
                    }
                    .frame(maxWidth: .infinity, minHeight: 46)
                }
                .disabled(model.busy || model.passcodeThemeBusy)
                .accessibilityIdentifier("choose-passthm-button")

                if model.passcodeThemeName != nil {
                    GlassButton(prominent: true) {
                        haptic(.medium)
                        model.applyPasscodeTheme()
                    } label: {
                        HStack(spacing: 8) {
                            if model.passcodeThemeBusy { ProgressView() }
                            else { Image(systemName: "checkmark.shield.fill").accessibilityHidden(true) }
                            Text(model.passcodeThemeBusy ? "Обработка…" : "Применить клавиатуру")
                                .nimeFont(size: 13, weight: .semibold, design: .rounded)
                        }
                        .frame(maxWidth: .infinity, minHeight: 48)
                    }
                    .disabled(model.busy || model.passcodeThemeBusy)
                    .accessibilityIdentifier("apply-passthm-button")
                }

                if model.hasPasscodeThemeBackup {
                    GlassButton {
                        haptic(.light)
                        model.revertPasscodeTheme()
                    } label: {
                        HStack(spacing: 8) {
                            Image(systemName: "arrow.uturn.backward")
                                .accessibilityHidden(true)
                            Text(model.passcodeThemeBusy ? "Восстанавливаю…" : "Вернуть стандартную клавиатуру")
                                .nimeFont(size: 12, weight: .semibold, design: .rounded)
                        }
                        .frame(maxWidth: .infinity, minHeight: 46)
                    }
                    .disabled(model.busy || model.passcodeThemeBusy)
                    .accessibilityIdentifier("revert-passthm-button")
                }

                if !model.passcodeThemeSummary.isEmpty {
                    Text(model.passcodeThemeSummary)
                        .nimeFont(size: 11, weight: .medium, design: .rounded)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityIdentifier("passcode-theme-status")
                }
            }
        }
    }

    private var engineScreen: some View {
        ScrollView(showsIndicators: false) {
            VStack(alignment: .leading, spacing: 17) {
                pageTitle("Системный доступ", subtitle: "Диагностика движка и PosterBoard")

                GlassCard(surface: .featured) {
                    VStack(alignment: .leading, spacing: 14) {
                        settingHeading("СОСТОЯНИЕ", symbol: "bolt.horizontal.circle.fill")
                        HStack(spacing: 12) {
                            Image(systemName: model.busy ? "arrow.triangle.2.circlepath" : (model.status == "движок подключён" ? "checkmark.shield.fill" : "exclamationmark.shield.fill"))
                                .nimeFont(size: 20, weight: .semibold)
                                .foregroundStyle(palette.color)
                                .frame(width: 44, height: 44)
                                .background(palette.color.opacity(0.14), in: RoundedRectangle(cornerRadius: 15, style: .continuous))
                            VStack(alignment: .leading, spacing: 4) {
                                Text(model.status)
                                    .nimeFont(size: 14, weight: .semibold, design: .rounded)
                                    .foregroundStyle(.primary)
                                Text("App Group: \(Engine.hasKamuiAppGroup ? "доступна" : "не обнаружена")")
                                    .nimeFont(size: 10, weight: .medium, design: .rounded)
                                    .foregroundStyle(Engine.hasKamuiAppGroup ? readableAccentText : .secondary)
                            }
                            Spacer()
                        }
                        Text("На iOS 27.2–27.2.1 используется Class-7 с App Group. На iOS 27.3 выбирай Legacy — он работает без App Group entitlement.")
                            .nimeFont(size: 11, weight: .medium, design: .rounded)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }

                GlassButton(prominent: true) {
                    haptic(.light)
                    model.connect()
                } label: {
                    Label(model.busy ? "Проверяю…" : "Проверить подключение", systemImage: "bolt.fill")
                        .nimeFont(size: 14, weight: .semibold)
                        .frame(maxWidth: .infinity, minHeight: 50)
                        .contentShape(Capsule())
                }
                .disabled(model.busy)

                GlassCard(surface: .quiet) {
                    VStack(alignment: .leading, spacing: 11) {
                        settingHeading("POSTERBOARD", symbol: "rectangle.stack.fill")
                        Text("После установки открой PosterBoard, закрой его через переключатель приложений и открой галерею обоев на экране блокировки. Полная перезагрузка устройства не требуется.")
                            .nimeFont(size: 11, weight: .medium, design: .rounded)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                        GlassButton {
                            haptic(.light)
                            let opened = Engine.openPosterBoard()
                            model.append(opened ? "PosterBoard открыт через LaunchServices" : "LaunchServices не смог открыть PosterBoard")
                        } label: {
                            HStack(spacing: 8) {
                                Image(systemName: "arrow.up.right.square")
                                    .foregroundStyle(palette.color)
                                    .accessibilityHidden(true)
                                Text("Открыть PosterBoard")
                                    .foregroundStyle(readableAccentText)
                            }
                            .nimeFont(size: 12, weight: .semibold, design: .rounded)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 8)
                        }
                    }
                }

                if !model.logText.isEmpty {
                    Text("Последняя диагностика: \(model.logText.components(separatedBy: .newlines).last ?? "—")")
                        .nimeFont(size: 10, weight: .regular, design: .monospaced)
                        .foregroundStyle(.secondary)
                        .lineLimit(3)
                        .textSelection(.enabled)
                }
            }
            .frame(maxWidth: 720, alignment: .leading)
            .frame(maxWidth: .infinity, alignment: .center)
            .padding(.horizontal, 20)
        }
        .nimeTransparentScrollSurface()
        .safeAreaInset(edge: .bottom, spacing: 0) {
            Color.clear.frame(height: bottomScrollClearance).accessibilityHidden(true)
        }
    }

    private var settingsScreen: some View {
        ScrollView(showsIndicators: false) {
            VStack(alignment: .leading, spacing: 17) {
                pageTitle("Настройки", subtitle: "Подстрой приложение под себя")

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
                .animation(reduceMotion ? nil : .easeInOut(duration: 0.2), value: settingsSection)

                if settingsSection == .customization {
                    customizationSettings
                } else {
                    generalSettings
                }
            }
            .frame(maxWidth: 720, alignment: .leading)
            .frame(maxWidth: .infinity, alignment: .center)
            .padding(.horizontal, 20)
        }
        .nimeTransparentScrollSurface()
        .safeAreaInset(edge: .bottom, spacing: 0) {
            Color.clear.frame(height: bottomScrollClearance).accessibilityHidden(true)
        }
    }

    private var customizationSettings: some View {
        VStack(alignment: .leading, spacing: 17) {
            GlassCard(surface: .featured) {
                VStack(alignment: .leading, spacing: 15) {
                    settingHeading("РАЗМЕР ТЕКСТА", symbol: "textformat.size")
                    customizationSlider(
                        title: "Масштаб текста",
                        subtitle: "Меняет подписи и элементы приложения; размер iOS тоже учитывается",
                        symbol: "textformat.size",
                        value: $appTextScale,
                        range: 0.85...1.35,
                        identifier: "app-text-scale-slider"
                    )
                }
            }

            GlassCard(surface: .featured) {
                VStack(alignment: .leading, spacing: 15) {
                    settingHeading("ЦВЕТ ИНТЕРФЕЙСА", symbol: "paintpalette.fill")
                    Picker("Цвет интерфейса", selection: selectedThemeBinding) {
                        ForEach(NIMETheme.allCases) { theme in
                            Text(theme.rawValue)
                                .nimeFont(size: 12, weight: .semibold, design: .rounded)
                                .tag(theme)
                                .accessibilityIdentifier("theme-\(theme.id)")
                        }
                    }
                    .labelsHidden()
                    .pickerStyle(.segmented)
                    .accessibilityIdentifier("theme-picker")
                }
            }

            GlassCard(surface: .quiet) {
                VStack(alignment: .leading, spacing: 17) {
                    settingHeading("СТЕКЛЯННЫЕ ПОВЕРХНОСТИ", symbol: "square.on.square")
                    customizationSlider(
                        title: "Прозрачность карточек",
                        subtitle: "Чем выше значение, тем сильнее виден фон",
                        symbol: "circle.lefthalf.filled",
                        value: $glassTransparency,
                        range: 0.2...0.95,
                        identifier: "glass-transparency-slider"
                    )
                    settingsDivider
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
            GlassCard(surface: .quiet) {
                VStack(alignment: .leading, spacing: 11) {
                    settingHeading("ДВИЖОК УСТАНОВКИ", symbol: "cpu.fill")
                    Picker("Движок", selection: $installEngineRaw) {
                        ForEach(InstallEngine.allCases) { engine in
                            Text(engine.title)
                                .nimeFont(size: 13, weight: .medium)
                                .tag(engine.rawValue)
                        }
                    }
                    .pickerStyle(.menu)
                    .tint(palette.color)

                    Text(installEngine.detail)
                        .nimeFont(size: 11, weight: .medium, design: .rounded)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }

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
                VStack(alignment: .leading, spacing: 13) {
                    settingHeading("УТИЛИТЫ", symbol: "wrench.and.screwdriver.fill")
                    utilityRow(title: "Подключить движок", detail: "Проверить системный канал", icon: "bolt.horizontal.circle.fill") {
                        haptic(.light)
                        model.connect()
                    }
                    settingsDivider
                    utilityRow(title: "Очистить журнал", detail: "Удалить сохранённую диагностику", icon: "trash.slash.fill", tint: Color(red: 1, green: 0.48, blue: 0.50)) {
                        haptic(.light)
                        model.clearLogs()
                    }
                }
            }

            Text("AETHER WALLPAPER STUDIO  ·  BUILD \(Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "—")")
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
                    .foregroundStyle(palette.color)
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
                .tint(palette.color)
                .accessibilityLabel(Text(title))
                .accessibilityValue(Text("\(Int(value.wrappedValue * 100)) процентов"))
                .accessibilityHint(Text(subtitle))
                .accessibilityIdentifier(identifier)
        }
    }

    private var logsScreen: some View {
        VStack(alignment: .leading, spacing: 14) {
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
                .frame(maxHeight: .infinity)
            }

            GlassButton {
                haptic(.light)
                UIPasteboard.general.string = model.logText
                model.append("журнал скопирован в буфер обмена")
            } label: {
                HStack(spacing: 8) {
                    Image(systemName: "doc.on.doc.fill")
                        .foregroundStyle(palette.color)
                        .accessibilityHidden(true)
                    Text("Скопировать журнал")
                        .foregroundStyle(readableAccentText)
                }
                .nimeFont(size: 13, weight: .semibold, design: .rounded)
                .frame(maxWidth: .infinity)
                .frame(minHeight: 48)
            }
            .disabled(model.logText.isEmpty)
        }
        .frame(maxWidth: 720, alignment: .leading)
        .frame(maxWidth: .infinity, alignment: .center)
        .padding(.horizontal, 20)
        .padding(.bottom, 16)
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
        .padding(.top, 16)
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
        let changes = {
            themeManager.select(theme)
        }
        if reduceMotion {
            changes()
        } else {
            withAnimation(.spring(response: 0.38, dampingFraction: 0.86), changes)
        }
    }

    private func settingHeading(_ title: String, symbol: String) -> some View {
        HStack(spacing: 7) {
            Image(systemName: symbol)
                .foregroundStyle(palette.color)
            Text(title)
                .foregroundStyle(readableAccentText)
        }
        .nimeFont(size: 10, weight: .bold, design: .rounded)
    }

    private func settingToggle(_ title: String, subtitle: String, icon: String, isOn: Binding<Bool>) -> some View {
        GlassToggleRow(title: title, subtitle: subtitle, icon: icon, isOn: isOn, tint: palette.color)
    }

    private var settingsDivider: some View {
        Rectangle()
            .fill(palette.separatorColor)
            .frame(height: 1)
            .padding(.leading, 35)
    }

    private func utilityRow(title: String, detail: String, icon: String, tint: Color? = nil, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 12) {
                Image(systemName: icon)
                    .nimeFont(size: 16, weight: .semibold)
                    .foregroundStyle(tint ?? palette.color)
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
        .buttonStyle(GlassButtonStyle())
    }

    private func smallAction(title: String, icon: String, tint: Color, action: @escaping () -> Void) -> some View {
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
        .disabled(model.busy || model.passcodeThemeBusy)
    }

    private func haptic(_ style: UIImpactFeedbackGenerator.FeedbackStyle) {
        guard hapticsEnabled else { return }
        UIImpactFeedbackGenerator(style: style).impactOccurred()
    }
}
