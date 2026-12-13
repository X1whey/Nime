import Foundation

/// Applies only validated keypad artwork to existing TelephonyUI cache directories.
/// It never writes code-passcode settings and keeps a per-file backup for safe revert.
final class PasscodeThemeInstaller {
    struct Report {
        let filesWritten: Int
        let directories: [String]
        let backupRoot: URL
    }

    struct RevertReport {
        let filesRestored: Int
        let directoriesRestored: [String]
        let directoriesStillPending: [String]
    }

    enum InstallError: LocalizedError {
        case noReachableDirectory
        case noBackup
        case revertFailed
        case unsafeDestination(String)
        case invalidBackup(String)
        case writeFailed(String)

        var errorDescription: String? {
            switch self {
            case .noReachableDirectory:
                return "Не удалось получить безопасный доступ к системному кэшу клавиатуры код-пароля. Hotd0g не выдал приложению доступ на этом устройстве; установка темы не выполнена."
            case .noBackup:
                return "Резервная копия клавиатуры не найдена — откатывать нечего."
            case .revertFailed:
                return "Не удалось получить доступ ко всем каталогам для отката. Копии сохранены, повтори попытку на этом устройстве."
            case .unsafeDestination(let name):
                return "Отказ от записи: неожиданный тип файла назначения «\(name)»."
            case .invalidBackup(let name):
                return "Резервная копия для «\(name)» повреждена; исходные файлы оставлены без изменений."
            case .writeFailed(let detail):
                return "Не удалось применить клавиши код-пароля: \(detail)"
            }
        }
    }

    private struct Manifest: Codable {
        var originalFiles: [String] = []
        var createdFiles: [String] = []
    }

    private let fileManager = FileManager.default
    private let log: (String) -> Void
    private let cacheRoot = "/private/var/mobile/Library/Caches"
    private let candidateDirectories = (8...12).map { "TelephonyUI-\($0)" }
    private var documents: URL {
        fileManager.urls(for: .documentDirectory, in: .userDomainMask)[0]
    }
    private var backupRoot: URL { documents.appendingPathComponent("PasscodeThemeBackup", isDirectory: true) }

    init(log: @escaping (String) -> Void) {
        self.log = log
    }

    var hasBackup: Bool {
        guard let entries = try? fileManager.contentsOfDirectory(at: backupRoot, includingPropertiesForKeys: nil) else { return false }
        return entries.contains { fileManager.fileExists(atPath: manifestURL(for: $0.lastPathComponent).path) }
    }

    func apply(archive: URL) throws -> Report {
        let work = fileManager.temporaryDirectory.appendingPathComponent("passthm-\(UUID().uuidString)", isDirectory: true)
        defer { try? fileManager.removeItem(at: work) }
        let assets = try PasscodeThemePackage.read(archive: archive, to: work)
        guard !assets.isEmpty else { throw PasscodeThemePackage.PackageError.noKeycaps }

        try fileManager.createDirectory(at: backupRoot, withIntermediateDirectories: true)
        var writtenDirectories: [String] = []
        var writtenCount = 0
        var accessFailures: [String] = []

        for name in candidateDirectories {
            do {
                let didWrite = try withAccess(to: name) { root in
                    let count = try apply(assets: assets, in: root, directoryName: name)
                    writtenCount += count
                    writtenDirectories.append(name)
                }
                if !didWrite { accessFailures.append(name) }
            } catch {
                log("passthm \(name): \(error.localizedDescription)")
                accessFailures.append(name)
            }
        }

        guard !writtenDirectories.isEmpty else {
            throw InstallError.noReachableDirectory
        }
        log("passthm: записано \(writtenCount) клавиш в \(writtenDirectories.joined(separator: ", ")); резервная копия: \(backupRoot.path)")
        if !accessFailures.isEmpty {
            log("passthm: недоступные каталоги пропущены: \(accessFailures.joined(separator: ", "))")
        }
        return Report(filesWritten: writtenCount, directories: writtenDirectories, backupRoot: backupRoot)
    }

