import Foundation
import Darwin

enum TweakFileError: LocalizedError {
    case notRegularFile(String)
    case io(String, Int32)
    case verifyFailed(String)

    var errorDescription: String? {
        switch self {
        case .notRegularFile(let path):
            return "Путь не является обычным файлом: \(path)"
        case .io(let path, let code):
            return "Не удалось записать «\(path)»: \(String(cString: strerror(code))) (код \(code))"
        case .verifyFailed(let path):
            return "Проверка чтением после записи не прошла: \(path)"
        }
    }
}

/// Low-level file operations for system paths that were already opened with a Hotd0g grant.
/// Writes happen in place (no temp file + rename) so the granted sandbox extension covers them.
enum TweakSystemFile {
    static func fileType(atPath path: String) throws -> mode_t? {
        var info = stat()
        if lstat(path, &info) == 0 {
            return info.st_mode & S_IFMT
        }
        if errno == ENOENT { return nil }
        throw TweakFileError.io(path, errno)
    }

    static func readOptional(atPath path: String) throws -> Data? {
        guard let type = try fileType(atPath: path) else { return nil }
        guard type == S_IFREG else { throw TweakFileError.notRegularFile(path) }
        do {
            return try Data(contentsOf: URL(fileURLWithPath: path), options: .mappedIfSafe)
        } catch {
            throw TweakFileError.io(path, Int32((error as NSError).code))
        }
    }

    static func writeVerified(_ data: Data, toPath path: String) throws {
        if let type = try fileType(atPath: path) {
            guard type == S_IFREG else { throw TweakFileError.notRegularFile(path) }
        }
        var fd = open(path, O_WRONLY | O_TRUNC)
        if fd < 0, (errno == EACCES || errno == EPERM) {
            // File may be read-only even after a Hotd0g grant; try to relax mode.
            _ = chmod(path, 0o644)
            fd = open(path, O_WRONLY | O_TRUNC)
        }
        if fd < 0, errno == ENOENT {
            fd = open(path, O_CREAT | O_WRONLY | O_TRUNC, 0o644)
        }
        guard fd >= 0 else {
            throw TweakFileError.io(path, errno)
        }
        defer { close(fd) }

        var writeError: Int32 = 0
        let ok = data.withUnsafeBytes { raw -> Bool in
            guard let base = raw.baseAddress else { return true }
            var remaining = raw.count
            var pointer = base
            while remaining > 0 {
                let written = Darwin.write(fd, pointer, remaining)
                if written > 0 {
                    remaining -= written
                    pointer = pointer.advanced(by: written)
                } else if written < 0, errno == EINTR {
                    continue
                } else {
                    writeError = errno
                    return false
                }
            }
            return true
        }
        guard ok, fsync(fd) == 0 else {
            throw TweakFileError.io(path, writeError == 0 ? errno : writeError)
        }
        guard let readBack = try readOptional(atPath: path), readBack == data else {
            throw TweakFileError.verifyFailed(path)
        }
        // Ensure SpringBoard-readable ownership and permissions for system override files.
        chmod(path, 0o644)
        if let passwd = getpwnam("mobile") {
            chown(path, passwd.pointee.pw_uid, passwd.pointee.pw_gid)
        }
    }

    static func removeIfExists(atPath path: String) throws {
        if unlink(path) != 0 {
            if errno == ENOENT { return }
            throw TweakFileError.io(path, errno)
        }
        var info = stat()
        guard lstat(path, &info) != 0, errno == ENOENT else {
            throw TweakFileError.verifyFailed(path)
        }
    }
}

enum TweakBackupError: LocalizedError {
    case invalidIdentifier(String)
    case corruptManifest(String)
    case missingBackup(String)
    case missingBackupFile(String)
    case restoreNotAllowed(String)
    case io(String)

    var errorDescription: String? {
        switch self {
        case .invalidIdentifier(let value):
            return "Некорректный идентификатор резервной копии: \(value)"
        case .corruptManifest(let path):
            return "Резервная копия повреждена: \(path)"
        case .missingBackup(let item):
            return "Для «\(item)» нет сохранённой резервной копии в NIME."
        case .missingBackupFile(let name):
            return "В резервной копии не хватает файла: \(name)"
        case .restoreNotAllowed(let path):
            return "Путь вне разрешённой папки карты: \(path)"
        case .io(let message):
            return message
        }
    }
}

/// Stores byte-identical originals in NIME's own Application Support directory before the first change.
/// A second change never overwrites the saved original. Revert writes originals back and verifies them.
final class TweakBackupStore {
    struct Entry: Codable, Equatable {
        let targetPath: String
        let originalFile: String?
        let existed: Bool
    }

