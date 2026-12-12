import Foundation

/// Установка .tendies-архивов прямо в хранилище PosterBoard.
final class Installer {

    enum InstallError: LocalizedError {
        case access(String)
        case emptyArchive([String])
        case noExtractedFiles([String])
        case containerDump
        case configurationsOnly
        case failed(String)

        var errorDescription: String? {
            switch self {
            case .access(let detail):
                return "не удалось получить доступ к PosterBoard: \(detail)"
            case .emptyArchive(let contents):
                let preview = contents.isEmpty ? "содержимое архива пустое" : contents.joined(separator: "\n")
                return "в архиве не нашлось ни одного дескриптора обоев. Первые элементы архива:\n\(preview)"
            case .noExtractedFiles(let names):
                let preview = names.isEmpty ? "ZIP не содержит записей" : names.prefix(30).joined(separator: "\n")
                return "ZIP прочитан, но ни один файл не распакован. Записи архива:\n\(preview)"
            case .containerDump:
                return "это полный дамп контейнера PosterBoard (с базой). Такой режим требует сброса обоев — в приложении не поддерживается, используй архив с дескрипторами"
            case .configurationsOnly:
                return "архив в режиме «configurations» — он требует правки базы PosterBoard, этот режим здесь не поддержан"
            case .failed(let text):
                return text
            }
        }
    }

    struct Report {
        var installed: Int = 0
        var providers: [String] = []
        var warnings: [String] = []
        var descriptorsTotal: Int = 0
    }

    private let log: (String) -> Void
    private let fm = FileManager.default

    init(log: @escaping (String) -> Void) {
        self.log = log
    }

    // MARK: - доступ

    /// Пробует прямой bookmark, затем маршрут через inode. Возвращает первый путь, к которому есть доступ.
    @discardableResult
    func escalate(version: String) throws -> String {
        guard Engine.connected || Engine.connect().ok else {
            throw InstallError.access("канал к системному сервису не открылся")
        }
        var lastDetail = "нет подходящего каталога"

        for candidate in Posterboard.accessCandidates(version: version) {
            let direct = Engine.grant(path: candidate)
            // Наличие пути само по себе не означает, что выдача прав прошла успешно.
            if direct.ok {
                log("доступ выдан: \(candidate) [\(direct.tokenClass)]")
                return direct.resolvedPath
            }
            lastDetail = "\(candidate): \(direct.detail)"

            let byInode = Engine.grantByInode(path: candidate)
            if byInode.ok {
                log("доступ выдан по inode: \(candidate) [\(byInode.tokenClass)]")
                return candidate
            }
            if !byInode.detail.isEmpty {
                lastDetail = "\(candidate): \(byInode.detail)"
            }
        }
        throw InstallError.access(lastDetail)
    }

    // MARK: - установка

    func install(archive: URL) throws -> Report {
        var report = Report()
        let workRoot = fm.temporaryDirectory.appendingPathComponent("tendie-\(UUID().uuidString)")
        try fm.createDirectory(at: workRoot, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: workRoot) }

        let extraction = try ZipExtractor.extract(archive: archive, to: workRoot)
        log("ZIP entries: \(extraction.entryNames.count), распаковано файлов: \(extraction.extractedCount)")
        for name in extraction.entryNames.prefix(30) { log("ZIP: \(name)") }
        guard extraction.extractedCount > 0 else {
            throw InstallError.noExtractedFiles(extraction.entryNames)
        }
        log("архив распакован")

        let version = currentVersion()
        let access = try escalate(version: version)
        log("работаю в версии структуры \(version) (точка доступа: \(access))")

        let sources = descriptorSources(in: workRoot)
        if sources.contains(where: { $0.lastPathComponent.lowercased() == "container" }) {
            throw InstallError.containerDump
        }
        guard !sources.isEmpty else {
            let preview = archivePreview(workRoot)
            if containsConfigurations(in: workRoot) { throw InstallError.configurationsOnly }
            throw InstallError.emptyArchive(preview)
        }

        let existing = Posterboard.descriptorCount(version: version)
        log("сейчас в системе дескрипторов: \(existing)")

