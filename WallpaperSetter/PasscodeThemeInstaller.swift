import Foundation
import UIKit
import Darwin

/// Installs only the passcode-key PNG files covered by the sample .passthm layout.
/// The Hotd0g grant is restricted to an existing TelephonyUI cache directory; it never
/// accepts arbitrary user-provided paths.
enum PasscodeGrantStrategy: String, CaseIterable, Identifiable {
    case automatic = "automatic"
    case libraryRoute = "libraryRoute"
    case bookmark = "bookmark"
    case fidTarget = "fidTarget"
    case fidParent = "fidParent"
    case photos = "photos"

    var id: String { rawValue }
    var title: String {
        switch self {
        case .automatic: return "Авто (Mobile Documents → Library → Caches, затем bookmark/fid)"
        case .libraryRoute: return "Mobile Documents → Library → Caches (как SwissKnife)"
        case .bookmark: return "Bookmark"
        case .fidTarget: return "LocalStorage fid · папка темы"
        case .fidParent: return "LocalStorage fid · Caches"
        case .photos: return "PhotosFileProvider (не для Library/Caches)"
        }
    }
}

final class PasscodeThemeInstaller {
    struct Report {
        let variant: String
        let installedFiles: Int
        let detail: String
    }

    enum ThemeError: LocalizedError {
        case invalidArchive(String)
        case noCompatibleCache
        case noKeyFiles
        case accessDenied(String)
        case noBackup
        case failed(String)

        var errorDescription: String? {
            switch self {
            case .invalidArchive(let detail): return "Тема .passthm не прошла проверку: \(detail)"
            case .noCompatibleCache: return "Не найден поддерживаемый кэш TelephonyUI. Сначала открой экран ввода код-пароля, затем вернись в NIME и повтори."
            case .noKeyFiles: return "В кэше не найдено клавиш код-пароля для сброса. Открой системный экран код-пароля и проверь доступ Hotd0g."
            case .accessDenied(let detail): return "Hotd0g не подтвердил доступ к кэшу код-пароля: \(detail)"
            case .noBackup: return "В NIME нет сохранённой копии оригинальных клавиш код-пароля для восстановления."
            case .failed(let detail): return detail
            }
        }
    }

    private struct BackupManifest: Codable {
        var touchedNames: [String]
        var originalNames: [String]
    }

    struct ThemePayload {
        let version: String
        let files: [String: Data]
    }

    private let fileManager = FileManager.default
    private static let supportedVersions = ["10", "9", "8"]

    static let libraryRouteMobileDocuments = "/private/var/mobile/Library/Mobile Documents"
    static let libraryRouteLibrary = "/private/var/mobile/Library"
    static let passcodeCacheRoot = "/private/var/mobile/Library/Caches"

    /// Fixed step order of the SwissKnife route, independent of the device.
    static func libraryRouteSteps(version: String) -> [String]? {
        guard supportedVersions.contains(version) else { return nil }
        return [libraryRouteMobileDocuments, libraryRouteLibrary,
                "\(passcodeCacheRoot)/TelephonyUI-\(version)"]
    }

    private let maxPNGBytes = 2 * 1024 * 1024
    private let maxDimension: UInt32 = 2048

