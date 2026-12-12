import SwiftUI
import UniformTypeIdentifiers
import UIKit

private enum MainTab: String, CaseIterable {
    case home = "Главная"
    case settings = "Настройки"
    case logs = "Журнал"

    var icon: String {
        switch self {
        case .home: return "sparkles.rectangle.stack.fill"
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

    func install(openPosterBoardAfterward: Bool) {
        guard !busy, let archive = importedURL else { return }
        busy = true
        status = "устанавливаю…"
        summary = "Проверяю архив и хранилище PosterBoard…"
        DispatchQueue.global(qos: .userInitiated).async {
            do {
                let report = try self.installer.install(archive: archive)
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

    func reset() {
        guard !busy else { return }
        busy = true
        status = "очищаю галерею…"
        DispatchQueue.global(qos: .userInitiated).async {
            do {
                try self.installer.reset()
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

struct ContentView: View {
    @StateObject private var model = AppModel()
    @State private var showImporter = false
    @State private var selectedTab: MainTab = .home
    @State private var showResetConfirmation = false
    @AppStorage("accentPalette") private var accentName = AccentPalette.ice.rawValue
    @AppStorage("hapticsEnabled") private var hapticsEnabled = true
    @AppStorage("autoOpenPosterBoard") private var autoOpenPosterBoard = true
    @AppStorage("confirmReset") private var confirmReset = true
    @AppStorage("saveLogs") private var saveLogs = true

    private var palette: AccentPalette { AccentPalette(rawValue: accentName) ?? .ice }

    var body: some View {
        ZStack {
            background
            VStack(spacing: 0) {
                header
                Group {
                    switch selectedTab {
                    case .home: homeScreen
                    case .settings: settingsScreen
                    case .logs: logsScreen
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                bottomBar
            }
            .padding(.horizontal, 18)
            .padding(.top, 8)
            .padding(.bottom, 8)
        }
        .preferredColorScheme(.dark)
        .fileImporter(isPresented: $showImporter, allowedContentTypes: [.data, .zip], allowsMultipleSelection: false) { result in
            switch result {
            case .success(let urls): if let first = urls.first { model.take(file: first) }
            case .failure(let error): model.append("выбор файла: \(error.localizedDescription)")
            }
        }
        .alert("Открыть Wallpaper Studio", isPresented: $model.showRefreshHelp) {
            Button("Открыть PosterBoard") {
                haptic(.light)
                let opened = Engine.openPosterBoard()
                model.append(opened ? "PosterBoard открыт через LaunchServices" : "LaunchServices не смог открыть PosterBoard")
            }
            Button("Позже", role: .cancel) { }
        } message: {
            Text("После запуска закрой PosterBoard через переключатель приложений и открой галерею обоев удержанием экрана блокировки. Перезагрузка всего устройства не нужна. Если кэш не обновился, может понадобиться респринг SpringBoard.")
        }
        .confirmationDialog("Удалить все сторонние дескрипторы?", isPresented: $showResetConfirmation, titleVisibility: .visible) {
            Button("Очистить галерею", role: .destructive) { haptic(.heavy); model.reset() }
            Button("Отмена", role: .cancel) { }
        } message: {
            Text("Это удалит дескрипторы обоев из поддерживаемых разделов PosterBoard.")
        }
        .onChange(of: saveLogs) { enabled in
            if !enabled { UserDefaults.standard.removeObject(forKey: "savedLogs") }
        }
    }

    private var background: some View {
        ZStack {
            LinearGradient(colors: [Color(red: 0.07, green: 0.10, blue: 0.16), Color(red: 0.11, green: 0.17, blue: 0.24), Color(red: 0.08, green: 0.10, blue: 0.17)], startPoint: .topLeading, endPoint: .bottomTrailing)
            Circle().fill(palette.color.opacity(0.22)).frame(width: 300, height: 300).blur(radius: 90).offset(x: 150, y: -310)
            Circle().fill(palette.secondary.opacity(0.14)).frame(width: 260, height: 260).blur(radius: 90).offset(x: -150, y: 130)
        }
        .ignoresSafeArea()
    }

    private var header: some View {
        HStack(spacing: 13) {
            Image("Mascot")
                .resizable()
                .scaledToFill()
                .frame(width: 48, height: 48)
                .clipShape(RoundedRectangle(cornerRadius: 17, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 17, style: .continuous).stroke(.white.opacity(0.45), lineWidth: 1))
                .shadow(color: palette.color.opacity(0.25), radius: 14, y: 5)
            VStack(alignment: .leading, spacing: 2) {
                Text("AETHER")
                    .font(.system(size: 12, weight: .black, design: .rounded))
                    .tracking(2.5)
                    .foregroundColor(palette.secondary)
                Text("Wallpaper Studio")
                    .font(.system(size: 19, weight: .semibold, design: .rounded))
                    .foregroundColor(.white)
            }
            Spacer()
            Button {
                haptic(.light)
                selectedTab = .settings
            } label: {
                Image(systemName: "slider.horizontal.3")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundColor(.white.opacity(0.92))
                    .frame(width: 42, height: 42)
                    .background(.ultraThinMaterial, in: Circle())
                    .overlay(Circle().stroke(.white.opacity(0.16), lineWidth: 1))
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Настройки")
        }
        .padding(.top, 6)
        .padding(.bottom, 14)
    }

    private var homeScreen: some View {
        ScrollView(showsIndicators: false) {
            VStack(alignment: .leading, spacing: 16) {
                HStack(alignment: .bottom) {
                    VStack(alignment: .leading, spacing: 5) {
                        Text("ТВОЯ ЭСТЕТИКА")
                            .font(.system(size: 10, weight: .bold, design: .rounded))
                            .tracking(2)
                            .foregroundColor(palette.color)
                        Text("Новые обои\nв пару касаний")
                            .font(.system(size: 29, weight: .bold, design: .rounded))
                            .lineSpacing(-2)
                            .foregroundColor(.white)
                    }
                    Spacer(minLength: 0)
                    Image(systemName: "sparkles")
                        .font(.system(size: 30, weight: .light))
                        .foregroundColor(palette.secondary.opacity(0.95))
                        .padding(.bottom, 10)
                }
                .padding(.top, 4)

                GlassPanel {
                    HStack(spacing: 12) {
                        ZStack {
                            Circle().fill((model.status == "готово" || model.status == "движок подключён" ? Color.green : palette.color).opacity(0.18))
                            Image(systemName: model.busy ? "arrow.triangle.2.circlepath" : "checkmark.seal.fill")
                                .font(.system(size: 19, weight: .semibold))
                                .foregroundColor(model.busy ? palette.color : Color(red: 0.55, green: 0.91, blue: 0.75))
                        }
                        .frame(width: 42, height: 42)
                        VStack(alignment: .leading, spacing: 3) {
                            Text(model.busy ? "В ПРОЦЕССЕ" : "СОСТОЯНИЕ")
                                .font(.system(size: 9, weight: .bold, design: .rounded)).tracking(1.8)
                                .foregroundColor(.white.opacity(0.53))
                            Text(model.status)
                                .font(.system(size: 15, weight: .semibold, design: .rounded))
                                .foregroundColor(.white)
                        }
                        Spacer()
                        Button {
                            haptic(.light)
                            model.connect()
                        } label: {
                            Text(model.busy ? "…" : "Проверить")
                                .font(.system(size: 12, weight: .semibold, design: .rounded))
                                .foregroundColor(palette.secondary)
                                .padding(.horizontal, 13).padding(.vertical, 9)
                                .background(palette.color.opacity(0.12), in: Capsule())
                        }
                        .disabled(model.busy)
                    }
                    if !model.summary.isEmpty {
                        Divider().overlay(.white.opacity(0.08)).padding(.vertical, 11)
                        Text(model.summary)
                            .font(.system(size: 12, weight: .medium, design: .rounded))
                            .foregroundColor(.white.opacity(0.74))
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }

                VStack(alignment: .leading, spacing: 11) {
                    HStack {
                        Text("ИМПОРТ")
                            .font(.system(size: 10, weight: .bold, design: .rounded)).tracking(2)
                            .foregroundColor(.white.opacity(0.55))
                        Spacer()
                        Text("TENDIES · ZIP")
                            .font(.system(size: 9, weight: .bold, design: .rounded)).tracking(1)
                            .foregroundColor(palette.color.opacity(0.82))
                    }
                    GlassPanel {
                        Button {
                            haptic(.light)
                            showImporter = true
                        } label: {
                            HStack(spacing: 13) {
                                ZStack {
                                    RoundedRectangle(cornerRadius: 15, style: .continuous).fill(palette.color.opacity(0.14))
                                    Image(systemName: model.importedName == nil ? "square.and.arrow.down.fill" : "doc.zipper")
                                        .font(.system(size: 18, weight: .semibold)).foregroundColor(palette.secondary)
                                }
                                .frame(width: 48, height: 48)
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(model.importedName ?? "Выбрать файл обоев")
                                        .font(.system(size: 14, weight: .semibold, design: .rounded))
                                        .foregroundColor(.white)
                                        .lineLimit(1)
                                    Text(model.importedName == nil ? "Формат проверим после выбора" : "Файл готов к установке")
                                        .font(.system(size: 11, weight: .medium, design: .rounded))
                                        .foregroundColor(.white.opacity(0.54))
                                }
                                Spacer(minLength: 4)
                                Image(systemName: "chevron.right")
                                    .font(.system(size: 11, weight: .bold)).foregroundColor(.white.opacity(0.35))
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .disabled(model.busy)
                    }
                    Text("Выбирай любой файл — приложение объяснит, если формат не подойдёт.")
                        .font(.system(size: 11, weight: .medium, design: .rounded))
                        .foregroundColor(.white.opacity(0.48))
                        .padding(.horizontal, 4)
                }

                Button {
                    haptic(.medium)
                    model.install(openPosterBoardAfterward: autoOpenPosterBoard)
                } label: {
                    HStack(spacing: 10) {
                        if model.busy { ProgressView().tint(Color(red: 0.08, green: 0.13, blue: 0.20)) }
                        else { Image(systemName: "sparkles.rectangle.stack.fill").font(.system(size: 17, weight: .semibold)) }
                        Text(model.busy ? "Устанавливаю…" : "Установить обои")
                            .font(.system(size: 16, weight: .bold, design: .rounded))
                        Spacer()
                        Image(systemName: "arrow.up.right")
                            .font(.system(size: 13, weight: .bold)).opacity(0.8)
                    }
                    .foregroundColor(Color(red: 0.08, green: 0.12, blue: 0.17))
                    .padding(.horizontal, 19)
                    .frame(height: 58)
                    .background(LinearGradient(colors: [palette.secondary, palette.color], startPoint: .topLeading, endPoint: .bottomTrailing), in: RoundedRectangle(cornerRadius: 19, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 19, style: .continuous).stroke(.white.opacity(0.55), lineWidth: 1))
                    .shadow(color: palette.color.opacity(0.30), radius: 20, y: 8)
                }
                .buttonStyle(.plain)
                .disabled(model.busy || model.importedName == nil)
                .opacity(model.importedName == nil ? 0.45 : 1)

                HStack(spacing: 11) {
                    smallAction(title: "Очистить галерею", icon: "trash", tint: Color(red: 1, green: 0.55, blue: 0.58)) {
                        haptic(.light)
                        if confirmReset { showResetConfirmation = true } else { model.reset() }
                    }
                    smallAction(title: "Открыть PosterBoard", icon: "rectangle.stack.fill", tint: palette.secondary) {
                        haptic(.light)
                        let opened = Engine.openPosterBoard()
                        model.append(opened ? "PosterBoard открыт через LaunchServices" : "LaunchServices не смог открыть PosterBoard")
                    }
                }

                HStack(spacing: 11) {
                    Image(systemName: "info.circle.fill").foregroundColor(palette.color)
                    Text("Без полного перезапуска iPhone. Если кэш не обновится — закрой PosterBoard или выполни респринг.")
                        .font(.system(size: 11, weight: .medium, design: .rounded))
                        .foregroundColor(.white.opacity(0.68))
                }
                .padding(.horizontal, 4).padding(.bottom, 12)
            }
            .padding(.bottom, 18)
        }
    }

    private var settingsScreen: some View {
        ScrollView(showsIndicators: false) {
            VStack(alignment: .leading, spacing: 17) {
                pageTitle("Настройки", subtitle: "Подстрой приложение под себя")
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
                    .font(.system(size: 9, weight: .bold, design: .rounded)).tracking(1.5)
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
        HStack(spacing: 3) {
            ForEach(MainTab.allCases, id: \.self) { tab in
                Button {
                    selectionHaptic()
                    withAnimation(.easeOut(duration: 0.18)) { selectedTab = tab }
                } label: {
                    VStack(spacing: 5) {
                        Image(systemName: tab.icon).font(.system(size: 16, weight: .semibold))
                        Text(tab.rawValue).font(.system(size: 9, weight: .semibold, design: .rounded))
                    }
                    .foregroundColor(selectedTab == tab ? palette.secondary : .white.opacity(0.45))
                    .frame(maxWidth: .infinity).frame(height: 53)
                    .background(selectedTab == tab ? palette.color.opacity(0.13) : .clear, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                }
                .buttonStyle(.plain)
            }
        }
        .padding(5)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).stroke(.white.opacity(0.15), lineWidth: 1))
        .shadow(color: .black.opacity(0.20), radius: 18, y: 8)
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
            .font(.system(size: 10, weight: .bold, design: .rounded)).tracking(1.6)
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
