import SwiftUI

final class AppModel: ObservableObject {
    @Published var logText = ""
    @Published var busy = false
    @Published var status = "движок не подключён"
    @Published var importedName: String?
    @Published var summary = ""

    private var importedURL: URL?
    private lazy var installer = Installer { [weak self] line in self?.append(line) }

    init() {
        Engine.setLogHandler { [weak self] line in self?.append(line) }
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
                    self.status = "не удалось открыть файл"
                    self.summary = error.localizedDescription
                    self.append("файл не скопировался: \(error.localizedDescription)")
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
                    self.summary = "Установлено обоев: \(report.installed). Всего в системе: \(report.descriptorsTotal). Перезагрузи устройство, чтобы PosterBoard их увидел."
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
                    self.summary = "Дескрипторы удалены. Перезагрузи устройство, чтобы изменения применились."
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
                    Button("Выбрать файл .tendies") { showImporter = true }
                        .disabled(model.busy)
                    Text("В окне «Файлы» нажми на архив, затем — «Открыть». Поддерживаются ZIP-архивы .tendies.")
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
                }

                Section("Как это работает") {
                    Text("Обои кладутся прямо в хранилище PosterBoard через побег из песочницы. После установки нужна перезагрузка — новые обои появятся в галерее, там их и выбираешь.")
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
            .fileImporter(isPresented: $showImporter,
                          // Some Files providers do not recognize .tendies' exported UTI.
                          // Accept any file item; ZipExtractor validates ZIP content on install.
                          allowedContentTypes: [.item],
                          allowsMultipleSelection: false) { result in
                switch result {
                case .success(let urls):
                    if let url = urls.first { model.take(file: url) }
                case .failure(let error):
                    model.append("выбор файла: \(error.localizedDescription)")
                }
            }
        }
        .navigationViewStyle(.stack)
    }
}