    func apply(archive: URL) throws -> Report {
        let payload = try loadPayload(archive: archive)
        Engine.diagnostic("passcode operation=apply stage=payload-verified variant=TelephonyUI-\(payload.version) files=\(payload.files.count)")
        // The XPC diagnostic may time out even while Hotd0g can still grant a scoped path.
        // Warm the connection, but judge access by the actual grant and filesystem checks.
        if !Engine.connected { _ = Engine.connect() }
        let (cache, grant) = try accessibleCache(matching: payload.version)
        defer { Engine.releaseGrant(handle: grant.handle) }

        var directoryStat = stat()
        guard lstat(cache.path, &directoryStat) == 0, (directoryStat.st_mode & S_IFMT) == S_IFDIR,
              fileManager.isWritableFile(atPath: cache.path) else {
            throw ThemeError.accessDenied("каталог кэша не подтвердил право записи")
        }

        let backupRoot = backupDirectory(for: payload.version)
        try fileManager.createDirectory(at: backupRoot, withIntermediateDirectories: true)
        let manifestURL = backupRoot.appendingPathComponent("manifest.json")
        var manifest = BackupManifest(touchedNames: [], originalNames: [])
        if fileManager.fileExists(atPath: manifestURL.path) {
            guard let stored = try? readRegularFileIfPresent(at: manifestURL),
                  let decoded = try? JSONDecoder().decode(BackupManifest.self, from: stored),
                  Self.isValidManifest(decoded) else {
                throw ThemeError.failed("не удалось проверить сохранённый manifest; установка остановлена без изменения системных файлов")
            }
            manifest = decoded
        }

        let targets = payload.files.mapValues { $0 }
        let newNames = Set(targets.keys)
        let previouslyTouched = Set(manifest.touchedNames)
        let affectedNames = previouslyTouched.union(newNames).sorted()
        guard affectedNames.allSatisfy(Self.isSafeTargetName),
              manifest.originalNames.allSatisfy(Self.isSafeTargetName) else {
            throw ThemeError.failed("локальная запись резервной копии содержит небезопасное имя файла")
        }
        var preOperation: [String: Data] = [:]

        for name in affectedNames {
            let url = cache.appendingPathComponent(name, isDirectory: false)
            let existing = try readRegularFileIfPresent(at: url)
            if newNames.contains(name), existing == nil {
                throw ThemeError.failed("целевая клавиша \(name) отсутствует в кэше; NIME не создаёт системные файлы")
            }
            preOperation[name] = existing
        }

        // Preserve untouched stock images once, before the first replacement.
        var originalNames = Set(manifest.originalNames)
        for name in newNames where !manifest.touchedNames.contains(name) {
            let target = cache.appendingPathComponent(name, isDirectory: false)
            if let original = try readRegularFileIfPresent(at: target) {
                try original.write(to: backupRoot.appendingPathComponent(name), options: .atomic)
                originalNames.insert(name)
            }
        }

        do {
            // Remove old-theme overlays that are not part of the new theme by restoring
            // their saved original or deleting them if they did not exist before NIME.
            for name in previouslyTouched.subtracting(newNames) {
                let target = cache.appendingPathComponent(name, isDirectory: false)
                if originalNames.contains(name) {
                    let original = try Data(contentsOf: backupRoot.appendingPathComponent(name))
                    try original.write(to: target, options: .atomic)
                } else if fileManager.fileExists(atPath: target.path) {
                    try fileManager.removeItem(at: target)
                }
            }

            for name in targets.keys.sorted() {
                let target = cache.appendingPathComponent(name, isDirectory: false)
                try targets[name]!.write(to: target, options: .atomic)
                guard try Data(contentsOf: target) == targets[name] else {
                    Engine.diagnostic("passcode operation=apply stage=write-verify file=\(name) result=mismatch")
                    throw ThemeError.failed("проверка записи не прошла для \(name)")
                }
                Engine.diagnostic("passcode operation=apply stage=write-verify file=\(name) bytes=\(targets[name]!.count) result=content-match")
            }

            manifest = BackupManifest(touchedNames: newNames.sorted(), originalNames: originalNames.sorted())
            let encoded = try JSONEncoder().encode(manifest)
            try encoded.write(to: manifestURL, options: .atomic)
        } catch {
            // Roll back only this operation to the exact pre-operation state and verify it.
            var rollbackFailures: [String] = []
            Engine.diagnostic("passcode operation=apply stage=rollback-start files=\(affectedNames.count)")
            for name in affectedNames {
                let target = cache.appendingPathComponent(name, isDirectory: false)
                do {
                    if let data = preOperation[name] {
                        try data.write(to: target, options: .atomic)
                        guard try Data(contentsOf: target) == data else {
                            throw ThemeError.failed("rollback content mismatch")
                        }
                    } else if fileManager.fileExists(atPath: target.path) {
                        try fileManager.removeItem(at: target)
                        var rollbackStat = stat()
                        guard lstat(target.path, &rollbackStat) != 0, errno == ENOENT else {
                            throw ThemeError.failed("rollback removal was not verified")
                        }
                    }
                } catch {
                    rollbackFailures.append(name)
                }
            }
            Engine.diagnostic("passcode operation=apply stage=rollback-finish result=\(rollbackFailures.isEmpty ? "verified" : "failed") failedFiles=\(rollbackFailures.count)")
            if rollbackFailures.isEmpty { throw error }
            throw ThemeError.failed("\(error.localizedDescription). Откат не подтверждён для: \(rollbackFailures.joined(separator: ", ")). Сохранённые оригиналы не удалялись.")
        }

        Engine.diagnostic("passcode operation=apply stage=verified path=\(cache.path) files=\(payload.files.count) result=all-content-match")
        return Report(variant: "TelephonyUI-\(payload.version)",
                      installedFiles: payload.files.count,
                      detail: "Доступ и запись проверены; оригиналы сохранены в NIME для восстановления.")
    }

