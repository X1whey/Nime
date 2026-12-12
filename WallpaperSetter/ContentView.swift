import SwiftUI
import UniformTypeIdentifiers
import UIKit

private enum MainTab: String, CaseIterable {
    case home = "Обои"
    case engine = "Движок"
    case settings = "Настройки"
    case logs = "Журнал"

    var icon: String {
        switch self {
        case .home: return "photo.on.rectangle.angled"
        case .engine: return "flame.fill"
        case .settings: return "slider.horizontal.3"
        case .logs: return "text.alignleft"
        }
    }
}

private enum AccentPalette: String, CaseIterable, Identifiable {
    case ice = "Лёд"
    case sunset = "Закат"
    case lilac = "Лаванда"

    var id: String { rawValue }
    var color: Color {
        switch self {
        case .ice: return Color(red: 0.59, green: 0.83, blue: 0.98)
        case .sunset: return Color(red: 1.00, green: 0.72, blue: 0.50)
        case .lilac: return Color(red: 0.79, green: 0.70, blue: 1.00)
        }
    }
    var secondary: Color {
        switch self {
        case .ice: return Color(red: 0.89, green: 0.94, blue: 0.99)
        case .sunset: return Color(red: 1.00, green: 0.85, blue: 0.68)
        case .lilac: return Color(red: 0.95, green: 0.87, blue: 1.00)
        }
    }
}

final class AppModel: ObservableObject {
    @Published var logText = ""
    @Published var busy = false
    @Published var status = "движок не подключён"
    @Published var importedName: String?
    @Published var summary = ""
    @Published var showRefreshHelp = false

    private var importedURL: URL?
    private lazy var installer = Installer { [weak self] line in self?.append(line) }

    init() {
        UserDefaults.standard.register(defaults: ["saveLogs": true])
        Engine.setLogHandler { [weak self] line in self?.append(line) }
        let build = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "?"
        if UserDefaults.standard.bool(forKey: "saveLogs") {
            logText = UserDefaults.standard.string(forKey: "savedLogs") ?? ""
        }
        append("WallpaperSetter build \(build)")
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

private struct SoftPressButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.94 : 1)
            .animation(.spring(response: 0.26, dampingFraction: 0.62), value: configuration.isPressed)
    }
}

struct ContentView: View {
    @Namespace private var tabAnimation
    @StateObject private var model = AppModel()
    @State private var showImporter = false
    @State private var selectedTab: MainTab = .home
    @State private var showResetConfirmation = false
    @AppStorage("accentPalette") private var accentName = AccentPalette.ice.rawValue
    @AppStorage("hapticsEnabled") private var hapticsEnabled = true
    @AppStorage("autoOpenPosterBoard") private var autoOpenPosterBoard = true
    @AppStorage("confirmReset") private var confirmReset = true
    @AppStorage("saveLogs") private var saveLogs = true
    @AppStorage("installEngine") private var installEngineRaw = InstallEngine.automatic.rawValue

    private var installEngine: InstallEngine { InstallEngine(rawValue: installEngineRaw) ?? .automatic }

    private var palette: AccentPalette { AccentPalette(rawValue: accentName) ?? .ice }

    var body: some View {
        ZStack {
            background
            VStack(spacing: 0) {
                header
                Group {
                    switch selectedTab {
                    case .home: homeScreen
                    case .engine: engineScreen
                    case .settings: settingsScreen
                    case .logs: logsScreen
                    }
                }
                .id(selectedTab)
                .transition(.opacity.combined(with: .scale(scale: 0.985)))
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                bottomBar
            }
            .padding(.horizontal, 18)
            .padding(.top, 8)
            .padding(.bottom, 8)
        }
        .preferredColorScheme(.dark)
        .animation(.spring(response: 0.36, dampingFraction: 0.84), value: model.busy)
        .animation(.easeInOut(duration: 0.28), value: model.importedName)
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
        .alert("Открыть Wallpaper Studio", isPresented: $model.showRefreshHelp) {
            Button("Открыть PosterBoard") {
                haptic(.light)
                let opened = Engine.openPosterBoard()
                model.append(opened ? "PosterBoard открыт через LaunchServices" : "LaunchServices не смог открыть PosterBoard")
            }
            Button("Позже", role: .cancel) { }
        } message: {
            Text("После запуска закрой PosterBoard через переключатель приложений и открой галерею обоев удержанием экрана блокировки. Перезагрузка всего устройства не нужна. Если кэш не обновился, может понадобиться респринг SpringBoard")
        }
        .confirmationDialog("Удалить все сторонние дескрипторы?", isPresented: $showResetConfirmation, titleVisibility: .visible) {
            Button("Очистить галерею", role: .destructive) { haptic(.heavy); model.reset(engine: installEngine) }
            Button("Отмена", role: .cancel) { }
        } message: {
            Text("Это удалит дескрипторы обоев из поддерживаемых разделов PosterBoard")
        }
        .onChange(of: saveLogs) { enabled in
            if !enabled { UserDefaults.standard.removeObject(forKey: "savedLogs") }
        }
    }

