// Ported from Facet StatusBarStore.swift (hotd0g store part), adapted to Nime Engine.

import Foundation

final class FacetStatusBarStore {
    static let shared = FacetStatusBarStore()

    private let fm = FileManager.default
    private let springBoardDir = "/private/var/mobile/Library/SpringBoard"
    private let file = "/private/var/mobile/Library/SpringBoard/statusBarOverrides"
    private let archiveFile = FacetStatusBarArchive.path

    /// iOS 27+ reads StatusBarOverrides.archive instead of the classic struct.
    var usesArchive: Bool {
        ProcessInfo.processInfo.isOperatingSystemAtLeast(
            OperatingSystemVersion(majorVersion: 27, minorVersion: 0, patchVersion: 0))
    }
    let accessMethod = "hotd0g grant"

    private let inPlaceDir = "/private/var/mobile/Library/SpringBoard/.facet-statusbar"
    private var inPlaceBackupPath: String { inPlaceDir + "/statusBarOverrides.orig" }
    private var inPlaceArchiveBackupPath: String { inPlaceDir + "/StatusBarOverrides.archive.orig" }
    fileprivate var inPlaceConfigPath: String { inPlaceDir + "/statusBar-config.json" }

    // MARK: - Low level file helpers

    private func exists(_ path: String) -> Bool {
        fm.fileExists(atPath: path)
    }

    private func readOptional(_ path: String) throws -> Data? {
        try TweakSystemFile.readOptional(atPath: path)
    }

    private func write(_ data: Data, to path: String) throws {
        try TweakSystemFile.writeVerified(data, toPath: path)
    }

    private func remove(_ path: String) throws {
        try TweakSystemFile.removeIfExists(atPath: path)
    }

    private func ensureDir(_ path: String) throws {
        if !fm.fileExists(atPath: path) {
            try fm.createDirectory(atPath: path, withIntermediateDirectories: true)
        }
    }

    func modificationDate(_ path: String) -> Date? {
        (try? fm.attributesOfItem(atPath: path)[.modificationDate]) as? Date
    }

    // MARK: - hotd0g access

    private func acquire(path: String, handles: inout [Int64]) -> (ok: Bool, detail: String) {
        let direct = Engine.grant(path: path)
        if direct.ok {
            if direct.handle >= 0 { handles.append(direct.handle) }
            return (true, direct.detail)
        }
        if direct.handle >= 0 { Engine.releaseGrant(handle: direct.handle) }
        let inode = Engine.grantByInode(path: path)
        if inode.ok {
            if inode.handle >= 0 { handles.append(inode.handle) }
            return (true, inode.detail)
        }
        if inode.handle >= 0 { Engine.releaseGrant(handle: inode.handle) }
        return (false, "bookmark: \(direct.detail); inode: \(inode.detail)")
    }

    private func withAccess<T>(_ body: () throws -> T) throws -> T {
        if !Engine.connected { _ = Engine.connect() }
        var handles: [Int64] = []
        defer {
            for handle in handles where handle >= 0 {
                Engine.releaseGrant(handle: handle)
            }
        }
        let candidates = [springBoardDir, usesArchive ? archiveFile : file, "/private/var/mobile/Library"]
        var details: [String] = []
        var granted = false
        for candidate in candidates {
            let outcome = acquire(path: candidate, handles: &handles)
            if outcome.ok {
                granted = true
                break
            }
            details.append("\(candidate): \(outcome.detail)")
        }
        guard granted else {
            throw FacetStatusBarStoreError.access(details.joined(separator: " | "))
        }
        return try body()
    }

    // MARK: - Public API

    var hasBackup: Bool {
        let bakPath = usesArchive ? inPlaceArchiveBackupPath : inPlaceBackupPath
        let livePath = usesArchive ? archiveFile : file
        return exists(bakPath) || exists(livePath)
    }

    var backupDate: Date? {
        let bakPath = usesArchive ? inPlaceArchiveBackupPath : inPlaceBackupPath
        let livePath = usesArchive ? archiveFile : file
        return modificationDate(bakPath) ?? modificationDate(livePath)
    }

    func loadSavedConfig() -> FacetStatusBarConfig? {
        guard let data = try? withAccess({ try readOptional(inPlaceConfigPath) }) else { return nil }
        guard let data, let saved = try? JSONDecoder().decode(FacetStatusBarConfig.self, from: data) else { return nil }
        return saved
    }

    func saveConfig(_ config: FacetStatusBarConfig) {
        _ = try? withAccess {
            try ensureDir(inPlaceDir)
            if let data = try? JSONEncoder().encode(config) {
                try write(data, to: inPlaceConfigPath)
            }
        }
    }

    func removeSavedConfig() {
        _ = try? withAccess {
            try remove(inPlaceConfigPath)
        }
    }