    /// Clears only existing passcode-key cache files so TelephonyUI can regenerate stock assets.
    /// Unlike restoring NIME's backup, this also works after another app changed those files.
    func restoreAppleTheme() throws -> Report {
        if !Engine.connected { _ = Engine.connect() }

        var removedTotal = 0
        var sawCache = false
        var accessErrors: [String] = []
        var resetVersions: [String] = []
        for version in Self.supportedVersions {
            do {
                guard let removed = try clearPasscodeKeyCache(version: version) else { continue }
                sawCache = true
                if removed > 0 {
                    removedTotal += removed
                    resetVersions.append(version)
                    try? fileManager.removeItem(at: backupDirectory(for: version))
                }
            } catch ThemeError.accessDenied(let detail) {
                accessErrors.append("TelephonyUI-\(version): \(detail)")
            } catch ThemeError.noCompatibleCache {
                continue
            }
        }

        guard removedTotal > 0 else {
            if let error = accessErrors.first { throw ThemeError.accessDenied(error) }
            if sawCache { throw ThemeError.noKeyFiles }
            throw ThemeError.noCompatibleCache
        }
        let suffix = accessErrors.isEmpty ? "" : " Часть каталогов недоступна: " + accessErrors.joined(separator: "; ")
        return Report(variant: "Apple cache reset", installedFiles: removedTotal,
                      detail: "Удалены только существовавшие файлы клавиш в TelephonyUI-\(resetVersions.joined(separator: ", ")). После открытия клавиатуры iOS должна заново создать системные изображения.\(suffix)")
    }

    private func clearPasscodeKeyCache(version: String) throws -> Int? {
        let (cache, grant) = try accessibleCache(matching: version)
        defer { Engine.releaseGrant(handle: grant.handle) }

        var directoryStat = stat()
        guard lstat(cache.path, &directoryStat) == 0, (directoryStat.st_mode & S_IFMT) == S_IFDIR,
              fileManager.isWritableFile(atPath: cache.path) else {
            throw ThemeError.accessDenied("каталог TelephonyUI-\(version) не является доступной для записи директорией")
        }

        let keyNames = Engine.entries(at: cache.path).filter(Self.isSafeTargetName).sorted()
        guard !keyNames.isEmpty else { return 0 }
        var originals: [String: Data] = [:]
        for name in keyNames {
            let target = cache.appendingPathComponent(name, isDirectory: false)
            guard let data = try readRegularFileIfPresent(at: target) else {
                throw ThemeError.failed("клавиша \(name) исчезла до сброса; системные файлы не изменены")
            }
            originals[name] = data
        }

        do {
            for name in keyNames {
                let target = cache.appendingPathComponent(name, isDirectory: false)
                try fileManager.removeItem(at: target)
                var attributes = stat()
                guard lstat(target.path, &attributes) != 0, errno == ENOENT else {
                    throw ThemeError.failed("не удалось подтвердить удаление \(name)")
                }
            }
        } catch {
            for (name, data) in originals {
                try? data.write(to: cache.appendingPathComponent(name, isDirectory: false), options: .atomic)
            }
            throw error
        }
        return keyNames.count
    }

    func restoreOriginals() throws -> Report {
        if !Engine.connected { _ = Engine.connect() }
        var existingBackups: [(String, URL, BackupManifest)] = []
        for version in Self.supportedVersions {
            let root = backupDirectory(for: version)
            let manifestURL = root.appendingPathComponent("manifest.json")
            guard let data = try readRegularFileIfPresent(at: manifestURL) else { continue }
            guard let manifest = try? JSONDecoder().decode(BackupManifest.self, from: data),
                  Self.isValidManifest(manifest), !manifest.touchedNames.isEmpty else {
                throw ThemeError.failed("резервная копия для TelephonyUI-\(version) повреждена или небезопасна; восстановление остановлено")
            }
            existingBackups.append((version, root, manifest))
        }
        guard !existingBackups.isEmpty else { throw ThemeError.noBackup }

        for (version, backupRoot, manifest) in existingBackups {
            try restore(version: version, backupRoot: backupRoot, manifest: manifest)
        }

        return Report(variant: "TelephonyUI", installedFiles: existingBackups.reduce(0) { $0 + $1.2.touchedNames.count },
                      detail: "Сохранённые оригиналы восстановлены; созданные NIME файлы удалены.")
    }