    private var background: some View {
        ZStack {
            Color(red: 0.025, green: 0.035, blue: 0.055)
            LinearGradient(colors: [Color(red: 0.09, green: 0.12, blue: 0.18).opacity(0.74), .clear], startPoint: .topLeading, endPoint: .center)
            RadialGradient(colors: [palette.color.opacity(0.17), .clear], center: .topTrailing, startRadius: 12, endRadius: 370)
            Circle().fill(palette.color.opacity(0.12)).frame(width: 250, height: 250).blur(radius: 100).offset(x: 180, y: -285)
            Circle().fill(palette.secondary.opacity(0.09)).frame(width: 230, height: 230).blur(radius: 105).offset(x: -175, y: 125)
        }
        .ignoresSafeArea()
    }

    private var header: some View {
        HStack(spacing: 11) {
            Image("Mascot")
                .resizable()
                .scaledToFill()
                .frame(width: 42, height: 42)
                .clipShape(RoundedRectangle(cornerRadius: 13, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 13, style: .continuous).stroke(.white.opacity(0.18), lineWidth: 1))
            VStack(alignment: .leading, spacing: 3) {
                Text("AETHER")
                    .font(.system(size: 12, weight: .black, design: .rounded))
                    .tracking(1.8)
                    .foregroundColor(.white)
                Text("Wallpaper Studio")
                    .font(.system(size: 10, weight: .medium, design: .rounded))
                    .foregroundColor(.white.opacity(0.52))
            }
            Spacer()
            HStack(spacing: 6) {
                Circle().fill(model.busy ? palette.color : Color.green.opacity(0.9)).frame(width: 6, height: 6)
                Text(model.busy ? "РАБОТАЮ" : "ГОТОВО К ИМПОРТУ")
                    .font(.system(size: 8, weight: .bold, design: .rounded))
                    .tracking(0.7)
                    .foregroundColor(.white.opacity(0.68))
            }
            .padding(.horizontal, 10).padding(.vertical, 8)
            .background(.white.opacity(0.055), in: Capsule())
            .overlay(Capsule().stroke(.white.opacity(0.09), lineWidth: 1))
        }
        .padding(.top, 6)
        .padding(.bottom, 12)
    }

