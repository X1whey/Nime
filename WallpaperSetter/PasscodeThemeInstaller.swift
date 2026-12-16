import Foundation
import UIKit
import Darwin

/// Installs only the passcode-key PNG files covered by the sample .passthm layout.
/// The Hotd0g grant is restricted to an existing TelephonyUI cache directory; it never
/// accepts arbitrary user-provided paths.
enum PasscodeGrantStrategy: String, CaseIterable, Identifiable {
    case hotd0g = "hotd0g"

    static var allCases: [PasscodeGrantStrategy] { [.hotd0g] }

    var id: String { rawValue }
    var title: String {
        "Hotd0g · XPC → carrier bookmark → LocalStorage fid=<inode> → Library/Caches"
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

    static let passcodeCacheRoot = "/private/var/mobile/Library/Caches"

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
   