    private func restore(version: String, backupRoot: URL, manifest: BackupManifest) throws {
        let (cache, grant) = try accessibleCache(matching: version)
        defer { Engine.releaseGrant(handle: grant.handle) }
        var directoryStat = stat()
        guard lstat(cache.path, &directoryStat) == 0, (directoryStat.st_mode & S_IFMT) == S_IFDIR,
              fileManager.isWritableFile(atPath: cache.path) else {
            throw ThemeError.accessDenied("каталог \(cache.lastPathComponent) не доступен для записи")
        }

        var before: [String: Data] = [:]
        var absentBefore = Set<String>()
        var originals: [String: Data] = [:]
        for name in manifest.touchedNames {
            let target = cache.appendingPathComponent(name, isDirectory: false)
            if let previous = try readRegularFileIfPresent(at: target) {
                before[name] = previous
            } else {
                absentBefore.insert(name)
            }
            if manifest.originalNames.contains(name) {
                let backupURL = backupRoot.appendingPathComponent(name, isDirectory: false)
                guard let original = try readRegularFileIfPresent(at: backupURL) else {
                    throw ThemeError.failed("не найдена оригинальная копия \(name); системные файлы не изменены")
                }
                originals[name] = original
            }
        }

        do {
            for name in manifest.touchedNames {
                let target = cache.appendingPathComponent(name, isDirectory: false)
                if let original = originals[name] {
                    try original.write(to: target, options: .atomic)
                    guard try Data(contentsOf: target) == original else {
                        throw ThemeError.failed("не удалось проверить восстановление \(name)")
                    }
                } else if before[name] != nil {
                    try fileManager.removeItem(at: target)
                }
            }
            try fileManager.removeItem(at: backupRoot)
        } catch {
            for name in manifest.touchedNames {
                let target = cache.appendingPathComponent(name, isDirectory: false)
                if let previous = before[name] {
                    try? previous.write(to: target, options: .atomic)
                } else if absentBefore.contains(name), fileManager.fileExists(atPath: target.path) {
                    try? fileManager.removeItem(at: target)
                }
            }
            throw error
        }
    }