    private var homeScreen: some View {
        ScrollView(showsIndicators: false) {
            VStack(alignment: .leading, spacing: 22) {
                VStack(alignment: .leading, spacing: 5) {
                    Text("ТВОЯ КОЛЛЕКЦИЯ")
                        .font(.system(size: 10, weight: .bold, design: .rounded))
                        .foregroundColor(palette.color)
                    Text("Твои обои")
                        .font(.system(size: 35, weight: .heavy, design: .rounded))
                        .foregroundColor(.white)
                    Text("Импортируй и применяй обои в формате .tendies")
                        .font(.system(size: 14, weight: .medium, design: .rounded))
                        .lineSpacing(3)
                        .foregroundColor(.white.opacity(0.52))
                        .padding(.top, 3)
                }
                .padding(.top, 10)

                Button {
                    haptic(.light)
                    showImporter = true
                } label: {
                    HStack(spacing: 15) {
                        Image(systemName: "plus")
                            .font(.system(size: 22, weight: .bold))
                            .foregroundColor(Color(red: 0.07, green: 0.11, blue: 0.16))
                            .frame(width: 52, height: 52)
                            .background(.white.opacity(0.83), in: RoundedRectangle(cornerRadius: 17, style: .continuous))
                        VStack(alignment: .leading, spacing: 5) {
                            Text(model.importedName == nil ? "Импортировать .tendies" : "Выбрать другой файл")
                                .font(.system(size: 15, weight: .bold, design: .rounded))
                                .foregroundColor(Color(red: 0.07, green: 0.11, blue: 0.16))
                            Text(model.importedName ?? "Выбрать файл из «Файлов»")
                                .font(.system(size: 11, weight: .medium, design: .rounded))
                                .foregroundColor(Color(red: 0.12, green: 0.19, blue: 0.27).opacity(0.76))
                                .lineLimit(1)
                        }
                        Spacer(minLength: 0)
                        Image(systemName: "arrow.up.right")
                            .font(.system(size: 16, weight: .bold))
                            .foregroundColor(Color(red: 0.07, green: 0.11, blue: 0.16).opacity(0.85))
                    }
                    .padding(.horizontal, 16)
                    .frame(maxWidth: .infinity, minHeight: 92)
                    .background(LinearGradient(colors: [palette.secondary, palette.color], startPoint: .topLeading, endPoint: .bottomTrailing), in: RoundedRectangle(cornerRadius: 24, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 24, style: .continuous).stroke(.white.opacity(0.45), lineWidth: 1))
                    .shadow(color: palette.color.opacity(0.20), radius: 22, y: 8)
                }
                .buttonStyle(.plain)
                .disabled(model.busy)
                .opacity(model.busy ? 0.60 : 1)

                HStack(alignment: .firstTextBaseline) {
                    Text("Мои обои")
                        .font(.system(size: 24, weight: .bold, design: .rounded))
                        .foregroundColor(.white)
                    Spacer()
                    Text(model.importedName == nil ? "0 ФАЙЛОВ" : "1 ФАЙЛ")
                        .font(.system(size: 9, weight: .bold, design: .monospaced))
                        .foregroundColor(.white.opacity(0.46))
                }
                .padding(.top, 1)

                if let name = model.importedName {
                    GlassPanel {
                        HStack(spacing: 13) {
                            Image(systemName: "doc.zipper")
                                .font(.system(size: 20, weight: .semibold))
                                .foregroundColor(palette.color)
                                .frame(width: 48, height: 48)
                                .background(palette.color.opacity(0.12), in: RoundedRectangle(cornerRadius: 15, style: .continuous))
                            VStack(alignment: .leading, spacing: 4) {
                                Text(name).font(.system(size: 13, weight: .semibold, design: .rounded)).foregroundColor(.white).lineLimit(1)
                                Text(model.status == "готово" ? "Установлено в PosterBoard" : "Файл готов к установке")
                                    .font(.system(size: 10, weight: .medium, design: .rounded)).foregroundColor(.white.opacity(0.48))
                            }
                            Spacer(minLength: 0)
                            Image(systemName: model.status == "готово" ? "checkmark.circle.fill" : "arrow.down.circle.fill")
                                .font(.system(size: 18)).foregroundColor(model.status == "готово" ? Color.green : palette.secondary)
                        }
                    }
                } else {
                    VStack(spacing: 14) {
                        Image(systemName: "square.3.layers.3d")
                            .font(.system(size: 34, weight: .light))
                            .foregroundColor(palette.color)
                        Text("Здесь пока пусто")
                            .font(.system(size: 16, weight: .semibold, design: .rounded))
                            .foregroundColor(.white.opacity(0.9))
                        Text("Добавь первый набор обоев")
                            .font(.system(size: 11, weight: .medium, design: .rounded))
                            .foregroundColor(.white.opacity(0.42))
                    }
                    .frame(maxWidth: .infinity)
                    .frame(height: 178)
                    .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 25, style: .continuous))
                    .overlay {
                        RoundedRectangle(cornerRadius: 25, style: .continuous)
                            .stroke(LinearGradient(colors: [.white.opacity(0.18), .white.opacity(0.035)], startPoint: .topLeading, endPoint: .bottomTrailing), lineWidth: 1)
                    }
                    .shadow(color: .black.opacity(0.12), radius: 18, y: 9)
                }

                if !model.summary.isEmpty {
                    Text(model.summary)
                        .font(.system(size: 11, weight: .medium, design: .rounded))
                        .foregroundColor(model.status == "не вышло" ? Color(red: 1, green: 0.62, blue: 0.65) : .white.opacity(0.70))
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.horizontal, 3)
                }

