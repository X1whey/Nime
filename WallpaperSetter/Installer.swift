import Foundation

enum InstallEngine: String, CaseIterable, Identifiable {
    case hotd0g

    init?(rawValue: String) {
        switch rawValue {
        case "hotd0g", "automatic", "legacy", "class7": self = .hotd0g
        default: return nil
        }
    }

    var id: String { rawValue }
    var title: String { "Hotd0g" }
    var detail: String { "Перед каждой операцией NIME проверяет фактический доступ через Hotd0g" }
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
    private var managedManifestURL: URL {
        fm.urls(for: .documentDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("PosterBoardManagedDescriptors.plist")
    }

    /// True when NIME has descriptors recorded for restore/cleanup.
    static func hasManagedBackup(fileManager: FileManager = .default) -> Bool {
        let url = fileManager.urls(for: .documentDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("PosterBoardManagedDescriptors.plist")
        guard let data = try? Data(contentsOf: url),
              let manifest = try? PropertyListDecoder().decode(ManagedManifest.self, from: data) else {
            return false
        }
        return !manifest.descriptors.isEmpty
    }

    init(log: @escaping (String) -> Void) {
        self.log = log
    }

    // MARK: - доступ

    /// Полный перебор маршрутов с route memory: сработавший в прошлый раз маршрут
    /// пробуется первым, при его неудаче сбрасывается и проходится весь список.
    @discardableResult
    func escalate(version: String) throws -> String {
        guard Engine.connected || Engine.connect().ok else {
            throw InstallError.access("канал к системному сервису не открылся")
        }
        var lastDetail = "нет подходящего каталога"
        let routeMemory = AccessRouteMemory(domain: "wallpaper")
        let preferred = routeMemory.preferredRoute
        let routes = AccessRouteMemory.prioritize(["bookmark", "inode", "library"], preferred: preferred)

        func runRoute(_ name: String, candidate: String) -> String? {
            let grant: GrantOutcome
            switch name {
            case "bookmark": grant = Engine.grant(path: candidate)
            case "inode": grant = Engine.grantByInode(path: candidate)
            default: grant = Engine.grantLibraryRoute(path: candidate)
            }
            if grant.ok {
                let resolved = grant.resolvedPath.isEmpty ? candidate : grant.resolvedPath
                log("доступ выдан (\(name)): \(candidate) [\(grant.tokenClass)]")
                return resolved
            }
            Engine.releaseGrant(handle: grant.handle)
            if !grant.detail.isEmpty {
                lastDetail = "\(candidate): \(grant.detail)"
            }
            return nil
        }

        for candidate in Posterboard.accessCandidates(version: version) {
            for name in routes {
                if let resolved = runRoute(name, candidate: candidate) {
                    routeMemory.recordSuccess(name)
                    return resolved
                }
                if name == preferred {
                    routeMemory.recordFailure(of: name)
                }
            }
        }
        throw InstallError.access(lastDetail)
    }

    // MARK: - установка

    func install(archive: URL, engine: InstallEngine = .hotd0g) throws -> Report {
        guard ProcessInfo.processInfo.operatingSystemVersion.majorVersion >= 16 else {
            throw InstallError.failed("Установка обоев PosterBoard требует iOS 16 или новее. На iOS 15 доступна вкладка «Пароли» при подтверждённой поддержке Hotd0g.")
        }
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
        defer { restorePosterboardStoreRoot() }
        if !foundLiveStore && requiresLiveStoreDiscovery {
            throw InstallError.failed("На iOS 27.3+ не найдено активное хранилище PosterBoard. Установка остановлена без записи в устаревший путь.")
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
            report.warnings.append("не удалось записать флаги обновления PosterBoard; может потребовать респринг")
        }
        Engine.diagnostic("wallpaper operation=apply stage=verified descriptors=\(report.installed) total=\(report.descriptorsTotal) providers=\(report.providers.joined(separator: ",")) result=all-content-match")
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
    func reset(engine: InstallEngine = .hotd0g) throws -> Int {
        guard ProcessInfo.processInfo.operatingSystemVersion.majorVersion >= 16 else {
            throw InstallError.failed("Очистка обоев PosterBoard доступна только на iOS 16 и новее.")
        }
        let records = try loadManagedDescriptors()
        guard !records.isEmpty else {
            log("сброс пропущен: нет управляемых приложением дескрипторов; системные и неизвестные записи не тронуты")
            return 0
        }
        log("движок очистки: \(engine.title)")
        let foundLiveStore = selectPosterBoardStoreRoot(engine: engine)
        defer { restorePosterboardStoreRoot() }
        if !foundLiveStore && requiresLiveStoreDiscovery {
            throw InstallError.failed("На iOS 27.3+ не найдено активное хранилище PosterBoard; очистка не выполнена.")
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
        log("сброс завершён: удалено управляемых дескрипторов \(removed); чужие и системные не тронуты")
        return removed
    }

    /// Explicit, separately-confirmed wipe of all recognized wallpaper descriptors
    /// across every known PosterBoard provider, including Apple/system entries.
    func resetAllWallpapers(engine: InstallEngine = .hotd0g) throws -> Int {
        guard ProcessInfo.processInfo.operatingSystemVersion.majorVersion >= 16 else {
            throw InstallError.failed("Очистка обоев PosterBoard доступна только на iOS 16 и новее.")
        }
        log("движок полной очистки: \(engine.title)")
        let foundLiveStore = selectPosterBoardStoreRoot(engine: engine)
        defer { restorePosterboardStoreRoot() }
        if !foundLiveStore && requiresLiveStoreDiscovery {
            throw InstallError.failed("На iOS 27.3+ не найдено активное хранилище PosterBoard; полная очистка не выполнена.")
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

    /// Use the Hotd0g route to discover the active PosterBoard store on supported releases.
    /// If a live store cannot be identified, callers retain the existing guarded fallback rules.
    @discardableResult
    private func selectPosterBoardStoreRoot(engine: InstallEngine) -> Bool {
        log("выбран движок \(engine.title): поиск активного хранилища PosterBoard через Hotd0g")
        if selectHotd0gLiveStoreRoot() { return true }
        if selectFallbackLiveStoreRoot() { return true }
        Posterboard.selectStoreRoot(Posterboard.storeRoot)
        if requiresLiveStoreDiscovery {
            log("Hotd0g: активное хранилище не найдено; запись в устаревший путь запрещена")
        } else {
            log("Hotd0g: live store не найден; используется только штатный совместимый путь \(Posterboard.storeRoot)")
        }
        return false
    }

    /// Hidden secondary discovery for wallpapers: if the primary inode route fails,
    /// try direct bookmarks and the Library route before giving up.
    private func selectFallbackLiveStoreRoot() -> Bool {
        guard Engine.connected || Engine.connect().ok else {
            log("Hotd0g fallback: системный канал недоступен")
            return false
        }
        let paths = Engine.inodeSweep().compactMap { $0["path"] as? String }
        let candidates = Self.hotd0gStoreCandidates(from: paths)
        guard !candidates.isEmpty else { return false }
        let marker = "/Library/Application Support/PRBPosterExtensionDataStore"
        let knownProviders = Set(Posterboard.providers.map { $0.id })

        let routeMemory = AccessRouteMemory(domain: "wallpaper-discovery")
        let preferred = routeMemory.preferredRoute

        for candidate in candidates.prefix(500) {
            let attempts: [(String, () -> GrantOutcome)] = [
                ("bookmark", { Engine.grant(path: candidate) }),
                ("library", { Engine.grantLibraryRoute(path: candidate) })
            ]
            let orderedAttempts = AccessRouteMemory.prioritize(attempts.map { $0.0 }, preferred: preferred)
                .compactMap { name in attempts.first { $0.0 == name } }
            for (name, makeGrant) in orderedAttempts {
                let grant = makeGrant()
                guard grant.ok else {
                    Engine.releaseGrant(handle: grant.handle)
                    if name == preferred { routeMemory.recordFailure(of: name) }
                    continue
                }
                let store = grant.resolvedPath.isEmpty ? candidate : grant.resolvedPath
                let versions = Engine.entries(at: store).filter { !$0.isEmpty && $0.allSatisfy(\.isNumber) }
                guard let version = versions.max(by: { (Int($0) ?? 0) < (Int($1) ?? 0) }) else {
                    Engine.releaseGrant(handle: grant.handle)
                    continue
                }
                let providers = Engine.entries(at: "\(store)/\(version)/Extensions")
                guard providers.contains(where: { knownProviders.contains($0) }),
                      let markerRange = candidate.range(of: marker) else {
                    Engine.releaseGrant(handle: grant.handle)
                    continue
                }
                let container = String(candidate[..<markerRange.lowerBound])
                let containerAttempts: [() -> GrantOutcome] = [
                    { Engine.grant(path: container) },
                    { Engine.grantLibraryRoute(path: container) },
                    { Engine.grantByInode(path: container) }
                ]
                var accessibleContainer: String?
                for (index, makeContainerGrant) in containerAttempts.enumerated() {
                    let containerGrant = makeContainerGrant()
                    if containerGrant.ok {
                        accessibleContainer = containerGrant.resolvedPath.isEmpty ? container : containerGrant.resolvedPath
                        break
                    }
                    if index < containerAttempts.count - 1 { Engine.releaseGrant(handle: containerGrant.handle) }
                }
                Posterboard.selectStoreRoot(store, containerAccessRoot: accessibleContainer)
                routeMemory.recordSuccess(name)
                log("Hotd0g fallback (\(name)): найдено активное хранилище PosterBoard \(store), структура \(version)")
                return true
            }
        }
        return false
    }

    /// On recent iOS releases the live PosterBoard app-container store must be resolved;
    /// writing to the similarly named global compatibility path can succeed but remain invisible.
    private var requiresLiveStoreDiscovery: Bool {
        let os = ProcessInfo.processInfo.operatingSystemVersion
        return os.majorVersion > 27 || (os.majorVersion == 27 && os.minorVersion >= 3)
    }

    static func hotd0gStoreCandidates(from paths: [String]) -> [String] {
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

    private func selectHotd0gLiveStoreRoot() -> Bool {
        guard Engine.connected || Engine.connect().ok else {
            log("Hotd0g: системный канал недоступен для поиска live store")
            return false
        }
        let paths = Engine.inodeSweep().compactMap { $0["path"] as? String }
        let candidates = Self.hotd0gStoreCandidates(from: paths)
        log("Hotd0g inode scan: \(paths.count) путей, \(candidates.count) кандидатов хранилища")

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
            log("Hotd0g: найдено активное хранилище PosterBoard \(store), структура \(version)")
            if accessibleContainer == nil {
                log("Hotd0g: каталог настроек контейнера недоступен; обновление может потребовать открыть PosterBoard вручную")
            }
            return true
        }
        return false
    }

    private func restorePosterboardStoreRoot() {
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