    private func accessibleCache(matching version: String) throws -> (URL, GrantOutcome) {
        let root = URL(fileURLWithPath: "/private/var/mobile/Library/Caches", isDirectory: true)
        guard Self.supportedVersions.contains(version) else { throw ThemeError.noCompatibleCache }
        let candidate = root.appendingPathComponent("TelephonyUI-\(version)", isDirectory: true)
        let selected = PasscodeGrantStrategy(rawValue: UserDefaults.standard.string(forKey: "passcodeGrantStrategy") ?? "automatic") ?? .automatic
        Engine.diagnostic("passcode operation=access stage=route-selected route=\(selected.rawValue) path=\(candidate.path)")

        let grant: GrantOutcome
        let accessiblePath: String
        func pathFor(_ outcome: GrantOutcome, fallback: String) -> String {
            outcome.resolvedPath.isEmpty ? fallback : outcome.resolvedPath
        }
        func childPath(parentGrant: GrantOutcome) throws -> String {
            let resolvedParent = pathFor(parentGrant, fallback: root.path)
            let listing = Engine.inspectDirectory(at: resolvedParent)
            guard listing.listOK, listing.complete else {
                Engine.releaseGrant(handle: parentGrant.handle)
                throw ThemeError.accessDenied("LocalStorage/fid Caches parent: не удалось полностью прочитать каталог (listOK=\(listing.listOK), complete=\(listing.complete), errno \(listing.listErrno))")
            }
            guard listing.entries.contains(candidate.lastPathComponent) else {
                Engine.releaseGrant(handle: parentGrant.handle)
                throw ThemeError.noCompatibleCache
            }
            Engine.diagnostic("passcode operation=access stage=parent-verified path=\(resolvedParent) child=\(candidate.lastPathComponent) result=present")
            return URL(fileURLWithPath: resolvedParent, isDirectory: true)
                .appendingPathComponent(candidate.lastPathComponent, isDirectory: true).path
        }

        switch selected {
        case .libraryRoute:
            grant = Engine.grantLibraryRoute(path: candidate.path)
            accessiblePath = pathFor(grant, fallback: candidate.path)
        case .bookmark:
            grant = Engine.grant(path: candidate.path)
            accessiblePath = pathFor(grant, fallback: candidate.path)
        case .fidTarget:
            grant = Engine.grantByInode(path: candidate.path)
            accessiblePath = pathFor(grant, fallback: candidate.path)
        case .photos:
            // The C shim rejects Library/Caches before any carrier or provider call.
            grant = Engine.grantByPhotos(path: candidate.path)
            accessiblePath = pathFor(grant, fallback: candidate.path)
        case .fidParent:
            let parentGrant = Engine.grantByInode(path: root.path)
            guard parentGrant.ok else {
                Engine.releaseGrant(handle: parentGrant.handle)
                throw ThemeError.accessDenied("LocalStorage/fid Caches parent [\(parentGrant.stage)]: \(parentGrant.detail)")
            }
            grant = parentGrant
            accessiblePath = try childPath(parentGrant: parentGrant)
        case .automatic:
            // Follow the SwissKnife order first: Mobile Documents, then Library,
            // then the TelephonyUI cache. Older routes stay as a fallback.
            let routeGrant = Engine.grantLibraryRoute(path: candidate.path)
            if routeGrant.ok {
                grant = routeGrant
                accessiblePath = pathFor(routeGrant, fallback: candidate.path)
            } else {
                Engine.releaseGrant(handle: routeGrant.handle)
                let bookmarkGrant = Engine.grant(path: candidate.path)
                if bookmarkGrant.ok {
                    grant = bookmarkGrant
                    accessiblePath = pathFor(bookmarkGrant, fallback: candidate.path)
                } else {
                    Engine.releaseGrant(handle: bookmarkGrant.handle)
                    let inodeGrant = Engine.grantByInode(path: candidate.path)
                    if inodeGrant.ok {
                        grant = inodeGrant
                        accessiblePath = pathFor(inodeGrant, fallback: candidate.path)
                    } else {
                        Engine.releaseGrant(handle: inodeGrant.handle)
                        let parentGrant = Engine.grantByInode(path: root.path)
                        guard parentGrant.ok else {
                            Engine.releaseGrant(handle: parentGrant.handle)
                            throw ThemeError.accessDenied("Mobile Documents → Library [\(routeGrant.stage)]: \(routeGrant.detail); bookmark [\(bookmarkGrant.stage)]: \(bookmarkGrant.detail); LocalStorage/fid target [\(inodeGrant.stage)]: \(inodeGrant.detail); LocalStorage/fid Caches parent [\(parentGrant.stage)]: \(parentGrant.detail)")
                        }
                        grant = parentGrant
                        accessiblePath = try childPath(parentGrant: parentGrant)
                    }
                }
            }
        }
        guard grant.ok else {
            Engine.releaseGrant(handle: grant.handle)
            throw ThemeError.accessDenied("Способ «\(selected.title)» отказал на стадии \(grant.stage): \(grant.detail)")
        }
        // Target check: whichever route granted access, the path we are about to write to must
        // be exactly the TelephonyUI-<version> directory that was requested. A parent grant
        // resolves to Caches and is joined with the candidate name, so this also verifies the
        // resolved parent. A mismatch stops the install before any file is touched.
        guard Self.samePath(accessiblePath, candidate.path) else {
            Engine.releaseGrant(handle: grant.handle)
            throw ThemeError.accessDenied("система вернула путь \(accessiblePath), а не \(candidate.path); запись остановлена")
        }

        let target = Engine.inspectDirectory(at: accessiblePath)
        guard target.exists, target.isDirectory else {
            Engine.releaseGrant(handle: grant.handle)
            if target.statusErrno == ENOENT { throw ThemeError.noCompatibleCache }
            throw ThemeError.accessDenied("TelephonyUI-\(version): каталог не подтверждён (errno \(target.statusErrno))")
        }
        guard target.listOK, target.complete else {
            Engine.releaseGrant(handle: grant.handle)
            throw ThemeError.accessDenied("TelephonyUI-\(version): содержимое каталога не подтверждено (listOK=\(target.listOK), complete=\(target.complete), errno \(target.listErrno))")
        }
        guard target.writable else {
            Engine.releaseGrant(handle: grant.handle)
            throw ThemeError.accessDenied("TelephonyUI-\(version): каталог доступен для чтения, но право записи не подтверждено")
        }
        guard target.entryCount > 0 else {
            Engine.releaseGrant(handle: grant.handle)
            throw ThemeError.noCompatibleCache
        }
        Engine.diagnostic("passcode operation=access stage=target-verified route=\(selected.rawValue) path=\(accessiblePath) entries=\(target.entryCount) writable=true")
        return (URL(fileURLWithPath: accessiblePath, isDirectory: true), grant)
    }