    func revert() throws -> RevertReport {
        guard hasBackup else { throw InstallError.noBackup }
        let directories = (try? fileManager.contentsOfDirectory(at: backupRoot, includingPropertiesForKeys: nil)) ?? []
        let pending = directories.filter { fileManager.fileExists(atPath: manifestURL(for: $0.lastPathComponent).path) }
        var restoredDirectories: [String] = []
        var restoredFiles = 0

        for directory in directories {
            let name = directory.lastPathComponent
            guard fileManager.fileExists(atPath: manifestURL(for: name).path) else { continue }
            do {
                let manifest = try loadManifest(for: name)
                let restored = try withAccess(to: name) { root in
                    try restore(directory: name, in: root)
                }
                if restored {
                    restoredDirectories.append(name)
                    restoredFiles += manifest.originalFiles.count
                    try? fileManager.removeItem(at: directory)
                }
            } catch {
                log("passthm откат \(name): \(error.localizedDescription)")
            }
        }

        guard !restoredDirectories.isEmpty else { throw InstallError.revertFailed }
        let stillPending = pending.map(\.lastPathComponent).filter { !restoredDirectories.contains($0) }
        if stillPending.isEmpty {
            log("passthm: исходная клавиатура восстановлена в \(restoredDirectories.joined(separator: ", "))")
        } else {
            log("passthm: частичный откат; ожидают доступа \(stillPending.joined(separator: ", "))")
        }
        return RevertReport(filesRestored: restoredFiles,
                            directoriesRestored: restoredDirectories,
                            directoriesStillPending: stillPending)
    }

    private func apply(assets: [PasscodeThemePackage.Asset], in root: String, directoryName: String) throws -> Int {
        let directoryURL = URL(fileURLWithPath: root, isDirectory: true)
        let manifestFile = manifestURL(for: directoryName)
        let oldManifestData: Data?
        if fileManager.fileExists(atPath: manifestFile.path) {
            oldManifestData = try Data(contentsOf: manifestFile)
        } else {
            oldManifestData = nil
        }
        let oldManifest: Manifest?
        if let oldManifestData {
            do { oldManifest = try PropertyListDecoder().decode(Manifest.self, from: oldManifestData) }
            catch { throw InstallError.invalidBackup(directoryName) }
        } else {
            oldManifest = nil
        }

        var originalNames = Set(oldManifest?.originalFiles ?? [])
        let priorCreatedNames = Set(oldManifest?.createdFiles ?? [])
        let incomingNames = Set(assets.map(\.name))
        let staleManagedNames = originalNames.union(priorCreatedNames).subtracting(incomingNames)
        var createdNames = priorCreatedNames.intersection(incomingNames)
        var snapshots: [String: Data] = [:]
        var absentBeforeWrite = Set<String>()
        var originalsToRestore: [String: Data] = [:]
        let fm = fileManager

        func snapshot(_ name: String) throws {
            let destination = directoryURL.appendingPathComponent(name)
            var isDirectory: ObjCBool = false
            guard fm.fileExists(atPath: destination.path, isDirectory: &isDirectory) else {
                absentBeforeWrite.insert(name)
                return
            }
            let values = try destination.resourceValues(forKeys: [.isSymbolicLinkKey, .isRegularFileKey])
            guard values.isSymbolicLink != true, values.isRegularFile == true, !isDirectory.boolValue else {
                throw InstallError.unsafeDestination(name)
            }
            snapshots[name] = try Data(contentsOf: destination, options: .mappedIfSafe)
        }

        for asset in assets {
            try snapshot(asset.name)
            if snapshots[asset.name] != nil,
               !originalNames.contains(asset.name),
               !priorCreatedNames.contains(asset.name) {
                try storeOriginal(snapshots[asset.name]!, named: asset.name, directoryName: directoryName)
                originalNames.insert(asset.name)
            } else if absentBeforeWrite.contains(asset.name), !originalNames.contains(asset.name) {
                createdNames.insert(asset.name)
            }
        }

        for name in staleManagedNames {
            try snapshot(name)
            if originalNames.contains(name) {
                let backup = originalsURL(for: directoryName).appendingPathComponent(name)
                guard fm.fileExists(atPath: backup.path) else { throw InstallError.invalidBackup(name) }
                originalsToRestore[name] = try Data(contentsOf: backup, options: .mappedIfSafe)
            }
        }

        try saveManifest(Manifest(originalFiles: originalNames.sorted(), createdFiles: createdNames.sorted()), for: directoryName)

        do {
            // Remove artwork from the previously applied theme that is absent in the new package.
            for name in staleManagedNames {
                let destination = directoryURL.appendingPathComponent(name)
                if let original = originalsToRestore[name] {
                    try original.write(to: destination, options: .atomic)
                } else if fm.fileExists(atPath: destination.path) {
                    try fm.removeItem(at: destination)
                }
            }

            for asset in assets {
                let destination = directoryURL.appendingPathComponent(asset.name)
                try asset.data.write(to: destination, options: .atomic)
                let written = try Data(contentsOf: destination, options: .mappedIfSafe)
                guard written == asset.data else { throw InstallError.writeFailed("контрольное чтение не совпало для \(asset.name)") }
            }
        } catch {
            // Return the directory and manifest to exactly the state before this apply attempt.
            for (name, data) in snapshots {
                try? data.write(to: directoryURL.appendingPathComponent(name), options: .atomic)
            }
            for name in absentBeforeWrite {
                try? fm.removeItem(at: directoryURL.appendingPathComponent(name))
            }
            if let oldManifestData {
                try? oldManifestData.write(to: manifestFile, options: .atomic)
            } else {
                try? fm.removeItem(at: manifestFile)
            }
            throw error
        }

        return assets.count
    }