                if model.importedName != nil {
                    Button {
                        haptic(.medium)
                        model.install(openPosterBoardAfterward: autoOpenPosterBoard, engine: installEngine)
                    } label: {
                        HStack(spacing: 10) {
                            if model.busy { ProgressView().tint(Color(red: 0.07, green: 0.11, blue: 0.16)) }
                            else { Image(systemName: "sparkles.rectangle.stack.fill") }
                            Text(model.busy ? "Устанавливаю…" : "Применить обои")
                                .font(.system(size: 14, weight: .bold, design: .rounded))
                            Spacer()
                            Image(systemName: "arrow.right").font(.system(size: 13, weight: .bold))
                        }
                        .foregroundColor(Color(red: 0.07, green: 0.11, blue: 0.16))
                        .padding(.horizontal, 17)
                        .frame(height: 54)
                        .background(LinearGradient(colors: [palette.secondary, palette.color], startPoint: .topLeading, endPoint: .bottomTrailing), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                    }
                    .buttonStyle(.plain)
                    .disabled(model.busy)
                }

                HStack(spacing: 10) {
                    smallAction(title: "Очистить", icon: "trash", tint: Color(red: 1, green: 0.55, blue: 0.58)) {
                        haptic(.light)
                        if confirmReset { showResetConfirmation = true } else { model.reset(engine: installEngine) }
                    }
                    smallAction(title: "PosterBoard", icon: "rectangle.stack.fill", tint: palette.secondary) {
                        haptic(.light)
                        let opened = Engine.openPosterBoard()
                        model.append(opened ? "PosterBoard открыт через LaunchServices" : "LaunchServices не смог открыть PosterBoard")
                    }
                }

                if !model.busy && model.status != "готово" {
                    HStack(spacing: 8) {
                        Circle().fill(model.status == "движок подключён" ? Color.green : palette.color).frame(width: 7, height: 7)
                        Text(model.status)
                            .font(.system(size: 10, weight: .medium, design: .rounded))
                            .foregroundColor(.white.opacity(0.48))
                        Spacer()
                        Button("Диагностика") { haptic(.light); selectedTab = .engine }
                            .font(.system(size: 10, weight: .semibold, design: .rounded))
                            .foregroundColor(palette.secondary)
                    }
                    .padding(.horizontal, 3)
                }
                Spacer(minLength: 10)
            }
            .padding(.bottom, 18)
        }
    }

    private var engineScreen: some View {
        ScrollView(showsIndicators: false) {
            VStack(alignment: .leading, spacing: 17) {
                pageTitle("Системный доступ", subtitle: "Диагностика движка и PosterBoard")
                GlassPanel {
                    VStack(alignment: .leading, spacing: 14) {
                        settingHeading("СОСТОЯНИЕ", symbol: "bolt.horizontal.circle.fill")
                        HStack(spacing: 12) {
                            Image(systemName: model.busy ? "arrow.triangle.2.circlepath" : "checkmark.shield.fill")
                                .font(.system(size: 20, weight: .semibold))
                                .foregroundColor(palette.secondary)
                                .frame(width: 44, height: 44)
                                .background(palette.color.opacity(0.14), in: RoundedRectangle(cornerRadius: 15, style: .continuous))
                            VStack(alignment: .leading, spacing: 4) {
                                Text(model.status).font(.system(size: 14, weight: .semibold, design: .rounded)).foregroundColor(.white)
                                Text("App Group: \(Engine.hasKamuiAppGroup ? "доступна" : "не обнаружена")")
                                    .font(.system(size: 10, weight: .medium, design: .rounded))
                                    .foregroundColor(Engine.hasKamuiAppGroup ? palette.secondary : .white.opacity(0.48))
                            }
                            Spacer()
                        }
                        Text("На iOS 27.2–27.2.1 используется Class-7 с App Group. На iOS 27.3 выбирай Legacy — он работает без App Group entitlement")
                            .font(.system(size: 11, weight: .medium, design: .rounded))
                            .foregroundColor(.white.opacity(0.54))
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                Button {
                    haptic(.light)
                    model.connect()
                } label: {
                    Label(model.busy ? "Проверяю…" : "Проверить подключение", systemImage: "bolt.fill")
                        .font(.system(size: 13, weight: .bold, design: .rounded))
                        .foregroundColor(Color(red: 0.07, green: 0.11, blue: 0.16))
                        .frame(maxWidth: .infinity).frame(height: 50)
                        .background(LinearGradient(colors: [palette.secondary, palette.color], startPoint: .topLeading, endPoint: .bottomTrailing), in: RoundedRectangle(cornerRadius: 17, style: .continuous))
                }
                .buttonStyle(.plain)
                .disabled(model.busy)
                GlassPanel {
                    VStack(alignment: .leading, spacing: 11) {
                        settingHeading("POSTERBOARD", symbol: "rectangle.stack.fill")
                        Text("После установки открой PosterBoard, закрой его через переключатель приложений и открой галерею обоев на экране блокировки. Полная перезагрузка устройства не требуется")
                            .font(.system(size: 11, weight: .medium, design: .rounded))
                            .foregroundColor(.white.opacity(0.58))
                            .fixedSize(horizontal: false, vertical: true)
                        Button {
                            haptic(.light)
                            let opened = Engine.openPosterBoard()
                            model.append(opened ? "PosterBoard открыт через LaunchServices" : "LaunchServices не смог открыть PosterBoard")
                        } label: {
                            Label("Открыть PosterBoard", systemImage: "arrow.up.right.square")
                                .font(.system(size: 12, weight: .semibold, design: .rounded))
                                .foregroundColor(palette.secondary)
                        }
                        .buttonStyle(.plain)
                    }
                }
                if !model.logText.isEmpty {
                    Text("Последняя диагностика: \(model.logText.components(separatedBy: .newlines).last ?? "—")")
                        .font(.system(size: 10, weight: .regular, design: .monospaced))
                        .foregroundColor(.white.opacity(0.38))
                        .lineLimit(3)
                        .textSelection(.enabled)
                }
            }
            .padding(.bottom, 20)
        }
    }

    private var settingsScreen: some View {
        ScrollView(showsIndicators: false) {
            VStack(alignment: .leading, spacing: 17) {
                pageTitle("Настройки", subtitle: "Подстрой приложение под себя")
                GlassPanel {
                    VStack(alignment: .leading, spacing: 11) {
                        settingHeading("ДВИЖОК УСТАНОВКИ", symbol: "cpu.fill")
                        Picker("Движок", selection: $installEngineRaw) {
                            ForEach(InstallEngine.allCases) { engine in
                                Text(engine.title).tag(engine.rawValue)
                            }
                        }
                        .pickerStyle(.menu)
                        .tint(palette.secondary)
                        Text(installEngine.detail)
                            .font(.system(size: 10, weight: .medium, design: .rounded))
                            .foregroundColor(.white.opacity(0.52))
                        if installEngine == .class7 {
                            Text("Class-7 требует App Group entitlement в подписи приложения")
                                .font(.system(size: 10, weight: .medium, design: .rounded))
                                .foregroundColor(palette.secondary.opacity(0.8))
                        }
                    }
                }
                GlassPanel {
                    VStack(alignment: .leading, spacing: 15) {
                        settingHeading("ЦВЕТ ИНТЕРФЕЙСА", symbol: "paintpalette.fill")
                        HStack(spacing: 10) {
                            ForEach(AccentPalette.allCases) { option in
                                Button {
                                    haptic(.light)
                                    accentName = option.rawValue
                                } label: {
                                    HStack(spacing: 8) {
                                        Circle().fill(option.color).frame(width: 12, height: 12)
                                        Text(option.rawValue).font(.system(size: 12, weight: .semibold, design: .rounded))
                                    }
                                    .foregroundColor(.white.opacity(0.92))
                                    .padding(.horizontal, 12).padding(.vertical, 10)
                                    .background(accentName == option.rawValue ? option.color.opacity(0.22) : .white.opacity(0.05), in: Capsule())
                                    .overlay(Capsule().stroke(accentName == option.rawValue ? option.color.opacity(0.55) : .white.opacity(0.09), lineWidth: 1))
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                }

                GlassPanel {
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

                GlassPanel {
                    VStack(alignment: .leading, spacing: 13) {
                        settingHeading("УТИЛИТЫ", symbol: "wrench.and.screwdriver.fill")
                        utilityRow(title: "Подключить движок", detail: "Проверить системный канал", icon: "bolt.horizontal.circle.fill") {
                            haptic(.light); model.connect()
                        }
                        settingsDivider
                        utilityRow(title: "Очистить журнал", detail: "Удалить сохранённую диагностику", icon: "trash.slash.fill", tint: Color(red: 1, green: 0.58, blue: 0.60)) {
                            haptic(.light); model.clearLogs()
                        }
                    }
                }
                Text("AETHER WALLPAPER STUDIO  ·  BUILD \(Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "—")")
                    .font(.system(size: 9, weight: .bold, design: .rounded))
                    .foregroundColor(.white.opacity(0.33)).frame(maxWidth: .infinity).padding(.vertical, 10)
            }
            .padding(.bottom, 20)
        }
    }

    private var logsScreen: some View {
        VStack(alignment: .leading, spacing: 14) {
            pageTitle("Журнал", subtitle: "Диагностика установки и PosterBoard")
            GlassPanel {
                ScrollView {
                    Text(model.logText.isEmpty ? "Пока пусто. После проверки или установки здесь появится журнал." : model.logText)
                        .font(.system(size: 11, weight: .regular, design: .monospaced))
                        .foregroundColor(.white.opacity(0.82))
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .textSelection(.enabled)
                }
                .frame(maxHeight: .infinity)
            }
            Button {
                haptic(.light)
                UIPasteboard.general.string = model.logText
                model.append("журнал скопирован в буфер обмена")
            } label: {
                Label("Скопировать журнал", systemImage: "doc.on.doc.fill")
                    .font(.system(size: 13, weight: .semibold, design: .rounded))
                    .foregroundColor(palette.secondary)
                    .frame(maxWidth: .infinity).frame(height: 48)
                    .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).stroke(.white.opacity(0.14), lineWidth: 1))
            }
            .buttonStyle(.plain)
            .disabled(model.logText.isEmpty)
        }
        .padding(.bottom, 16)
    }

    private var bottomBar: some View {
        HStack(spacing: 10) {
            HStack(spacing: 3) {
                ForEach(MainTab.allCases, id: \.self) { tab in
                    tabButton(tab)
                }
            }
            .padding(5)
            .background(.ultraThinMaterial, in: Capsule())
            .overlay {
                Capsule().stroke(LinearGradient(colors: [.white.opacity(0.25), .white.opacity(0.045)], startPoint: .topLeading, endPoint: .bottomTrailing), lineWidth: 1)
            }
            .frame(maxWidth: .infinity)
            .shadow(color: .black.opacity(0.24), radius: 22, y: 10)

            Button {
                haptic(.light)
                showImporter = true
            } label: {
                Image(systemName: "plus")
                    .font(.system(size: 21, weight: .medium, design: .rounded))
                    .foregroundColor(palette.secondary)
                    .frame(width: 58, height: 58)
                    .background(.ultraThinMaterial, in: Circle())
                    .overlay(Circle().stroke(LinearGradient(colors: [.white.opacity(0.28), .white.opacity(0.06)], startPoint: .topLeading, endPoint: .bottomTrailing), lineWidth: 1))
                    .shadow(color: palette.color.opacity(0.12), radius: 18, y: 8)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Импортировать обои")
            .disabled(model.busy)
        }
        .padding(.horizontal, 1)
        .padding(.vertical, 2)
    }

    private func tabButton(_ tab: MainTab) -> some View {
        Button {
            selectionHaptic()
            withAnimation(.spring(response: 0.38, dampingFraction: 0.78)) { selectedTab = tab }
        } label: {
            VStack(spacing: 5) {
                Image(systemName: tab.icon)
                    .font(.system(size: 17, weight: selectedTab == tab ? .semibold : .medium))
                    .scaleEffect(selectedTab == tab ? 1.08 : 1)
                Text(tab.rawValue)
                    .font(.system(size: 9, weight: selectedTab == tab ? .bold : .medium, design: .rounded))
            }
            .foregroundColor(selectedTab == tab ? palette.secondary : .white.opacity(0.48))
            .frame(maxWidth: .infinity).frame(height: 55)
            .background { activeTabBackground(for: tab) }
            .animation(.spring(response: 0.34, dampingFraction: 0.72), value: selectedTab == tab)
        }
        .buttonStyle(SoftPressButtonStyle())
        .contextMenu {
            ForEach(MainTab.allCases, id: \.self) { destination in
                Button {
                    selectionHaptic()
                    withAnimation(.spring(response: 0.38, dampingFraction: 0.78)) { selectedTab = destination }
                } label: {
                    Label(destination.rawValue, systemImage: destination.icon)
                }
            }
        }
    }

    @ViewBuilder
    private func activeTabBackground(for tab: MainTab) -> some View {
        if selectedTab == tab {
            Capsule().fill(.ultraThinMaterial)
                .overlay(Capsule().fill(palette.color.opacity(0.14)))
                .overlay(Capsule().stroke(.white.opacity(0.18), lineWidth: 1))
                .matchedGeometryEffect(id: "activeTabGlass", in: tabAnimation)
        }
    }

    private func pageTitle(_ title: String, subtitle: String) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(title).font(.system(size: 27, weight: .bold, design: .rounded)).foregroundColor(.white)
            Text(subtitle).font(.system(size: 12, weight: .medium, design: .rounded)).foregroundColor(.white.opacity(0.55))
        }
        .padding(.vertical, 8)
    }

    private func settingHeading(_ title: String, symbol: String) -> some View {
        Label(title, systemImage: symbol)
            .font(.system(size: 10, weight: .bold, design: .rounded))
            .foregroundColor(palette.color)
    }

    private func settingToggle(_ title: String, subtitle: String, icon: String, isOn: Binding<Bool>) -> some View {
        HStack(spacing: 12) {
            Image(systemName: icon).font(.system(size: 15, weight: .semibold)).foregroundColor(palette.secondary).frame(width: 23)
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.system(size: 13, weight: .semibold, design: .rounded)).foregroundColor(.white)
                Text(subtitle).font(.system(size: 10, weight: .medium, design: .rounded)).foregroundColor(.white.opacity(0.48))
            }
            Spacer(minLength: 5)
            Toggle(title, isOn: isOn).labelsHidden().tint(palette.color)
        }
        .frame(minHeight: 59)
    }

    private var settingsDivider: some View {
        Rectangle().fill(.white.opacity(0.08)).frame(height: 1).padding(.leading, 35)
    }

    private func utilityRow(title: String, detail: String, icon: String, tint: Color? = nil, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 12) {
                Image(systemName: icon).font(.system(size: 16, weight: .semibold)).foregroundColor(tint ?? palette.secondary).frame(width: 23)
                VStack(alignment: .leading, spacing: 3) {
                    Text(title).font(.system(size: 13, weight: .semibold, design: .rounded)).foregroundColor(.white)
                    Text(detail).font(.system(size: 10, weight: .medium, design: .rounded)).foregroundColor(.white.opacity(0.48))
                }
                Spacer()
                Image(systemName: "chevron.right").font(.system(size: 10, weight: .bold)).foregroundColor(.white.opacity(0.35))
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func smallAction(title: String, icon: String, tint: Color, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Image(systemName: icon).font(.system(size: 12, weight: .semibold))
                Text(title).font(.system(size: 11, weight: .semibold, design: .rounded)).lineLimit(1)
            }
            .foregroundColor(tint)
            .frame(maxWidth: .infinity).frame(height: 46)
            .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 15, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 15, style: .continuous).stroke(.white.opacity(0.13), lineWidth: 1))
        }
        .buttonStyle(.plain)
        .disabled(model.busy)
    }

    private func haptic(_ style: UIImpactFeedbackGenerator.FeedbackStyle) {
        guard hapticsEnabled else { return }
        UIImpactFeedbackGenerator(style: style).impactOccurred()
    }

    private func selectionHaptic() {
        guard hapticsEnabled else { return }
        UISelectionFeedbackGenerator().selectionChanged()
    }
}

private struct GlassPanel<Content: View>: View {
    let content: Content

    init(@ViewBuilder content: () -> Content) {
        self.content = content()
    }

    var body: some View {
        content
            .padding(16)
            .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 23, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 23, style: .continuous).stroke(.white.opacity(0.15), lineWidth: 1))
            .shadow(color: .black.opacity(0.13), radius: 18, y: 8)
    }
}