        for source in sources {
            let provider = providerID(for: source.lastPathComponent)
            let destinationRoot = Posterboard.descriptorsRoot(version: version, provider: provider)
            try ensureDirectory(destinationRoot)
            log("целевая папка PosterBoard: \(destinationRoot)")

            for descriptor in descriptorDirs(in: source) {
                let identifier = Int.random(in: 10_000...99_999)
                let destination = "\(destinationRoot)/\(UUID().uuidString.uppercased())"
                let destinationURL = URL(fileURLWithPath: destination, isDirectory: true)
                try copyTree(from: descriptor, to: destinationURL, identifier: identifier)
                let marker = destinationURL.appendingPathComponent("com.apple.posterkit.provider.descriptor.identifier")
                let versions = destinationURL.appendingPathComponent("versions", isDirectory: true)
                guard fm.fileExists(atPath: marker.path), fm.fileExists(atPath: versions.path) else {
                    throw InstallError.failed("дескриптор скопирован неполностью: \(destination)")
                }
                report.installed += 1
                if !report.providers.contains(provider) { report.providers.append(provider) }
                log("дескриптор записан: \(destination) (id \(identifier))")
            }
        }

        guard report.installed > 0 else {
            throw InstallError.failed("в архиве найден дескриптор, но ни одного каталога не удалось установить")
        }
        report.descriptorsTotal = Posterboard.descriptorCount(version: version)
        guard report.descriptorsTotal >= existing + report.installed else {
            throw InstallError.failed("файлы скопированы, но проверка PosterBoard показывает \(report.descriptorsTotal) дескрипторов вместо ожидаемых не менее \(existing + report.installed). Перезагрузка это не исправит: проверь путь и доступ.")
        }
        if report.descriptorsTotal > Posterboard.softLimit {
            report.warnings.append("дескрипторов \(report.descriptorsTotal), PosterBoard держит примерно \(Posterboard.softLimit) — лишние могут не отобразиться")
        }
        return report
    }

    /// Удаляет все дескрипторы во всех провайдерах (галерея обоев вернётся к заводской).
    func reset() throws {
        let version = currentVersion()
        _ = try escalate(version: version)
        for provider in Posterboard.providers {
            let path = Posterboard.descriptorsRoot(version: version, provider: provider.id)
            guard let items = try? fm.contentsOfDirectory(atPath: path) else { continue }
            for item in items where !item.hasPrefix(".") {
                try? fm.removeItem(atPath: "\(path)/\(item)")
            }
            log("очищено: \(provider.title)")
        }
    }

    // MARK: - версия структуры

    private func currentVersion() -> String {
        if let items = try? fm.contentsOfDirectory(atPath: Posterboard.storeRoot),
           let maxVersion = items.filter({ $0.allSatisfy(\.isNumber) }).max(by: { (Int($0) ?? 0) < (Int($1) ?? 0) }) {
            return maxVersion
        }
        return Posterboard.detectVersion()
    }

    // MARK: - разбор архива

    /// Find descriptor containers by their contents, not only by folder names.
    /// .tendies files commonly store descriptors in UUID-named directories.
    private func descriptorSources(in root: URL) -> [URL] {
        guard let enumerator = fm.enumerator(at: root,
                                             includingPropertiesForKeys: [.isDirectoryKey],
                                             options: [.skipsHiddenFiles]) else { return [] }
        var found: [String: URL] = [:]

        for case let url as URL in enumerator {
            var isDir: ObjCBool = false
            guard fm.fileExists(atPath: url.path, isDirectory: &isDir), isDir.boolValue else { continue }
            let name = url.lastPathComponent.lowercased()
            if name == "container" {
                found[url.path] = url
                continue
            }

            if isDescriptorDirectory(url) {
                let parent = url.standardizedFileURL.path == root.standardizedFileURL.path
                    ? root
                    : url.deletingLastPathComponent()
                found[parent.path] = parent
                log("найдена папка дескриптора: \(url.lastPathComponent)")
            } else if name.contains("descriptor") && hasSubdirectories(url) {
                found[url.path] = url
            }
        }
        return found.values.sorted { $0.path < $1.path }
    }

    private func descriptorDirs(in source: URL) -> [URL] {
        if isDescriptorDirectory(source) { return [source] }
        let children = (try? fm.contentsOfDirectory(at: source,
                                                     includingPropertiesForKeys: [.isDirectoryKey],
                                                     options: [.skipsHiddenFiles])) ?? []
        return children.filter { child in
            var isDir: ObjCBool = false
            return fm.fileExists(atPath: child.path, isDirectory: &isDir) && isDir.boolValue
        }
    }

    private func isDescriptorDirectory(_ url: URL) -> Bool {
        guard let children = try? fm.contentsOfDirectory(at: url,
                                                         includingPropertiesForKeys: nil,
                                                         options: [.skipsHiddenFiles]) else { return false }
        return children.contains { child in
            let name = child.lastPathComponent.lowercased()
            return name == "providerinfo.plist"
                || (name.contains("descriptor") && name.hasSuffix("identifier"))
        }
    }

    private func archivePreview(_ root: URL) -> [String] {
        guard let enumerator = fm.enumerator(at: root, includingPropertiesForKeys: [.isDirectoryKey]) else { return [] }
        var preview: [String] = []
        for case let url as URL in enumerator {
            guard preview.count < 30 else { break }
            preview.append(url.path.replacingOccurrences(of: root.path + "/", with: ""))
        }
        return preview
    }

    private func containsConfigurations(in root: URL) -> Bool {
        guard let enumerator = fm.enumerator(at: root, includingPropertiesForKeys: [.isDirectoryKey]) else { return false }
        for case let url as URL in enumerator where url.lastPathComponent.lowercased() == "configurations" {
            return true
        }
        return false
    }

    private func hasSubdirectories(_ url: URL) -> Bool {
        let children = (try? fm.contentsOfDirectory(at: url,
                                                     includingPropertiesForKeys: [.isDirectoryKey],
                                                     options: [.skipsHiddenFiles])) ?? []
        return children.contains { child in
            var isDir: ObjCBool = false
            return fm.fileExists(atPath: child.path, isDirectory: &isDir) && isDir.boolValue
        }
    }

    private func providerID(for folderName: String) -> String {
        let name = folderName.lowercased()
        if name.contains("video") || name.contains("photos") {
            return "com.apple.PhotosUIPrivate.PhotosPosterProvider"
        }
        if name.contains("mercury") {
            return "com.apple.MercuryPoster"
        }
        return "com.apple.WallpaperKit.CollectionsPoster"
    }

    // MARK: - копирование

    private func ensureDirectory(_ path: String) throws {
        if fm.fileExists(atPath: path) { return }
        do {
            try fm.createDirectory(atPath: path, withIntermediateDirectories: true)
        } catch {
            throw InstallError.failed("каталог \(path) не создаётся: \(error.localizedDescription)")
        }
    }

    private func copyTree(from source: URL, to destination: URL, identifier: Int) throws {
        try fm.createDirectory(at: destination, withIntermediateDirectories: true)
        let children = (try? fm.contentsOfDirectory(at: source,
                                                     includingPropertiesForKeys: [.isDirectoryKey],
                                                     options: [.skipsHiddenFiles])) ?? []

        for child in children.sorted(by: { $0.lastPathComponent < $1.lastPathComponent }) {
            let name = child.lastPathComponent
            if name.lowercased().contains("__macosx") { continue }
            var isDir: ObjCBool = false
            fm.fileExists(atPath: child.path, isDirectory: &isDir)

            if isDir.boolValue {
                let lower = name.lowercased()
                if lower.hasPrefix("ordered-descriptor") {
                    // PosterBoard сортирует такие каталоги по убыванию id.
                    let items = (try? fm.contentsOfDirectory(at: child,
                                                             includingPropertiesForKeys: [.isDirectoryKey],
                                                             options: [.skipsHiddenFiles]))?
                        .filter { $0.hasDirectoryPath || (try? $0.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true }
                        .sorted { $0.lastPathComponent < $1.lastPathComponent } ?? []
                    var ids = (0..<items.count).map { _ in Int.random(in: 1_000...9_999) }.sorted(by: >)
                    for item in items {
                        let next = ids.isEmpty ? identifier : ids.removeFirst()
                        let target = destination.appendingPathComponent(UUID().uuidString.uppercased())
                        try copyTree(from: item, to: target, identifier: next)
                    }
                } else {
                    try copyTree(from: child,
                                 to: destination.appendingPathComponent(name),
                                 identifier: identifier)
                }
                continue
            }

            let target = destination.appendingPathComponent(name)
            switch name {
            case "com.apple.posterkit.provider.descriptor.identifier":
                try "\(identifier)".data(using: .utf8)?.write(to: target)
            case "com.apple.posterkit.provider.contents.userInfo":
                try patchPlist(at: child, to: target, key: "wallpaperRepresentingIdentifier", value: identifier)
            default:
                if name.hasSuffix("Wallpaper.plist") {
                    try patchPlist(at: child, to: target, key: "identifier", value: identifier)
                } else {
                    try fm.copyItem(at: child, to: target)
                }
            }
        }
    }

    private func patchPlist(at source: URL, to destination: URL, key: String, value: Int) throws {
        guard let data = try? Data(contentsOf: source),
              var plist = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any] else {
            try fm.copyItem(at: source, to: destination)
            return
        }
        plist[key] = value
        let output = try PropertyListSerialization.data(fromPropertyList: plist, format: .binary, options: 0)
        try output.write(to: destination, options: .atomic)
    }
}