    private func backupOriginalIfNeeded(_ log: (String) -> Void) throws {
        try ensureDir(inPlaceDir)
        if !exists(inPlaceBackupPath) {
            if let data = try readOptional(file) {
                try write(data, to: inPlaceBackupPath)
                log(L("сохранён оригинал statusBarOverrides (\(data.count) Б)", "backed up original statusBarOverrides (\(data.count)B)"))
            } else {
                try write(Data(), to: inPlaceBackupPath)
                log(L("оригинала statusBarOverrides нет; записан пустой бэкап", "no original statusBarOverrides; recorded empty backup"))
            }
        }
        if !exists(inPlaceArchiveBackupPath) {
            if let data = try readOptional(archiveFile) {
                try write(data, to: inPlaceArchiveBackupPath)
                log(L("сохранён оригинал StatusBarOverrides.archive (\(data.count) Б)", "backed up original StatusBarOverrides.archive (\(data.count)B)"))
            } else {
                try write(Data(), to: inPlaceArchiveBackupPath)
                log(L("оригинала StatusBarOverrides.archive нет; записан пустой бэкап", "no original StatusBarOverrides.archive; recorded empty backup"))
            }
        }
    }

    func apply(_ config: FacetStatusBarConfig, log: (String) -> Void) throws {
        try withAccess {
            try backupOriginalIfNeeded(log)

            if usesArchive {
                guard config.hasAnyArchiveOverride else {
                    throw FacetStatusBarStoreError.io(L("Включи хотя бы одно изменение статус-бара перед применением.", "Enable at least one status bar override before applying."))
                }
                guard let data = FacetStatusBarArchive.data(from: config) else {
                    throw FacetStatusBarStoreError.io(L("не удалось собрать StatusBarOverrides.archive", "could not build StatusBarOverrides.archive"))
                }
                try write(data, to: archiveFile)
                if let readback = try readOptional(archiveFile), readback == data {
                    log(L("путь: StatusBarOverrides.archive (iOS 27+); записано и проверено \(data.count) Б", "route: StatusBarOverrides.archive (iOS 27+); wrote + verified \(data.count)B"))
                } else {
                    throw FacetStatusBarStoreError.io(L("проверка не прошла: StatusBarOverrides.archive", "verification failed: StatusBarOverrides.archive"))
                }
                return
            }

            let data = FacetStatusBarOverrideData(config.toNative())
            try write(data, to: file)
            if let readback = try readOptional(file), readback == data {
                log(L("путь: классический statusBarOverrides; записано и проверено \(data.count) Б", "route: classic statusBarOverrides; wrote + verified \(data.count)B"))
            } else {
                throw FacetStatusBarStoreError.io(L("проверка не прошла: statusBarOverrides", "verification failed: statusBarOverrides"))
            }
        }
    }

    func restore(log: (String) -> Void) throws {
        try withAccess {
            try remove(file)
            log(L("удалён statusBarOverrides", "removed statusBarOverrides"))
            try remove(archiveFile)
            log(L("удалён StatusBarOverrides.archive (нужна перезагрузка, не respring)", "removed StatusBarOverrides.archive (reboot required; do not respring)"))

            let activePath = usesArchive ? archiveFile : file
            if try readOptional(activePath) != nil {
                let name = usesArchive ? "StatusBarOverrides.archive" : "statusBarOverrides"
                throw FacetStatusBarStoreError.io(L("проверка не прошла: ", "verification failed: ") + name)
            }
            try? remove(inPlaceBackupPath)
            try? remove(inPlaceArchiveBackupPath)
        }
    }

    /// Undo the active archive when the user turns off the last hidden icon.
    func restoreIconArchive(log: (String) -> Void) throws {
        try withAccess {
            try remove(archiveFile)
            guard try readOptional(archiveFile) == nil else {
                throw FacetStatusBarStoreError.io(L("проверка не прошла: StatusBarOverrides.archive", "verification failed: StatusBarOverrides.archive"))
            }
            try? remove(inPlaceArchiveBackupPath)
            log(L("StatusBarOverrides.archive удалён и проверен (нужна перезагрузка)", "removed and verified StatusBarOverrides.archive (reboot required)"))
        }
    }

    func diagnostics() -> String {
        var lines: [String] = []
        lines.append("access: " + accessMethod + " (Engine.grant / grantByInode)")
        let connect = Engine.connected ? true : Engine.connect().ok
        lines.append("connect: " + (connect ? "ok" : "failed"))
        lines.append("route: \(usesArchive ? "StatusBarOverrides.archive (iOS 27+)" : "classic struct")")
        lines.append("path: \(usesArchive ? archiveFile : file)")
        do {
            let text = try withAccess { () -> String in
                var out: [String] = []
                let current = try readOptional(file)
                out.append("statusBarOverrides: \(current.map { "\($0.count)B" } ?? "absent") (struct \(FacetStatusBarOverrideDataSize())B)")
                let archive = try readOptional(archiveFile)
                if let archive {
                    let summary: String
                    if let names = FacetStatusBarArchive.carrierNames(from: archive) {
                        summary = "carrier=\(names.primary ?? "-")/\(names.secondary ?? "-")"
                    } else {
                        summary = "carrier decode failed"
                    }
                    out.append("StatusBarOverrides.archive: \(archive.count)B \(summary)")
                } else {
                    out.append("StatusBarOverrides.archive: absent")
                }
                return out.joined(separator: "\n")
            }
            lines.append(text)
        } catch {
            lines.append("diagnostics failed: \(error.localizedDescription)")
        }
        lines.append("backup: \(hasBackup)")
        return lines.joined(separator: "\n")
    }
}
