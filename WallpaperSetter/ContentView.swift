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

    private var importedURL: URL?
    private lazy var installer = Installer { [weak self] line in self?.append(line) }

    init() {
        Engine.setLogHandler { [weak self] line in self?.append(line) }
        let build = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "?"
        append("WallpaperSetter build \(build)")
    }

    func append(_ line: String) {
        guard !line.isEmpty else { return }
        DispatchQueue.main.async {
            self.logText += line + "\n"
            if self.logText.count > 40_000 {
                self.logText = String(self.logText.suffix(20_000))
            }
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
                guard fm.fileExists(atPath: staging.path) else {
                    throw CocoaError(.fileReadUnknown)
                }
                if fm.fileExists(atPath: destination.path) {
                    try fm.removeItem(at: destination)
                }
                try fm.moveItem(at: staging, to: destination)

                DispatchQueue.main.async {
                    self.busy = false
                    self.status = "файл выбран"
                    self.importedURL = destination
                    self.importedName = destination.lastPathComponent
                    self.append("файл принят: \(destination.lastPathComponent)")
                }
            } catch {
                try? fm.removeItem(at: staging)
                DispatchQueue.main.async {
                    self.busy = false
                    self.status = "файл не поддерживается"
                    if error is ZipExtractor.ZipError {
                        self.summary = "Этот файл выбран, но формат не подходит. Для установки нужна корректная tendies/ZIP-упаковка с дескрипторами обоев."
                    } else {
                        self.summary = "Не удалось прочитать выбранный файл: \(error.localizedDescription)"
                    }
                    self.append("файл не принят: \(error.localizedDescription)")
                }
            }
        }
    }

    func install() {
        guard !busy, let archive = importedURL else { return }
        busy = true
        status = "устанавливаю…"
        DispatchQueue.global(qos: .userInitiated).async {
            do {
                let report = try self.installer.install(archive: archive)
                DispatchQueue.main.async {
                    self.busy = false
                    self.status = "готово"
                    self.summary = "Установлено обоев: \(report.installed). Всего в системе: \(report.descriptorsTotal). Полная перезагрузка устройства не требуется."
                    self.showRefreshHelp = true
                    if !report.warnings.isEmpty {
                        self.append("внимание: " + report.warnings.joined(separator: "; "))
                    }
                }
            } catch {
                DispatchQueue.main.async {
                    self.busy = false
                    self.status = "не вышло"
                    self.append(error.localizedDescription)
                }
            }
        }
    }

    func reset() {
        guard !busy else { return }
        busy = true
        status = "чищу галерею…"
        DispatchQueue.global(qos: .userInitiated).async {
            do {
                try self.installer.reset()
                DispatchQueue.main.async {
                    self.busy = false
                    self.status = "галерея очищена"
                    self.summary = "Дескрипторы удалены. Полная перезагрузка не нужна: закрой PosterBoard и заново открой галерею обоев на экране блокировки."
                }
            } catch {
                DispatchQueue.main.async {
                    self.busy = false
                    self.status = "не вышло"
                    self.append(error.localizedDescription)
                }
            }
        }
    }
}

struct ContentView: View {
    @StateObject private var model = AppModel()
    @State private var showImporter = false

    var body: some View {
        NavigationView {
            Form {
                Section("Состояние") {
                    Text(model.status)
                        .font(.callout)
                    if !model.summary.isEmpty {
                        Text(model.summary)
                            .font(.footnote)
                    }
                    Button(model.busy ? "Работаю…" : "Подключить движок") {
                        model.connect()
                    }
                    .disabled(model.busy)
                }

                Section("Обои") {
                    Button("Выбрать файл") { showImporter = true }
                        .disabled(model.busy)
                    Text("Можно выбрать любой файл. Приложение проверит его и сообщит, если формат не поддерживается.")
                        .font(.footnote)
                        .foregroundColor(.secondary)
                    if let name = model.importedName {
                        Text(name).font(.footnote).foregroundColor(.secondary)
                    }
                    Button("Установить в PosterBoard") { model.install() }
                        .disabled(model.busy || model.importedName == nil)
                    Button("Очистить галерею обоев") { model.reset() }
                        .disabled(model.busy)
                        .foregroundColor(.red)
                    Button("Как обновить обои без перезагрузки") { model.showRefreshHelp = true }
                        .disabled(model.busy)
                }

                Section("Как это работает") {
                    Text("Обои копируются в хранилище PosterBoard. По подходу KAMUI: открой PosterBoard, закрой его через переключатель приложений и перезапусти SpringBoard (респринг). Это не перезагрузка всего устройства.")
                        .font(.footnote)
                        .foregroundColor(.secondary)
                }

                Section("Журнал") {
                    ScrollView {
                        Text(model.logText.isEmpty ? "пока пусто" : model.logText)
                            .font(.system(.caption, design: .monospaced))
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .textSelection(.enabled)
                    }
                    .frame(height: 220)
                }
            }
            .navigationTitle("Обои PosterBoard")
            .alert("Обновление без полной перезагрузки", isPresented: $model.showRefreshHelp) {
                Button("Открыть PosterBoard") {
                    let opened = Engine.openPosterBoard()
                    model.append(opened ? "PosterBoard открыт через LaunchServices" : "LaunchServices не смог открыть PosterBoard")
                }
                Button("Понятно", role: .cancel) { }
            } message: {
                Text("Открой PosterBoard здесь, закрой его через переключатель приложений, затем открой галерею удержанием экрана блокировки и нажми «+». Перезагрузка всего устройства не требуется. Если галерея не обновит кэш сразу, может понадобиться респринг SpringBoard.")
            }
            .sheet(isPresented: $showImporter) {
                TendiesDocumentPicker { result in
                    showImporter = false
                    switch result {
                    case .selected(let url): model.take(file: url)
                    case .failed(let error): model.append("выбор файла: \(error.localizedDescription)")
                    case .cancelled: break
                    }
                }
                .ignoresSafeArea()
            }
        }
        .navigationViewStyle(.stack)
    }
}
