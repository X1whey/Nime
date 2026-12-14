import Foundation

enum InstallEngine: String, CaseIterable, Identifiable {
    case automatic
    case class7
    case legacy

    var id: String { rawValue }
    var title: String {
        switch self {
        case .automatic: return "Авто"
        case .class7: return "Class-7 · iOS 27.2–27.2.1"
        case .legacy: return "Legacy · до 27.2 и с iOS 27.3+"
        }
    }
    var detail: String {
        switch self {
        case .automatic: return "Подбирает способ доступа по версии iOS"
        case .class7: return "Для iOS до 27.2.2 · требует App Group entitlement"
        case .legacy: return "Основной на iOS 27.3 · без App Group entitlement"
        }
    }
}

struct ManagedDescriptorRecord: Codable, Hashable {
    let version: String
    let provider: String
    let folderName: String
}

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

    private struct ManagedManifest: Codable {
        var descriptors: [ManagedDescriptorRecord]
    }

    private let log: (String) -> Void
    private let fm = FileManager.default
    private var kamuiAccessHandle: Int64?
    private var managedManifestURL: URL {
        fm.urls(for: .documentDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("PosterBoardManagedDescriptors.plist")
    }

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

    func install(archive: URL, engine: InstallEngine = .automatic) throws -> Report {
        log("движок установки: \(engine.title)")
        var report = Report()
        let workRoot = fm.temporaryDirectory.appendingPathComponent("tendie-\(UUID().uuidString)")
        try fm.createDirectory(at: workRoot, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: workRoot) }

        let extraction = try ZipExtractor.extract(archive: archive, to: workRoot)
        log("ZIP entries: \(extraction.entryNames.count), распаковано файлов: \(extraction.extractedCount)")
        let preview = extraction.entryNames.prefix(5).map { name in
            let leaf = name.split(separator: "/").last.map(String.init) ?? name
            return leaf.count > 36 ? "…" + String(leaf.suffix(35)) : leaf
        }.joined(separator: " · ")
        if !preview.isEmpty {
            let remaining = max(0, extraction.entryNames.count - min(5, extraction.entryNames.count))
            log("Содержимое ZIP (первые \(min(5, extraction.entryNames.count)) из \(extraction.entryNames.count)): \(preview)\(remaining > 0 ? " · ещё \(remaining)" : "")")
        }
        guard extraction.extractedCount > 0 else {
            throw InstallError.noExtractedFiles(extraction.entryNames)
        }
        log("архив распакован")

        let sources = descriptorSources(in: workRoot)
        if sources.contains(where: { $0.lastPathComponent.lowercased() == "container" }) {
            throw InstallError.containerDump
        }
        guard !sources.isEmpty else {
            let preview = archivePreview(workRoot)
            if containsConfigurations(in: workRoot) { throw InstallError.configurationsOnly }
            throw InstallError.emptyArchive(preview)
        }
        let descriptors = sources.flatMap { source in descriptorDirs(in: source).map { (source, $0) } }
        guard !descriptors.isEmpty else {
            throw InstallError.failed("в архиве нет отдельных каталогов дескрипторов")
        }

        let foundLiveStore = selectPosterBoardStoreRoot(engine: engine)
        defer { releaseKamuiAccess() }
        if !foundLiveStore && requiresLiveStoreDiscovery {
            throw InstallError.failed("На iOS 27.3+ не найдено активное хранилище PosterBoard. Установка остановлена без записи в устаревший путь.")
        }
        if !foundLiveStore && (engine == .class7 || (engine == .automatic && requiresModernAppGroupEscape)) {
            throw InstallError.failed("Для Class-7 на iOS 27.2–27.2.1 нужен App Group entitlement и доступ к контейнеру PosterBoard. На iOS 27.3 выбери Legacy.")
        }
        let version = currentVersion()
        let access: String
        if foundLiveStore {
            access = Posterboard.activeStoreRoot
        } else {
            access = try escalate(version: version)
        }
        log("работаю в версии структуры \(version) (точка доступа: \(access))")

        let oldManifest = try loadManagedDescriptors()
        let existingDescriptors = Posterboard.descriptorCount(version: version)
        var planned: [(source: URL, record: ManagedDescriptorRecord, destinationRoot: String)] = []
        for (source, descriptor) in descriptors {
            let provider = providerID(for: source.path)
            let folderName = UUID().uuidString.uppercased()
            let wallpaperID = Int.random(in: 10_000...99_999)
            try rewriteDescriptorIdentity(at: descriptor, wallpaperID: wallpaperID)
            let record = ManagedDescriptorRecord(version: version, provider: provider, folderName: folderName)
            guard Self.managedDestination(for: record, storeRoot: Posterboard.activeStoreRoot) != nil else {
                throw InstallError.failed("создан небезопасный идентификатор дескриптора")
            }
            planned.append((descriptor, record, Posterboard.descriptorsRoot(version: version, provider: provider)))
        }
        let newRecords = planned.map(\.record)
        guard Set(oldManifest).count == oldManifest.count,
              Set(newRecords).count == newRecords.count,
              Set(oldManifest).isDisjoint(with: newRecords) else {
            throw InstallError.failed("manifest содержит повторяющиеся ID; установка остановлена")
        }
        for item in planned {
            let destination = URL(fileURLWithPath: item.destinationRoot, isDirectory: true)
                .appendingPathComponent(item.record.folderName, isDirectory: true)
            guard !fm.fileExists(atPath: destination.path) else {
                throw InstallError.failed("дескриптор \(item.record.folderName) уже существует; установка остановлена")
            }
        }
        // Write intent first, so a crash during a later copy leaves only app-owned paths
        // eligible for cleanup. Reset never sweeps or deletes untracked PosterBoard items.
        try saveManagedDescriptors(oldManifest + newRecords)
        var attemptedDestinations: [URL] = []

        do {
            for item in planned {
                try ensureDirectory(item.destinationRoot)
                let destinationURL = URL(fileURLWithPath: item.destinationRoot, isDirectory: true)
                    .appendingPathComponent(item.record.folderName, isDirectory: true)
                guard !fm.fileExists(atPath: destinationURL.path) else {
                    throw InstallError.failed("дескриптор \(item.record.folderName) неожиданно появился; установка остановлена")
                }
                attemptedDestinations.append(destinationURL)
                try Self.copyDescriptorTree(from: item.source, to: destinationURL, fileManager: fm)
                let marker = destinationURL.appendingPathComponent("com.apple.posterkit.provider.descriptor.identifier")
                let versions = destinationURL.appendingPathComponent("versions", isDirectory: true)
                var isDirectory: ObjCBool = false
                let hasMarker = fm.fileExists(atPath: marker.path, isDirectory: &isDirectory) && !isDirectory.boolValue
                let hasVersions = fm.fileExists(atPath: versions.path, isDirectory: &isDirectory) && isDirectory.boolValue
                guard hasMarker, hasVersions else {
                    let missing = [!hasMarker ? "provider.descriptor.identifier" : nil,
                                   !hasVersions ? "versions/" : nil].compactMap { $0 }.joined(separator: ", ")
                    let sourceChildren = (try? fm.contentsOfDirectory(atPath: item.source.path))?.joined(separator: ", ") ?? "не удалось перечислить"
                    let destinationChildren = (try? fm.contentsOfDirectory(atPath: destinationURL.path))?.joined(separator: ", ") ?? "не удалось перечислить"
                    throw InstallError.failed("дескриптор скопирован неполностью: отсутствует \(missing); источник=[\(sourceChildren)]; назначение=[\(destinationChildren)]")
                }
                report.installed += 1
                if !report.providers.contains(item.record.provider) { report.providers.append(item.record.provider) }
                log("дескриптор установлен с новым согласованным ID: \(destinationURL.path)")
            }

            report.descriptorsTotal = Posterboard.descriptorCount(version: version)
            guard report.descriptorsTotal >= existingDescriptors + planned.count else {
                throw InstallError.failed("файлы скопированы, но проверка PosterBoard показывает \(report.descriptorsTotal), ожидалось не менее \(existingDescriptors + planned.count); копии будут удалены")
            }
        } catch {
            for destination in attemptedDestinations {
                try? fm.removeItem(at: destination)
            }
            try? saveManagedDescriptors(oldManifest)
            throw error
        }

        if report.descriptorsTotal > Posterboard.softLimit {
            report.warnings.append("дескрипторов \(report.descriptorsTotal), PosterBoard держит примерно \(Posterboard.softLimit) — лишние могут не отобразиться")
        }
        if !writePosterBoardRefreshPreferences() {
            report.warnings.append("не удалось записать флаги обновления PosterBoard; может потребоваться респринг")
        }
        return report
    }

    /// Ask PosterBoard to rebuild cached wallpaper data on its next launch.
    /// Preserve unrelated preferences rather than replacing the entire plist.
    private func writePosterBoardRefreshPreferences() -> Bool {
        guard let containerAccessRoot = Posterboard.activeContainerAccessRoot else {
            log("PosterBoard refresh prefs skipped: active PosterBoard app-container is not accessible")
            return false
        }
        let prefsDir = containerAccessRoot + "/Library/Preferences"
        do {
            try fm.createDirectory(atPath: prefsDir, withIntermediateDirectories: true)
            let prefs = prefsDir + "/com.apple.PosterBoard.unprotectedUserDefaults.plist"
            var values = (NSDictionary(contentsOfFile: prefs) as? [String: Any]) ?? [:]
            values["PBF_RESET_FILE_PROTECTIONS"] = true
            values["PBF_LOCALE_DID_CHANGE"] = false
            let data = try PropertyListSerialization.data(fromPropertyList: values, format: .binary, options: 0)
            try data.write(to: URL(fileURLWithPath: prefs), options: .atomic)
            log("PosterBoard refresh prefs updated: \(prefs)")
            return true
        } catch {
            log("PosterBoard refresh prefs failed: \(error.localizedDescription)")
            return false
        }
    }

    /// Removes only descriptor folders recorded by this app. Never sweeps stock or unknown items.
    func reset(engine: InstallEngine = .automatic) throws -> Int {
        let records = try loadManagedDescriptors()
        guard !records.isEmpty else {
            log("сброс пропущен: нет управляемых приложением дескрипторов; системные и неизвестные записи не тронуты")
            return 0
        }
        log("движок очистки: \(engine.title)")
        let foundLiveStore = selectPosterBoardStoreRoot(engine: engine)
        defer { releaseKamuiAccess() }
        if !foundLiveStore && requiresLiveStoreDiscovery {
            throw InstallError.failed("На iOS 27.3+ не найдено активное хранилище PosterBoard; очистка не выполнена.")
        }
        if !foundLiveStore && (engine == .class7 || (engine == .automatic && requiresModernAppGroupEscape)) {
            throw InstallError.failed("Для Class-7 на iOS 27.2–27.2.1 нужен App Group entitlement и доступ к контейнеру PosterBoard; очистка не выполнена.")
        }
        let version = currentVersion()
        if !foundLiveStore { _ = try escalate(version: version) }

        var remaining = records
        var removed = 0
        for record in records {
            guard let destination = Self.managedDestination(for: record, storeRoot: Posterboard.activeStoreRoot) else {
                throw InstallError.failed("manifest содержит небезопасный путь; удаление остановлено")
            }
            var isDirectory: ObjCBool = false
            guard fm.fileExists(atPath: destination.path, isDirectory: &isDirectory) else {
                remaining.removeAll { $0 == record }
                try saveManagedDescriptors(remaining)
                continue
            }
            let values = try destination.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey])
            let marker = destination.appendingPathComponent("com.apple.posterkit.provider.descriptor.identifier")
            let markerValues = try? marker.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey])
            guard isDirectory.boolValue, values.isSymbolicLink != true,
                  markerValues?.isRegularFile == true,
                  markerValues?.isSymbolicLink != true else {
                throw InstallError.failed("дескриптор \(record.folderName) не прошёл проверку безопасности; удаление остановлено")
            }
            try fm.removeItem(at: destination)
            removed += 1
            remaining.removeAll { $0 == record }
            try saveManagedDescriptors(remaining)
            log("удалён дескриптор, установленный приложением: \(record.folderName)")
        }
        log("сброс завершён: удалено управляемых дескрипторов \(removed); чужие и системные не затронуты")
        return removed
    }

    /// Explicit, separately-confirmed wipe of all recognized wallpaper descriptors
    /// across every known PosterBoard provider, including Apple/system entries.
    func resetAllWallpapers(engine: InstallEngine = .automatic) throws -> Int {
        log("движок полной очистки: \(engine.title)")
        let foundLiveStore = selectPosterBoardStoreRoot(engine: engine)
        defer { releaseKamuiAccess() }
        if !foundLiveStore && requiresLiveStoreDiscovery {
            throw InstallError.failed("На iOS 27.3+ не найдено активное хранилище PosterBoard; полная очистка не выполнена.")
        }
        if !foundLiveStore && (engine == .class7 || (engine == .automatic && requiresModernAppGroupEscape)) {
            throw InstallError.failed("Для полной очистки Class-7 на iOS 27.2–27.2.1 нужен App Group entitlement; данные не изменены.")
        }
        let version = currentVersion()
        if !foundLiveStore { _ = try escalate(version: version) }

        var removed = 0
        var skippedEntries = false
        for provider in Posterboard.providers {
            let root = URL(fileURLWithPath: Posterboard.descriptorsRoot(version: version, provider: provider.id), isDirectory: true).standardizedFileURL
            var isDirectory: ObjCBool = false
            guard fm.fileExists(atPath: root.path, isDirectory: &isDirectory) else { continue }
            let rootValues = try root.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey])
            guard isDirectory.boolValue, rootValues.isSymbolicLink != true else {
                throw InstallError.failed("каталог дескрипторов провайдера \(provider.id) не прошёл проверку безопасности")
            }
            let children = try fm.contentsOfDirectory(at: root, includingPropertiesForKeys: [.isDirectoryKey, .isSymbolicLinkKey], options: [])
            for child in children {
                let destination = child.standardizedFileURL
                guard destination.deletingLastPathComponent() == root else {
                    throw InstallError.failed("обнаружен небезопасный путь при полной очистке; операция остановлена")
                }
                guard Self.isRecognizedDescriptorChild(destination, in: root) else {
                    skippedEntries = true
                    log("пропущена папка без безопасных признаков дескриптора: \(destination.lastPathComponent)")
                    continue
                }
                try fm.removeItem(at: destination)
                removed += 1
                log("удалён дескриптор из \(provider.id): \(destination.lastPathComponent)")
            }
        }
        if !skippedEntries {
            try saveManagedDescriptors([])
        } else {
            log("manifest NIME сохранён: в каталогах остались пропущенные нераспознанные записи")
        }
        if !writePosterBoardRefreshPreferences() {
            log("предупреждение: флаги обновления PosterBoard не записаны после полной очистки")
        }
        log("полная очистка завершена: удалено дескрипторов \(removed) во всех провайдерах")
        return removed
    }

    static func isRecognizedDescriptorChild(_ destination: URL, in root: URL) -> Bool {
        let root = root.standardizedFileURL
        let destination = destination.standardizedFileURL
        guard destination.deletingLastPathComponent() == root else { return false }
        guard let values = try? destination.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey]),
              values.isDirectory == true, values.isSymbolicLink != true else { return false }
        let marker = destination.appendingPathComponent("com.apple.posterkit.provider.descriptor.identifier")
        let versions = destination.appendingPathComponent("versions", isDirectory: true)
        let markerValues = try? marker.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey])
        let versionsValues = try? versions.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey])
        return markerValues?.isRegularFile == true && markerValues?.isSymbolicLink != true
            && versionsValues?.isDirectory == true && versionsValues?.isSymbolicLink != true
    }

    static func managedDestination(for record: ManagedDescriptorRecord, storeRoot: String) -> URL? {
        let validProviders = Set(Posterboard.providers.map(\.id))
        guard !record.version.isEmpty, record.version.allSatisfy(\.isNumber),
              validProviders.contains(record.provider),
              UUID(uuidString: record.folderName) != nil else { return nil }
        let root = URL(fileURLWithPath: storeRoot, isDirectory: true)
            .appendingPathComponent(record.version, isDirectory: true)
            .appendingPathComponent("Extensions", isDirectory: true)
            .appendingPathComponent(record.provider, isDirectory: true)
            .appendingPathComponent("descriptors", isDirectory: true)
            .standardizedFileURL
        let destination = root.appendingPathComponent(record.folderName, isDirectory: true).standardizedFileURL
        guard destination.deletingLastPathComponent().path == root.path else { return nil }
        return destination
    }

    private func loadManagedDescriptors() throws -> [ManagedDescriptorRecord] {
        guard fm.fileExists(atPath: managedManifestURL.path) else { return [] }
        do {
            let manifest = try PropertyListDecoder().decode(ManagedManifest.self, from: Data(contentsOf: managedManifestURL))
            guard Set(manifest.descriptors).count == manifest.descriptors.count,
                  manifest.descriptors.allSatisfy({ Self.managedDestination(for: $0, storeRoot: Posterboard.activeStoreRoot) != nil }) else {
                throw InstallError.failed("manifest содержит небезопасные или повторяющиеся записи")
            }
            return manifest.descriptors
        } catch let error as InstallError {
            throw error
        } catch {
            throw InstallError.failed("manifest установленных обоев повреждён; безопасная очистка отменена")
        }
    }

    private func saveManagedDescriptors(_ descriptors: [ManagedDescriptorRecord]) throws {
        let data = try PropertyListEncoder().encode(ManagedManifest(descriptors: descriptors))
        try data.write(to: managedManifestURL, options: .atomic)
    }

    // MARK: - версия структуры

    /// iOS 27.2–27.2.1 uses the class-7 App Group route; later 27.3 uses Legacy.
    /// Search the known MCM container roots for the class-7 route.
    @discardableResult
    private func selectPosterBoardStoreRoot(engine: InstallEngine) -> Bool {
        let useLegacy = engine == .legacy || (engine == .automatic && !requiresModernAppGroupEscape)
        if useLegacy {
            log("выбран Legacy-движок: поиск активного хранилища через inode/VoiceShortcuts")
            if requiresLiveStoreDiscovery, selectLegacyLiveStoreRoot() {
                return true
            }
            Posterboard.selectStoreRoot(Posterboard.storeRoot)
            if requiresLiveStoreDiscovery {
                log("Legacy: активное хранилище не найдено; на этой версии не будет записи в совместимый старый путь")
            } else {
                log("Legacy: используется совместимый путь \(Posterboard.storeRoot)")
            }
            return false
        }
        guard engine == .class7 || Engine.hasKamuiAppGroup else {
            log("App Group entitlement отсутствует: выбранный Class-7 маршрут недоступен")
            Posterboard.selectStoreRoot(Posterboard.storeRoot)
            return false
        }

        let roots = [
            "/private/var/mobile/Containers/Data/Application",
            "/private/var/mobile/Containers/Shared/AppGroup",
            "/private/var/containers/Shared/SystemGroup",
            "/private/var/containers/Data/System",
            "/private/var/mobile/Containers/Data/InternalDaemon",
            "/private/var/mobile/Containers/Data/PluginKitPlugin"
        ]
        guard Engine.hasKamuiAppGroup else {
            log("App Group entitlement отсутствует: используется Legacy-маршрут")
            Posterboard.selectStoreRoot(Posterboard.storeRoot)
            return false
        }

        let paths = Engine.inodeSweep().compactMap { $0["path"] as? String }
        var candidates = Set<String>()
        for root in roots {
            let prefix = root + "/"
            for path in paths where path.hasPrefix(prefix) {
                let remainder = path.dropFirst(prefix.count)
                guard !remainder.isEmpty, !remainder.contains("/") else { continue }
                candidates.insert(root + "/" + remainder)
            }
        }
        let orderedCandidates = candidates.sorted { left, right in
            let leftIsApp = left.contains("/Containers/Data/Application/")
            let rightIsApp = right.contains("/Containers/Data/Application/")
            return leftIsApp == rightIsApp ? left < right : leftIsApp
        }
        log("KAMUI class-7 поиск: App Group найден, MCM-контейнеров-кандидатов \(orderedCandidates.count)")

        for candidate in orderedCandidates.prefix(500) {
            var link: NSString?
            var detail: NSString?
            var handle: Int64 = -1
            let grant = Engine.kamuiGrant(path: candidate)
            let granted = grant.ok
            link = grant.resolvedPath as NSString
            handle = grant.handle
            detail = grant.detail as NSString
            guard granted, let appContainer = link as String? else {
                if candidate == orderedCandidates.first {
                    log("class-7 пример отказа для \(candidate): \(detail as String? ?? "нет подробностей")")
                }
                continue
            }

            let store = appContainer + "/Library/Application Support/PRBPosterExtensionDataStore"
            let versions = Engine.entries(at: store).filter { !$0.isEmpty && $0.allSatisfy(\.isNumber) }
            guard let version = versions.max(by: { (Int($0) ?? 0) < (Int($1) ?? 0) }) else {
                Engine.endKamuiGrant(handle: handle)
                continue
            }
            let extensions = Engine.entries(at: store + "/" + version + "/Extensions")
            guard extensions.contains(Posterboard.providers[0].id) else {
                Engine.endKamuiGrant(handle: handle)
                continue
            }

            kamuiAccessHandle = handle
            Posterboard.selectStoreRoot(store, containerAccessRoot: appContainer)
            log("KAMUI: найден контейнер PosterBoard \(candidate), active store \(store), структура \(version)")
            return true
        }

        Posterboard.selectStoreRoot(Posterboard.storeRoot)
        log("KAMUI: ни в одном из \(orderedCandidates.count) контейнеров не найден PRBPosterExtensionDataStore с CollectionsPoster")
        return false
    }

    /// The iOS 27.3+ Legacy path must resolve the live PosterBoard app-container store;
    /// writing to the similarly named global compatibility path can succeed but remain invisible.
    private var requiresLiveStoreDiscovery: Bool {
        let os = ProcessInfo.processInfo.operatingSystemVersion
        return os.majorVersion > 27 || (os.majorVersion == 27 && os.minorVersion >= 3)
    }

    static func legacyStoreCandidates(from paths: [String]) -> [String] {
        let marker = "/Library/Application Support/PRBPosterExtensionDataStore"
        let allowedRoots = [
            "/private/var/mobile/Containers/Data/Application/",
            "/private/var/containers/Shared/SystemGroup/",
            "/private/var/containers/Data/System/",
            "/private/var/mobile/Containers/Data/PluginKitPlugin/"
        ]
        let candidates = paths.compactMap { path -> String? in
            guard allowedRoots.contains(where: { path.hasPrefix($0) }),
                  let range = path.range(of: marker) else { return nil }
            let suffix = path[range.upperBound...]
            guard suffix.isEmpty || suffix.hasPrefix("/") else { return nil }
            return String(path[..<range.upperBound])
        }
        return Array(Set(candidates)).sorted { left, right in
            let leftIsApp = left.contains("/Containers/Data/Application/")
            let rightIsApp = right.contains("/Containers/Data/Application/")
            return leftIsApp == rightIsApp ? left < right : leftIsApp
        }
    }

    private func selectLegacyLiveStoreRoot() -> Bool {
        guard Engine.connected || Engine.connect().ok else {
            log("Legacy: системный канал недоступен для поиска live store")
            return false
        }
        let paths = Engine.inodeSweep().compactMap { $0["path"] as? String }
        let candidates = Self.legacyStoreCandidates(from: paths)
        log("Legacy inode scan: \(paths.count) путей, \(candidates.count) кандидатов хранилища")

        let marker = "/Library/Application Support/PRBPosterExtensionDataStore"
        for candidate in candidates.prefix(500) {
            let grant = Engine.grantByInode(path: candidate)
            guard grant.ok else { continue }
            let store = grant.resolvedPath.isEmpty ? candidate : grant.resolvedPath
            let versions = Engine.entries(at: store).filter { !$0.isEmpty && $0.allSatisfy(\.isNumber) }
            guard let version = versions.max(by: { (Int($0) ?? 0) < (Int($1) ?? 0) }) else { continue }
            let providers = Engine.entries(at: "\(store)/\(version)/Extensions")
            guard providers.contains(Posterboard.providers[0].id) else { continue }

            guard let markerRange = candidate.range(of: marker) else { continue }
            let container = String(candidate[..<markerRange.lowerBound])
            let containerGrant = Engine.grantByInode(path: container)
            let accessibleContainer = containerGrant.ok
                ? (containerGrant.resolvedPath.isEmpty ? container : containerGrant.resolvedPath)
                : nil
            Posterboard.selectStoreRoot(store, containerAccessRoot: accessibleContainer)
            log("Legacy: найдено активное хранилище PosterBoard \(store), структура \(version)")
            if accessibleContainer == nil {
                log("Legacy: каталог настроек контейнера недоступен; обновление может потребовать открыть PosterBoard вручную")
            }
            return true
        }
        return false
    }

    /// Class-7 is the supported automatic route through iOS 27.2.1.
    /// iOS 27.3 switches back to Legacy.
    private var requiresModernAppGroupEscape: Bool {
        let os = ProcessInfo.processInfo.operatingSystemVersion
        return os.majorVersion == 27 && os.minorVersion == 2 && os.patchVersion <= 1
    }

    private func releaseKamuiAccess() {
        if let handle = kamuiAccessHandle {
            Engine.endKamuiGrant(handle: handle)
            kamuiAccessHandle = nil
            log("KAMUI: App Group Caches symlink восстановлен, sandbox extension освобождён")
        }
        if Posterboard.activeStoreRoot != Posterboard.storeRoot || Posterboard.activeContainerAccessRoot != nil {
            Posterboard.selectStoreRoot(Posterboard.storeRoot)
        }
    }

    private func currentVersion() -> String {
        if let items = try? fm.contentsOfDirectory(atPath: Posterboard.activeStoreRoot),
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

    /// Copy one level at a time so filesystem errors identify the exact resource instead of
    /// leaving an opaque, partially copied directory tree on protected PosterBoard storage.
    static func copyDescriptorTree(from source: URL, to destination: URL, fileManager: FileManager = .default) throws {
        try fileManager.createDirectory(at: destination, withIntermediateDirectories: true)
        let children = try fileManager.contentsOfDirectory(at: source, includingPropertiesForKeys: [.isDirectoryKey, .isSymbolicLinkKey], options: [])
        for child in children {
            let values = try child.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey])
            let target = destination.appendingPathComponent(child.lastPathComponent, isDirectory: values.isDirectory == true)
            guard values.isSymbolicLink != true else {
                throw InstallError.failed("архив содержит символическую ссылку, установка остановлена: \(child.lastPathComponent)")
            }
            if values.isDirectory == true {
                try copyDescriptorTree(from: child, to: target, fileManager: fileManager)
            } else {
                do {
                    try fileManager.copyItem(at: child, to: target)
                } catch {
                    throw InstallError.failed("не удалось скопировать \(child.lastPathComponent): \(error.localizedDescription)")
                }
            }
        }
    }

    private func rewriteDescriptorIdentity(at root: URL, wallpaperID: Int) throws {
        guard let enumerator = fm.enumerator(at: root, includingPropertiesForKeys: nil) else {
            throw InstallError.failed("не удалось прочитать файлы дескриптора \(root.lastPathComponent)")
        }
        var updated = 0
        for case let file as URL in enumerator {
            let name = file.lastPathComponent
            if name == "com.apple.posterkit.provider.descriptor.identifier" {
                try Data(String(wallpaperID).utf8).write(to: file, options: .atomic)
                updated += 1
                continue
            }
            guard name == "com.apple.posterkit.provider.contents.userInfo" || name.hasSuffix("Wallpaper.plist") else { continue }
            let data = try Data(contentsOf: file)
            var format = PropertyListSerialization.PropertyListFormat.binary
            guard var plist = try PropertyListSerialization.propertyList(from: data, options: [], format: &format) as? [String: Any] else {
                throw InstallError.failed("неверный plist метаданных: \(name)")
            }
            plist[name.hasSuffix("Wallpaper.plist") ? "identifier" : "wallpaperRepresentingIdentifier"] = wallpaperID
            let patched = try PropertyListSerialization.data(fromPropertyList: plist, format: format, options: 0)
            try patched.write(to: file, options: .atomic)
            updated += 1
        }
        guard updated > 0 else {
            throw InstallError.failed("в дескрипторе нет файлов идентификатора PosterBoard")
        }
        log("идентификатор дескриптора согласован: \(wallpaperID), файлов метаданных: \(updated)")
    }

    private func ensureDirectory(_ path: String) throws {
        if fm.fileExists(atPath: path) { return }
        do {
            try fm.createDirectory(atPath: path, withIntermediateDirectories: true)
        } catch {
            throw InstallError.failed("каталог \(path) не создаётся: \(error.localizedDescription)")
        }
    }

}