    struct Manifest: Codable {
        let tweakID: String
        let itemID: String
        let createdAt: Date
        var entries: [Entry]
    }

    let rootURL: URL
    private let fileManager: FileManager

    static var defaultRootURL: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("NIMETweakBackups", isDirectory: true)
    }

    init(rootURL: URL? = nil, fileManager: FileManager = .default) {
        self.rootURL = rootURL ?? Self.defaultRootURL
        self.fileManager = fileManager
    }

    /// Safe, reversible directory name for any card/item identifier.
    static func itemDirectoryName(for itemID: String) -> String {
        itemID.utf8.map { String(format: "%02x", $0) }.joined()
    }

    static func isSafeTweakID(_ value: String) -> Bool {
        guard !value.isEmpty, value.count <= 64 else { return false }
        return value.unicodeScalars.allSatisfy { scalar in
            (scalar.value >= 48 && scalar.value <= 57)
                || (scalar.value >= 65 && scalar.value <= 90)
                || (scalar.value >= 97 && scalar.value <= 122)
                || scalar == "-" || scalar == "_"
        }
    }

    private func tweakDirectory(_ tweakID: String) throws -> URL {
        guard Self.isSafeTweakID(tweakID) else { throw TweakBackupError.invalidIdentifier(tweakID) }
        return rootURL.appendingPathComponent(tweakID, isDirectory: true)
    }

    private func itemDirectory(tweakID: String, itemID: String) throws -> URL {
        guard !itemID.isEmpty, itemID.utf8.count <= 512 else {
            throw TweakBackupError.invalidIdentifier(itemID)
        }
        return try tweakDirectory(tweakID).appendingPathComponent(Self.itemDirectoryName(for: itemID), isDirectory: true)
    }

    private func manifestURL(in directory: URL) -> URL {
        directory.appendingPathComponent("manifest.json", isDirectory: false)
    }

    private func filesDirectory(in directory: URL) -> URL {
        directory.appendingPathComponent("files", isDirectory: true)
    }

    private func loadManifest(at directory: URL) throws -> Manifest? {
        let url = manifestURL(in: directory)
        guard fileManager.fileExists(atPath: url.path) else { return nil }
        do {
            let data = try Data(contentsOf: url)
            let manifest = try JSONDecoder().decode(Manifest.self, from: data)
            guard !manifest.itemID.isEmpty,
                  manifest.entries.allSatisfy({ entry in
                      entry.targetPath.hasPrefix("/")
                          && !entry.targetPath.contains("/../")
                          && !entry.existed == (entry.originalFile == nil)
                  }) else {
                throw TweakBackupError.corruptManifest(url.path)
            }
            return manifest
        } catch let error as TweakBackupError {
            throw error
        } catch {
            throw TweakBackupError.corruptManifest(url.path)
        }
    }

    private func saveManifest(_ manifest: Manifest, in directory: URL) throws {
        do {
            try fileManager.createDirectory(at: directory, withIntermediateDirectories: true)
            let data = try JSONEncoder().encode(manifest)
            try data.write(to: manifestURL(in: directory), options: .atomic)
            notifyBackupsChanged()
        } catch {
            throw TweakBackupError.io("Не удалось сохранить manifest резервной копии: \(error.localizedDescription)")
        }
    }

    private func notifyBackupsChanged() {
        DispatchQueue.main.async {
            NotificationCenter.default.post(name: .nimeBackupsChanged, object: nil)
        }
    }

    func hasBackup(tweakID: String, itemID: String) -> Bool {
        guard let directory = try? itemDirectory(tweakID: tweakID, itemID: itemID) else { return false }
        return fileManager.fileExists(atPath: manifestURL(in: directory).path)
    }

    func loadManifest(tweakID: String, itemID: String) throws -> Manifest? {
        let directory = try itemDirectory(tweakID: tweakID, itemID: itemID)
        return try loadManifest(at: directory)
    }

    func entries(tweakID: String, itemID: String) throws -> [Entry] {
        try loadManifest(tweakID: tweakID, itemID: itemID)?.entries ?? []
    }

    func entry(tweakID: String, itemID: String, targetPath: String) throws -> Entry? {
        try entries(tweakID: tweakID, itemID: itemID).first { $0.targetPath == targetPath }
    }

    /// Returns the saved original bytes for one target, or nil when the target did not exist before the change.
    func originalData(tweakID: String, itemID: String, targetPath: String) throws -> Data? {
        let directory = try itemDirectory(tweakID: tweakID, itemID: itemID)
        guard let manifest = try loadManifest(at: directory),
              let entry = manifest.entries.first(where: { $0.targetPath == targetPath }) else {
            return nil
        }
        guard entry.existed else { return nil }
        guard let name = entry.originalFile, !name.contains("/"), !name.contains("..") else {
            throw TweakBackupError.corruptManifest(manifestURL(in: directory).path)
        }
        let source = filesDirectory(in: directory).appendingPathComponent(name, isDirectory: false)
        guard let data = try? Data(contentsOf: source) else {
            throw TweakBackupError.missingBackupFile(name)
        }
        return data
    }

    /// Saves the original bytes once per target path. Later calls for the same target do nothing,
    /// so earlier originals are never replaced by already-modified data.
    func captureIfNeeded(tweakID: String, itemID: String, targetPath: String, original: Data?) throws {
        let directory = try itemDirectory(tweakID: tweakID, itemID: itemID)
        var manifest = try loadManifest(at: directory) ?? Manifest(tweakID: tweakID, itemID: itemID, createdAt: Date(), entries: [])
        if manifest.entries.contains(where: { $0.targetPath == targetPath }) { return }

        let filesURL = filesDirectory(in: directory)
        var storedName: String?
        if let original {
            do {
                try fileManager.createDirectory(at: filesURL, withIntermediateDirectories: true)
                let name = "entry-\(manifest.entries.count).bin"
                let destination = filesURL.appendingPathComponent(name, isDirectory: false)
                try original.write(to: destination, options: .atomic)
                guard try Data(contentsOf: destination) == original else {
                    throw TweakBackupError.io("Не удалось проверить резервную копию «\(targetPath)»")
                }
                storedName = name
            } catch let error as TweakBackupError {
                throw error
            } catch {
                throw TweakBackupError.io("Не удалось сохранить резервную копию «\(targetPath)»: \(error.localizedDescription)")
            }
        }
        manifest.entries.append(Entry(targetPath: targetPath, originalFile: storedName, existed: original != nil))
        try saveManifest(manifest, in: directory)
    }

    /// Restores every recorded file for one item and verifies byte equality. Removes the backup after success.
    @discardableResult
    func restore(tweakID: String, itemID: String) throws -> Int {
        let directory = try itemDirectory(tweakID: tweakID, itemID: itemID)
        guard let manifest = try loadManifest(at: directory) else {
            throw TweakBackupError.missingBackup(itemID)
        }
        let filesURL = filesDirectory(in: directory)
        var restored = 0
        for entry in manifest.entries {
            if entry.existed {
                guard let name = entry.originalFile, !name.contains("/"), !name.contains("..") else {
                    throw TweakBackupError.corruptManifest(manifestURL(in: directory).path)
                }
                let source = filesURL.appendingPathComponent(name, isDirectory: false)
                guard let original = try? Data(contentsOf: source) else {
                    throw TweakBackupError.missingBackupFile(name)
                }
                do {
                    try TweakSystemFile.writeVerified(original, toPath: entry.targetPath)
                } catch {
                    throw TweakBackupError.io("Не удалось вернуть «\(entry.targetPath)»: \(error.localizedDescription)")
                }
            } else {
                do {
                    try TweakSystemFile.removeIfExists(atPath: entry.targetPath)
                } catch {
                    throw TweakBackupError.io("Не удалось удалить «\(entry.targetPath)»: \(error.localizedDescription)")
                }
            }
            restored += 1
        }
        do {
            try fileManager.removeItem(at: directory)
            notifyBackupsChanged()
        } catch {
            throw TweakBackupError.io("Файлы восстановлены, но не удалось очистить резервную копию: \(error.localizedDescription)")
        }
        return restored
    }

    func backedUpItemIDs(tweakID: String) -> [String] {
        guard let tweakDir = try? tweakDirectory(tweakID) else { return [] }
        let children = (try? fileManager.contentsOfDirectory(at: tweakDir, includingPropertiesForKeys: [.isDirectoryKey], options: [.skipsHiddenFiles])) ?? []
        var ids: [String] = []
        for child in children {
            var isDir: ObjCBool = false
            guard fileManager.fileExists(atPath: child.path, isDirectory: &isDir), isDir.boolValue else { continue }
            guard let manifest = try? loadManifest(at: child), manifest.tweakID == tweakID else { continue }
            ids.append(manifest.itemID)
        }
        return ids.sorted()
    }

    @discardableResult
    func restoreAll(tweakID: String) throws -> Int {
        var total = 0
        for itemID in backedUpItemIDs(tweakID: tweakID) {
            total += try restore(tweakID: tweakID, itemID: itemID)
        }
        return total
    }
}