    private func restore(directory name: String, in root: String) throws {
        let manifest = try loadManifest(for: name)
        let rootURL = URL(fileURLWithPath: root, isDirectory: true)
        var restoreData: [String: Data] = [:]
        var snapshots: [String: Data] = [:]
        var absentBeforeRestore = Set<String>()

        for file in manifest.originalFiles {
            let backup = originalsURL(for: name).appendingPathComponent(file)
            guard fileManager.fileExists(atPath: backup.path) else { throw InstallError.invalidBackup(file) }
            restoreData[file] = try Data(contentsOf: backup, options: .mappedIfSafe)
        }

        for file in Set(manifest.originalFiles).union(manifest.createdFiles) {
            let target = rootURL.appendingPathComponent(file)
            var isDirectory: ObjCBool = false
            guard fileManager.fileExists(atPath: target.path, isDirectory: &isDirectory) else {
                absentBeforeRestore.insert(file)
                continue
            }
            let values = try target.resourceValues(forKeys: [.isSymbolicLinkKey, .isRegularFileKey])
            guard values.isSymbolicLink != true, values.isRegularFile == true, !isDirectory.boolValue else {
                throw InstallError.unsafeDestination(file)
            }
            snapshots[file] = try Data(contentsOf: target, options: .mappedIfSafe)
        }

        do {
            for file in manifest.createdFiles {
                let target = rootURL.appendingPathComponent(file)
                if fileManager.fileExists(atPath: target.path) { try fileManager.removeItem(at: target) }
            }
            for (file, data) in restoreData {
                try data.write(to: rootURL.appendingPathComponent(file), options: .atomic)
            }
        } catch {
            for (file, data) in snapshots {
                try? data.write(to: rootURL.appendingPathComponent(file), options: .atomic)
            }
            for file in absentBeforeRestore {
                try? fileManager.removeItem(at: rootURL.appendingPathComponent(file))
            }
            throw error
        }
    }