    /// Compares two paths after standardizing them and dropping the `/private` prefix, so that
    /// `/var/mobile/...` and `/private/var/mobile/...` are treated as the same location.
    static func samePath(_ a: String, _ b: String) -> Bool {
        func normalized(_ path: String) -> String {
            var value = URL(fileURLWithPath: path).standardizedFileURL.path
            if value.hasPrefix("/private/") { value = String(value.dropFirst("/private".count)) }
            return value
        }
        return normalized(a) == normalized(b)
    }

    private func backupDirectory(for version: String) -> URL {
        let support = fileManager.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return support.appendingPathComponent("PasscodeThemeBackups/TelephonyUI-\(version)", isDirectory: true)
    }

    func loadPayload(archive: URL) throws -> ThemePayload {
        try ZipExtractor.validate(archive: archive, expectedExtension: "passthm")
        let tempRoot = fileManager.temporaryDirectory.appendingPathComponent("nime-passthm-\(UUID().uuidString)", isDirectory: true)
        defer { try? fileManager.removeItem(at: tempRoot) }
        let result = try ZipExtractor.extract(archive: archive, to: tempRoot, expectedExtension: "passthm")
        let archiveName = archive.lastPathComponent
        guard result.extractedCount > 0 else { throw ThemeError.invalidArchive("«\(archiveName)»: архив пуст") }

        var payloads: [String: [String: Data]] = [:]
        for relative in result.entryNames {
            let name = relative.replacingOccurrences(of: "\\", with: "/")
            if name.isEmpty || name.hasSuffix("/") || name.hasPrefix("__MACOSX/") { continue }
            guard let location = Self.archiveLocation(forRelativePath: name) else {
                throw ThemeError.invalidArchive("«\(archiveName)» → запись «\(name)»: ожидались только файлы TelephonyUI-8, -9 или -10 (в корне архива или в папке CustomPasscodeTheme/)")
            }
            let version = location.version
            let leaf = location.leaf
            if leaf == "_big" {
                let markerURL = tempRoot.appendingPathComponent(name)
                guard ((try? Data(contentsOf: markerURL)) ?? Data()).isEmpty else {
                    throw ThemeError.invalidArchive("«\(archiveName)» → запись «\(name)»: маркер _big должен быть пустым")
                }
                continue
            }
            guard let targetName = Self.targetFileName(forArchiveImage: leaf) else {
                throw ThemeError.invalidArchive("«\(archiveName)» → запись «\(name)»: недопустимое имя изображения")
            }
            let imageURL = tempRoot.appendingPathComponent(name)
            let image = try Data(contentsOf: imageURL, options: .mappedIfSafe)
            try validatePNG(image, fileName: name, archiveName: archiveName)
            if payloads[version]?.keys.contains(where: { $0.caseInsensitiveCompare(targetName) == .orderedSame }) == true {
                throw ThemeError.invalidArchive("«\(archiveName)» → запись «\(name)»: архив повторяет целевое имя клавиши \(targetName)")
            }
            payloads[version, default: [:]][targetName] = image
        }

        let viable = payloads.filter { !$0.value.isEmpty }.sorted { $0.key > $1.key }
        guard viable.count == 1, let (version, files) = viable.first else {
            throw ThemeError.invalidArchive(viable.isEmpty ? "«\(archiveName)»: не найдено поддерживаемых PNG" : "«\(archiveName)»: архив должен содержать одну версию TelephonyUI")
        }
        return ThemePayload(version: version, files: files)
    }

    private func readRegularFileIfPresent(at url: URL) throws -> Data? {
        var attributes = stat()
        if lstat(url.path, &attributes) == 0 {
            guard (attributes.st_mode & S_IFMT) == S_IFREG else {
                throw ThemeError.failed("отказ: \(url.lastPathComponent) не является обычным файлом")
            }
            return try Data(contentsOf: url, options: .mappedIfSafe)
        }
        guard errno == ENOENT else {
            throw ThemeError.failed("не удалось проверить \(url.lastPathComponent) (errno \(errno))")
        }
        return nil
    }

    private func validatePNG(_ data: Data, fileName: String, archiveName: String) throws {
        let prefix = "«\(archiveName)» → запись «\(fileName)»"
        let signature: [UInt8] = [137, 80, 78, 71, 13, 10, 26, 10]
        guard data.count >= 24, data.count <= maxPNGBytes,
              Array(data.prefix(8)) == signature,
              String(data: data[12..<16], encoding: .ascii) == "IHDR" else {
            throw ThemeError.invalidArchive("\(prefix): не является допустимым PNG или превышает лимит")
        }
        let width = data[16..<20].reduce(UInt32(0)) { ($0 << 8) | UInt32($1) }
        let height = data[20..<24].reduce(UInt32(0)) { ($0 << 8) | UInt32($1) }
        guard width > 0, height > 0, width <= maxDimension, height <= maxDimension else {
            throw ThemeError.invalidArchive("\(prefix): размер PNG выходит за безопасный диапазон")
        }
        guard UIImage(data: data) != nil else { throw ThemeError.invalidArchive("\(prefix): PNG повреждён") }
    }

    private static func isValidManifest(_ manifest: BackupManifest) -> Bool {
        let touched = Set(manifest.touchedNames)
        let originals = Set(manifest.originalNames)
        return touched.count == manifest.touchedNames.count
            && originals.count == manifest.originalNames.count
            && originals.isSubset(of: touched)
            && manifest.touchedNames.allSatisfy(isSafeTargetName)
            && manifest.originalNames.allSatisfy(isSafeTargetName)
    }

    private static let archiveDirectoryVersions = [
        "TelephonyUI-10": "10",
        "TelephonyUI-9": "9",
        "TelephonyUI-8": "8"
    ]

    /// Resolves a supported archive entry path to its TelephonyUI version and image file name.
    /// Both real layouts are accepted: `TelephonyUI-N/<file>` and
    /// `CustomPasscodeTheme/TelephonyUI-N/<file>`. Everything else returns nil.
    static func archiveLocation(forRelativePath relative: String) -> (version: String, leaf: String)? {
        let components = relative.split(separator: "/", omittingEmptySubsequences: false).map(String.init)
        let directory: String
        let leaf: String
        if components.count == 2 {
            directory = components[0]
            leaf = components[1]
        } else if components.count == 3, components[0] == "CustomPasscodeTheme" {
            directory = components[1]
            leaf = components[2]
        } else {
            return nil
        }
        guard let version = archiveDirectoryVersions[directory] else { return nil }
        return (version, leaf)
    }

    // Unicode letters, digits and combining marks (for example Cyrillic), plus spaces and a few
    // safe ASCII symbols. Slashes, extra dots and emoji are rejected.
    private static let imageBasePattern = #"[\p{L}\p{N}\p{M} _+()-]+"#

    static func targetFileName(forArchiveImage name: String) -> String? {
        guard name.lowercased().hasSuffix(".png"),
              !name.lowercased().hasPrefix("passcodekey-"),
              !name.contains("/"), !name.contains("\\"), !name.contains(".."),
              name.range(of: "^\(imageBasePattern)\\.png$", options: .regularExpression) != nil else { return nil }
        let target = "PasscodeKey-\(name)"
        return isSafeTargetName(target) ? target : nil
    }

    static func isPasscodeKeyCacheFile(_ name: String) -> Bool {
        name.range(of: "^PasscodeKey-\(imageBasePattern)\\.png$", options: .regularExpression) != nil
    }

    private static func isSafeTargetName(_ name: String) -> Bool {
        isPasscodeKeyCacheFile(name)
    }
}