    private func withAccess(to directoryName: String, perform: (String) throws -> Void) throws -> Bool {
        let target = cacheRoot + "/" + directoryName
        let direct = Engine.grant(path: target)
        if direct.ok {
            defer { Engine.releaseGrant(handle: direct.handle) }
            if isWritableDirectory(direct.resolvedPath) {
                try perform(direct.resolvedPath)
                return true
            }
        }

        // A hidden TelephonyUI folder may have no discoverable inode of its own.
        // Try granting a known parent via LocalStorage/fid, then use the existing child
        // only after an actual write-probe succeeds. This needs no App Group entitlement.
        let parentAttempts = [
            (target, ""),
            (cacheRoot, "/\(directoryName)"),
            ("/private/var/mobile/Library", "/Caches/\(directoryName)")
        ]
        for (grantPath, suffix) in parentAttempts {
            let byInode = Engine.grantByInode(path: grantPath)
            guard byInode.ok else {
                if !byInode.detail.isEmpty {
                    log("passthm \(directoryName): LocalStorage/inode \(grantPath): \(byInode.detail)")
                }
                continue
            }
            let resolvedRoot = byInode.resolvedPath.isEmpty ? grantPath : byInode.resolvedPath
            let resolvedTarget = resolvedRoot + suffix
            log("passthm \(directoryName): LocalStorage/inode grant для \(grantPath)")
            if isWritableDirectory(resolvedTarget) {
                try perform(resolvedTarget)
                return true
            }
            log("passthm \(directoryName): inode grant выдан, но \(resolvedTarget) не прошёл проверку записи")
        }

        let kamui = Engine.kamuiGrant(path: target)
        guard kamui.ok else {
            log("passthm \(directoryName): KAMUI grant отказал: \(kamui.detail)")
            return false
        }
        defer { Engine.endKamuiGrant(handle: kamui.handle) }
        guard isWritableDirectory(kamui.resolvedPath) else { return false }
        try perform(kamui.resolvedPath)
        return true
    }

    private func isWritableDirectory(_ path: String) -> Bool {
        var isDirectory: ObjCBool = false
        guard fileManager.fileExists(atPath: path, isDirectory: &isDirectory), isDirectory.boolValue else { return false }
        let probe = URL(fileURLWithPath: path, isDirectory: true).appendingPathComponent(".aether-passcode-probe-\(UUID().uuidString)")
        guard fileManager.createFile(atPath: probe.path, contents: Data([0x41])) else { return false }
        try? fileManager.removeItem(at: probe)
        return true
    }

    private func manifestURL(for directoryName: String) -> URL {
        backupRoot.appendingPathComponent(directoryName, isDirectory: true).appendingPathComponent("Manifest.plist")
    }

    private func originalsURL(for directoryName: String) -> URL {
        backupRoot.appendingPathComponent(directoryName, isDirectory: true).appendingPathComponent("Originals", isDirectory: true)
    }

    private func loadManifest(for directoryName: String) throws -> Manifest {
        let url = manifestURL(for: directoryName)
        let data = try Data(contentsOf: url)
        do { return try PropertyListDecoder().decode(Manifest.self, from: data) }
        catch { throw InstallError.invalidBackup(directoryName) }
    }

    private func saveManifest(_ manifest: Manifest, for directoryName: String) throws {
        let directory = backupRoot.appendingPathComponent(directoryName, isDirectory: true)
        try fileManager.createDirectory(at: directory, withIntermediateDirectories: true)
        let data = try PropertyListEncoder().encode(manifest)
        try data.write(to: manifestURL(for: directoryName), options: .atomic)
    }

    private func storeOriginal(_ data: Data, named file: String, directoryName: String) throws {
        let directory = originalsURL(for: directoryName)
        try fileManager.createDirectory(at: directory, withIntermediateDirectories: true)
        let destination = directory.appendingPathComponent(file)
        guard !fileManager.fileExists(atPath: destination.path) else { return }
        try data.write(to: destination, options: .atomic)
    }
}
