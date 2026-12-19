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
        let skippedFiles: Int
        let detail: String

        init(variant: String, installedFiles: Int, skippedFiles: Int = 0, detail: String) {
            self.variant = variant
            self.installedFiles = installedFiles
            self.skippedFiles = skippedFiles
            self.detail = detail
        }
    }

    enum ThemeError: LocalizedError {
        case invalidArchive(String)
        case noCompatibleCache
        case noKeyFiles
        case accessDenied(String)
        case phoneContainerNotFound
        case phoneAccessDenied(String)
        case noBackup
        case failed(String)

        var errorDescription: String? {
            switch self {
            case .invalidArchive(let detail): return "Тема .passthm не прошла проверку: \(detail)"
            case .noCompatibleCache: return "Не найден поддерживаемый кэш TelephonyUI. Сначала открой экран ввода код-пароля, затем вернись в NIME и повтори."
            case .noKeyFiles: return "В кэше не найдено клавиш код-пароля для сброса. Открой системный экран код-пароля и проверь доступ Hotd0g."
            case .accessDenied(let detail): return "Hotd0g не подтвердил доступ к кэшу код-пароля: \(detail)"
            case .phoneContainerNotFound: return "Не найден контейнер приложения «Телефон» (com.apple.mobilephone). NIME не записывал файлы в чужие контейнеры. Открой «Телефон» и повтори."
            case .phoneAccessDenied(let detail): return "Hotd0g не подтвердил доступ к кэшу Телефона TelephonyUI: \(detail)"
            case .noBackup: return "В NIME нет сохранённой копии оригинальных клавиш код-пароля для восстановления."
            case .failed(let detail): return detail
            }
        }
    }

    private struct BackupManifest: Codable {
        var touchedNames: [String]
        var originalNames: [String]
        var createdDirectory: Bool? = nil
    }

    struct ThemePayload {
        let version: String
        let files: [String: Data]
        let hasBigMarker: Bool

        init(version: String, files: [String: Data], hasBigMarker: Bool = false) {
            self.version = version
            self.files = files
            self.hasBigMarker = hasBigMarker
        }
    }

    struct Preview {
        let archiveName: String
        let version: String
        let fileCount: Int
        let keys: [String: UIImage]
        let rawData: [String: Data]
        let payload: ThemePayload
        let normalized: PasscodeNormalizedTheme
    }

    private let fileManager = FileManager.default
    private static let supportedVersions = ["10", "9", "8"]

    static let passcodeCacheRoot = "/private/var/mobile/Library/Caches"

    private let maxPNGBytes = 2 * 1024 * 1024
    private let maxDimension: UInt32 = 2048

    func inspect(archive: URL) throws -> Preview {
        let payload = try loadPayload(archive: archive)
        var keys: [String: UIImage] = [:]
        var rawData: [String: Data] = [:]
        for name in payload.files.keys.sorted() {
            guard Self.isWhiteKeyImage(name),
                  let digit = Self.passcodeDigit(forArchiveImage: name), keys[digit] == nil,
                  let data = payload.files[name], let image = UIImage(data: data) else { continue }
            keys[digit] = image
            rawData[digit] = data
        }

        let normalized = PasscodeThemeNormalizer.normalize(keys: keys, hasBigMarker: payload.hasBigMarker)
        var finalPayload = payload
        var finalKeys = keys
        if normalized.format != .individualKeys, !normalized.keys.isEmpty {
            // Re-encode the normalized 915x1148 tiles back into payload so BOTH
            // direct applyLoadedPasscodeTheme() and editor applyCreatedPasscodeTheme()
            // install identical seamless 305x287 / 915x287 PNGs.
            var rebuiltFiles: [String: Data] = [:]
            var pngByDigit: [String: Data] = [:]
            for (digit, img) in normalized.keys {
                if let png = img.pngData() {
                    pngByDigit[digit] = png
                }
            }
            for name in payload.files.keys.sorted() {
                if let digit = Self.passcodeDigit(forArchiveImage: name), let png = pngByDigit[digit] {
                    rebuiltFiles[name] = png
                } else if let original = payload.files[name] {
                    rebuiltFiles[name] = original
                }
            }
            finalPayload = ThemePayload(version: payload.version, files: rebuiltFiles, hasBigMarker: true)
            finalKeys = normalized.keys
        }

        let preview = Preview(archiveName: archive.lastPathComponent,
                              version: finalPayload.version,
                              fileCount: finalPayload.files.count,
                              keys: finalKeys,
                              rawData: rawData,
                              payload: finalPayload,
                              normalized: normalized)
        Engine.diagnostic("passcode operation=inspect stage=parsed archive=\(archive.lastPathComponent) variant=TelephonyUI-\(finalPayload.version) format=\(normalized.format.rawValue) files=\(finalPayload.files.count) digits=\(finalKeys.keys.sorted().joined(separator: ","))")
        return preview
    }

    func apply(archive: URL) throws -> Report {
        let preview = try inspect(archive: archive)
        return try apply(payload: preview.payload)
    }

    func apply(keys: [String: UIImage], telephonyVersion: String, language: PasscodeLanguageTarget, bold: PasscodeBoldTarget) throws -> Report {
        let payload = try PasscodeThemePackager.buildPayload(
            keys: keys,
            telephonyVersion: telephonyVersion,
            language: language,
            bold: bold
        )
        return try apply(payload: payload)
    }

    func apply(payload: ThemePayload) throws -> Report {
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

        let cacheVersion = String(cache.lastPathComponent.dropFirst("TelephonyUI-".count))
        let backupRoot = backupDirectory(for: cacheVersion)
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

        // The cache contains only the active locale/weight images (often 10 files),
        // while a theme package ships many variants. Overwrite only files that
        // already exist and skip the rest: NIME never creates system files.
        // When a theme uses another language or weight name (for example en-0---white.png
        // while the cache has ru-0---white-bold.png), match the same digit key instead.
        let allTargets = payload.files
        let cacheEntries = Set(Engine.entries(at: cache.path))
        Engine.diagnostic("passcode operation=apply stage=cache-files entries=\(cacheEntries.count) names=\(cacheEntries.sorted().joined(separator: ","))")
        var targets: [String: Data] = [:]
        var themeDigits: [String: Data] = [:]
        var themeMasks: [String: Data] = [:]
        var usedThemeNames = Set<String>()
        for name in allTargets.keys.sorted() {
            guard Self.isSafeTargetName(name) else {
                throw ThemeError.failed("недопустимое имя файла темы: \(name)")
            }
            if cacheEntries.contains(name) {
                targets[name] = allTargets[name]!
                usedThemeNames.insert(name)
            }
            if let digit = Self.passcodeDigit(forArchiveImage: name) {
                if Self.isWhiteKeyImage(name) {
                    if themeDigits[digit] == nil { themeDigits[digit] = allTargets[name]! }
                } else if Self.isMaskKeyImage(name) {
                    if themeMasks[digit] == nil { themeMasks[digit] = allTargets[name]! }
                }
            }
        }
        for cacheName in cacheEntries.sorted() where targets[cacheName] == nil {
            guard Self.isSafeTargetName(cacheName),
                  let digit = Self.passcodeDigit(forArchiveImage: cacheName),
                  let data = Self.isMaskKeyImage(cacheName) ? themeMasks[digit] : themeDigits[digit] else {
                Engine.diagnostic("passcode operation=apply stage=skip-missing file=\(cacheName)")
                continue
            }
            targets[cacheName] = data
            if let matchedName = allTargets.keys.sorted().first(where: { Self.passcodeDigit(forArchiveImage: $0) == digit && allTargets[$0] == data }) {
                usedThemeNames.insert(matchedName)
            }
            Engine.diagnostic("passcode operation=apply stage=digit-map themeDigit=\(digit) cacheFile=\(cacheName)")
        }
        guard !targets.isEmpty else {
            throw ThemeError.failed("в кэше TelephonyUI-\(cacheVersion) нет ни одного файла из темы (в кэше: \(cacheEntries.sorted().joined(separator: ", ")))")
        }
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

        let skippedThemeFiles = max(0, allTargets.count - usedThemeNames.count)
        Engine.diagnostic("passcode operation=apply stage=verified path=\(cache.path) files=\(targets.count) skipped=\(skippedThemeFiles) result=all-content-match")
        return Report(variant: cache.lastPathComponent,
                      installedFiles: targets.count,
                      skippedFiles: skippedThemeFiles,
                      detail: L("Доступ и запись проверены; оригиналы сохранены в NIME для восстановления. Подсказка: перезагрузи iPhone (громкость + включение, выйти из меню) или нажми «Перезапустить рабочий стол».", "Access and writes are verified; originals are saved in NIME for restoration. Tip: restart the iPhone (volume up + power, then exit the menu) or tap Restart Home Screen."))
    }

    // MARK: - Phone app (MobilePhone container) keyboard

    private static let phoneVersion = "10"
    private static let phoneSupportedVersions = ["10", "9", "8"]
    static let phoneBundleIdentifier = "com.apple.mobilephone"
    static let phoneDataApplicationRoot = "/private/var/mobile/Containers/Data/Application"
    private static let phoneKeySuffixes = [
        "--white.png", "--mask.png", "--white-bold.png", "--mask-bold.png",
        "-hi-white.png", "-hi-mask.png"
    ]

    /// Erosion/GestaltX key fragment for the Phone dial pad.
    static func phoneKeyFragment(for digit: String) -> String? {
        switch digit {
        case "1": return "-1-"
        case "2": return "-2-A B C"
        case "3": return "-3-D E F"
        case "4": return "-4-G H I"
        case "5": return "-5-J K L"
        case "6": return "-6-M N O"
        case "7": return "-7-P Q R S"
        case "8": return "-8-T U V"
        case "9": return "-9-W X Y Z"
        case "*": return "-*-"
        case "0": return "-0-+"
        case "#": return "-#-"
        default: return nil
        }
    }

    /// Six Phone cache files Erosion and GestaltX write for every key.
    static func phoneTargetFileNames(prefix: String, digit: String) -> [String] {
        guard let key = phoneKeyFragment(for: digit) else { return [] }
        return phoneKeySuffixes.map { prefix + key + $0 }
    }

    /// Applies the Erosion/GestaltX write set to every available Phone version, creating missing files.
    private func applyPhonePayload(_ payload: ThemePayload, to cache: URL, version: String, createdDirectory: Bool) throws -> (installed: Int, skipped: Int) {
        var directoryStat = stat()
        guard lstat(cache.path, &directoryStat) == 0, (directoryStat.st_mode & S_IFMT) == S_IFDIR,
              fileManager.isWritableFile(atPath: cache.path) else {
            throw ThemeError.phoneAccessDenied("каталог TelephonyUI-\(version) не подтвердил право записи")
        }

        let backupRoot = phoneBackupDirectory(for: version)
        try fileManager.createDirectory(at: backupRoot, withIntermediateDirectories: true)
        let manifestURL = backupRoot.appendingPathComponent("manifest.json")
        var manifest = BackupManifest(touchedNames: [], originalNames: [])
        if fileManager.fileExists(atPath: manifestURL.path) {
            guard let stored = try? readRegularFileIfPresent(at: manifestURL),
                  let decoded = try? JSONDecoder().decode(BackupManifest.self, from: stored),
                  Self.isValidPhoneManifest(decoded) else {
                throw ThemeError.failed("не удалось проверить сохранённый manifest резервной копии Телефона TelephonyUI-\(version); установка остановлена без изменения системных файлов")
            }
            manifest = decoded
        }

        let allTargets = payload.files
        let cacheEntries = Set(Engine.entries(at: cache.path)).sorted()
        let fallbackPrefix = Self.phoneFallbackPrefix()
        let prefix = Self.phoneFilePrefix(in: cacheEntries, fallback: fallbackPrefix)
        let existingSample = cacheEntries.prefix(8).joined(separator: ",")
        Engine.diagnostic("phone operation=apply stage=cache-files version=TelephonyUI-\(version) entries=\(cacheEntries.count) prefix=\(prefix) fallbackPrefix=\(fallbackPrefix) createdDirectory=\(createdDirectory) existing=\(existingSample.isEmpty ? "none" : existingSample)")
        var themeDigits: [String: Data] = [:]
        for name in allTargets.keys.sorted() {
            guard Self.isSafeTargetName(name) || Self.isSafePhoneTargetName(name) else {
                throw ThemeError.failed("недопустимое имя файла темы: \(name)")
            }
            guard name.lowercased().range(of: "--white(?:-bold)?\\.png$", options: .regularExpression) != nil,
                  let digit = Self.passcodeDigit(forArchiveImage: name),
                  Self.phoneKeyFragment(for: digit) != nil,
                  themeDigits[digit] == nil else { continue }
            themeDigits[digit] = allTargets[name]
        }
        guard !themeDigits.isEmpty else {
            throw ThemeError.failed("в теме нет ни одной клавиши для Телефона TelephonyUI-\(version)")
        }

        var targets: [String: Data] = [:]
        for (digit, data) in themeDigits {
            for name in Self.phoneTargetFileNames(prefix: prefix, digit: digit) {
                guard Self.isSafePhoneTargetName(name) else {
                    throw ThemeError.failed("недопустимое имя файла Телефона: \(name)")
                }
                targets[name] = data
            }
        }
        Engine.diagnostic("phone operation=apply stage=targets version=TelephonyUI-\(version) prefix=\(prefix) digits=\(themeDigits.keys.sorted().joined(separator: ",")) files=\(targets.count)")

        let newNames = Set(targets.keys)
        let previouslyTouched = Set(manifest.touchedNames)
        let affectedNames = previouslyTouched.union(newNames).sorted()
        guard affectedNames.allSatisfy(Self.isSafePhoneTargetName),
              manifest.originalNames.allSatisfy(Self.isSafePhoneTargetName) else {
            throw ThemeError.failed("локальная запись резервной копии Телефона содержит небезопасное имя файла")
        }
        var preOperation: [String: Data] = [:]

        for name in affectedNames {
            let url = cache.appendingPathComponent(name, isDirectory: false)
            preOperation[name] = try readRegularFileIfPresent(at: url)
        }

        var originalNames = Set(manifest.originalNames)
        for name in newNames where !manifest.touchedNames.contains(name) {
            let target = cache.appendingPathComponent(name, isDirectory: false)
            if let original = try readRegularFileIfPresent(at: target) {
                try original.write(to: backupRoot.appendingPathComponent(name), options: .atomic)
                originalNames.insert(name)
            } else {
                Engine.diagnostic("phone operation=apply stage=created-file version=TelephonyUI-\(version) file=\(name)")
            }
        }

        do {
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
                    Engine.diagnostic("phone operation=apply stage=write-verify version=TelephonyUI-\(version) file=\(name) result=mismatch")
                    throw ThemeError.failed("проверка записи не прошла для \(name)")
                }
                Engine.diagnostic("phone operation=apply stage=write-verify version=TelephonyUI-\(version) file=\(name) bytes=\(targets[name]!.count) result=content-match")
            }

            let keptOriginals = originalNames.intersection(newNames)
            manifest = BackupManifest(touchedNames: newNames.sorted(), originalNames: keptOriginals.sorted(),
                                      createdDirectory: manifest.createdDirectory == true || createdDirectory)
            let encoded = try JSONEncoder().encode(manifest)
            try encoded.write(to: manifestURL, options: .atomic)
        } catch {
            var rollbackFailures: [String] = []
            Engine.diagnostic("phone operation=apply stage=rollback-start version=TelephonyUI-\(version) files=\(affectedNames.count)")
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
            Engine.diagnostic("phone operation=apply stage=rollback-finish version=TelephonyUI-\(version) result=\(rollbackFailures.isEmpty ? "verified" : "failed") failedFiles=\(rollbackFailures.count)")
            if rollbackFailures.isEmpty {
                if createdDirectory {
                    var folderStat = stat()
                    if lstat(cache.path, &folderStat) == 0, rmdir(cache.path) == 0 {
                        Engine.diagnostic("phone operation=apply stage=created-folder-removed version=TelephonyUI-\(version) path=\(cache.path) result=removed")
                    }
                }
                throw error
            }
            throw ThemeError.failed("\(error.localizedDescription). Откат не подтверждён для: \(rollbackFailures.joined(separator: ", ")). Сохранённые оригиналы не удалялись.")
        }

        Engine.diagnostic("phone operation=apply stage=verified version=TelephonyUI-\(version) prefix=\(prefix) path=\(cache.path) files=\(targets.count) skipped=0 result=all-content-match")
        return (targets.count, 0)
    }

    /// Applies the editor theme only to the Phone app cache:
    /// <com.apple.mobilephone data container>/Library/Caches/TelephonyUI-10.
    /// The global passcode cache in /var/mobile/Library/Caches is not used.
    func applyToPhone(keys: [String: UIImage], language: PasscodeLanguageTarget, bold: PasscodeBoldTarget) throws -> Report {
        let payload = try PasscodeThemePackager.buildPayload(
            keys: keys,
            telephonyVersion: Self.phoneVersion,
            language: language,
            bold: bold
        )
        return try applyToPhone(payload: payload)
    }

    func applyToPhone(payload: ThemePayload) throws -> Report {
        Engine.diagnostic("phone operation=apply stage=payload-verified versions=\(Self.phoneSupportedVersions.joined(separator: ",")) files=\(payload.files.count)")
        if !Engine.connected { _ = Engine.connect() }
        let access = try accessiblePhoneCaches(createMissing: true)
        defer { for grant in access.grants { Engine.releaseGrant(handle: grant.handle) } }

        var installedTotal = 0
        var skippedTotal = 0
        var appliedVersions: [String] = []
        for item in access.targets {
            let counts = try applyPhonePayload(payload, to: item.cache, version: item.version,
                                               createdDirectory: item.createdDirectory)
            installedTotal += counts.installed
            skippedTotal += counts.skipped
            appliedVersions.append(item.version)
        }

        Engine.diagnostic("phone operation=apply stage=verified versions=\(appliedVersions.joined(separator: ",")) files=\(installedTotal) skipped=\(skippedTotal) result=all-content-match")
        return Report(variant: "MobilePhone/TelephonyUI-\(appliedVersions.joined(separator: "+"))",
                      installedFiles: installedTotal,
                      skippedFiles: skippedTotal,
                      detail: L("Доступ и запись проверены; оригиналы Телефона сохранены в NIME для восстановления.", "Access and writes are verified; Phone originals are saved in NIME for restoration."))
    }

    /// Clears only existing passcode-key cache files so TelephonyUI can regenerate stock assets.
    /// Also restores Phone app key originals from NIME's separate Phone backup when present.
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

        var phoneRestored = 0
        var phoneError: String?
        do {
            if let report = try restorePhoneOriginals() {
                phoneRestored = report.installedFiles
            }
        } catch {
            phoneError = error.localizedDescription
        }

        guard removedTotal > 0 || phoneRestored > 0 else {
            if let error = accessErrors.first { throw ThemeError.accessDenied(error) }
            if let phoneError { throw ThemeError.failed(phoneError) }
            if sawCache { throw ThemeError.noKeyFiles }
            throw ThemeError.noCompatibleCache
        }
        var suffixes: [String] = []
        if !accessErrors.isEmpty {
            suffixes.append(L(" Часть каталогов недоступна: ", " Some folders are unavailable: ") + accessErrors.joined(separator: "; "))
        }
        if let phoneError {
            suffixes.append(L(" Клавиши Телефона не восстановлены: ", " Phone keys were not restored: ") + phoneError)
        }
        let phoneSuffix = phoneRestored > 0
            ? L(" Также восстановлены оригиналы клавиш Телефона: \(phoneRestored).", " Phone key originals restored: \(phoneRestored).")
            : ""
        let resetText: String
        if removedTotal > 0 {
            resetText = L("Удалены только существовавшие файлы клавиш в TelephonyUI-\(resetVersions.joined(separator: ", ")). После открытия клавиатуры iOS должна заново создать системные изображения.", "Only existing key files in TelephonyUI-\(resetVersions.joined(separator: ", ")) were removed. After the keypad opens, iOS should recreate the system images.")
        } else {
            resetText = L("Кэш код-пароля не изменялся.", "The passcode cache was not changed.")
        }
        return Report(variant: phoneRestored > 0 ? "Apple cache reset + MobilePhone" : "Apple cache reset",
                      installedFiles: removedTotal + phoneRestored,
                      detail: resetText + phoneSuffix + suffixes.joined())
    }

    private func clearPasscodeKeyCache(version: String) throws -> Int? {
        let (cache, grant) = try accessibleCache(matching: version, allowOtherVersions: false)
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

    /// Reads the currently installed passcode key images from the active TelephonyUI cache.
    /// Used by the editor's "Load current from TelephonyUI" action.
    func loadCurrentKeys() throws -> (version: String, keys: [String: UIImage]) {
        if !Engine.connected { _ = Engine.connect() }
        let (cache, grant) = try accessibleCache(matching: "10", allowOtherVersions: true)
        defer { Engine.releaseGrant(handle: grant.handle) }

        var directoryStat = stat()
        guard lstat(cache.path, &directoryStat) == 0, (directoryStat.st_mode & S_IFMT) == S_IFDIR,
              fileManager.isReadableFile(atPath: cache.path) else {
            throw ThemeError.accessDenied("каталог кэша не подтвердил право чтения")
        }

        let cacheVersion = String(cache.lastPathComponent.dropFirst("TelephonyUI-".count))
        var keys: [String: UIImage] = [:]
        for name in Engine.entries(at: cache.path).sorted() where Self.isSafeTargetName(name) {
            guard Self.isWhiteKeyImage(name), let digit = Self.passcodeDigit(forArchiveImage: name), keys[digit] == nil else { continue }
            let url = cache.appendingPathComponent(name, isDirectory: false)
            guard let data = try readRegularFileIfPresent(at: url), let image = UIImage(data: data) else { continue }
            keys[digit] = image
        }
        guard !keys.isEmpty else { throw ThemeError.noKeyFiles }
        Engine.diagnostic("passcode operation=load-current stage=parsed variant=TelephonyUI-\(cacheVersion) digits=\(keys.keys.sorted().joined(separator: ","))")
        return (cacheVersion, keys)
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
                      detail: L("Сохранённые оригиналы восстановлены; созданные NIME файлы удалены.", "Saved originals were restored; files created by NIME were removed."))
    }

    private func restore(version: String, backupRoot: URL, manifest: BackupManifest) throws {
        let (cache, grant) = try accessibleCache(matching: version, allowOtherVersions: false)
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

    /// Standard telephone-keypad letters for a digit, as used in iOS passcode key names.
    static func passcodeKeyLetters(for digit: Int) -> String {
        switch digit {
        case 0: return "+"
        case 1: return ""
        case 2: return "A B C"
        case 3: return "D E F"
        case 4: return "G H I"
        case 5: return "J K L"
        case 6: return "M N O"
        case 7: return "P Q R S"
        case 8: return "T U V"
        case 9: return "W X Y Z"
        default: return ""
        }
    }

    /// Alias used by some callers/tests for the keypad label.
    static func keypadLabel(for digit: Int) -> String { passcodeKeyLetters(for: digit) }
    static func letters(for digit: Int) -> String { passcodeKeyLetters(for: digit) }

    /// Legacy helper kept for model tests: sweep paths that explicitly mention MobilePhone.
    static func mobilePhoneContainerPaths(in sweep: [[String: Any]]) -> [String] {
        sweep.compactMap { $0["path"] as? String }
            .filter { path in
                let lower = path.lowercased()
                return lower.contains("mobilephone") || lower.contains("com.apple.mobilephone")
            }
    }

    /// Legacy helper kept for model tests: derives the container root from MobilePhone-named paths.
    static func mobilePhoneDataContainers(in sweep: [[String: Any]]) -> [String] {
        var seen = Set<String>()
        var result: [String] = []
        for raw in mobilePhoneContainerPaths(in: sweep) {
            let clean = URL(fileURLWithPath: raw).standardizedFileURL.path
            let container: String?
            if let range = clean.range(of: "/Containers/Data/Application/") {
                let rest = clean[range.upperBound...]
                if let uuid = rest.split(separator: "/").first, !uuid.isEmpty {
                    container = String(clean[..<range.upperBound]) + uuid
                } else {
                    container = nil
                }
            } else if let range = clean.range(of: "/Library/") {
                container = String(clean[..<range.lowerBound])
            } else {
                container = nil
            }
            if let container, container.hasPrefix("/"), seen.insert(container).inserted {
                result.append(container)
            }
        }
        return result
    }

    struct PhoneCacheCandidate: Equatable {
        let container: String
        let version: String
        let path: String
    }

    private static func normalizedPhonePath(_ raw: String) -> String {
        var value = URL(fileURLWithPath: raw).standardizedFileURL.path
        if value.hasPrefix("/var/") { value = "/private" + value }
        return value
    }

    /// Accepts only /private/var/mobile/Containers/Data/Application/<UUID>/Library/Caches/TelephonyUI-<8|9|10>.
    private static func parsePhoneCachePath(_ raw: String) -> PhoneCacheCandidate? {
        let path = normalizedPhonePath(raw)
        let comps = path.split(separator: "/").map(String.init)
        guard comps.count == 10,
              comps[0] == "private", comps[1] == "var", comps[2] == "mobile",
              comps[3] == "Containers", comps[4] == "Data", comps[5] == "Application",
              comps[6].range(of: "^[0-9A-Fa-f-]{8,}$", options: .regularExpression) != nil,
              comps[7] == "Library", comps[8] == "Caches",
              comps[9].hasPrefix("TelephonyUI-") else { return nil }
        let version = String(comps[9].dropFirst("TelephonyUI-".count))
        guard phoneSupportedVersions.contains(version) else { return nil }
        let container = "/" + comps[0...6].joined(separator: "/")
        return PhoneCacheCandidate(container: container, version: version, path: path)
    }

    /// Phone caches discovered from the inode sweep. Garbage roots and paths inside NIME are rejected.
    static func mobilePhoneCacheCandidates(in sweep: [[String: Any]], excludedRoots: [String] = []) -> [PhoneCacheCandidate] {
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first?.path ?? ""
        let ownContainer = (docs as NSString).deletingLastPathComponent
        let exclusions = ([docs, ownContainer] + excludedRoots)
            .filter { !$0.isEmpty }
            .map { normalizedPhonePath($0) }
        var seen = Set<String>()
        var result: [PhoneCacheCandidate] = []
        for raw in sweep.compactMap({ $0["path"] as? String }) {
            guard let candidate = parsePhoneCachePath(raw) else { continue }
            if exclusions.contains(where: { candidate.path == $0 || candidate.path.hasPrefix($0 + "/") }) { continue }
            if seen.insert(candidate.path).inserted { result.append(candidate) }
        }
        return result
    }

    static func orderedPhoneContainers(from candidates: [PhoneCacheCandidate], preferred: String?) -> [String] {
        var containers: [String] = []
        for candidate in candidates where !containers.contains(candidate.container) {
            containers.append(candidate.container)
        }
        guard let preferred, !preferred.isEmpty else { return containers }
        let normalizedPreferred = normalizedPhonePath(preferred)
        if let index = containers.firstIndex(where: { samePath($0, normalizedPreferred) }) {
            let item = containers.remove(at: index)
            containers.insert(item, at: 0)
        }
        return containers
    }

    private struct PhoneCacheTarget {
        let version: String
        let cache: URL
        let createdDirectory: Bool
    }

    private struct PhoneAccess {
        let container: String
        let bundleIdentifier: String
        let cacheRoot: URL
        let route: String
        let targets: [PhoneCacheTarget]
        let grants: [GrantOutcome]
    }

    /// All /private/var/mobile/Containers/Data/Application/<UUID> roots named by the inode sweep.
    static func dataContainerPaths(in sweep: [[String: Any]]) -> [String] {
        var seen = Set<String>()
        var result: [String] = []
        for raw in sweep.compactMap({ $0["path"] as? String }) {
            let comps = normalizedPhonePath(raw).split(separator: "/").map(String.init)
            guard comps.count >= 7,
                  comps[0] == "private", comps[1] == "var", comps[2] == "mobile",
                  comps[3] == "Containers", comps[4] == "Data", comps[5] == "Application",
                  comps[6].range(of: "^[0-9A-Fa-f-]{8,}$", options: .regularExpression) != nil else { continue }
            let container = "/" + comps[0...6].joined(separator: "/")
            if seen.insert(container).inserted { result.append(container) }
        }
        return result
    }

    /// Only com.apple.mobilephone is accepted; every other bundle id is ignored.
    static func phoneContainer(from identities: [ContainerIdentity]) -> ContainerIdentity? {
        identities.first { $0.identifier == phoneBundleIdentifier && !$0.path.isEmpty }
    }

    /// Russian system language selects the ru prefix for an empty Phone cache; all others use other.
    static func phoneFallbackPrefix(localeIdentifier: String = Locale.current.identifier,
                                    preferredLanguages: [String] = Locale.preferredLanguages) -> String {
        var languages: [String] = []
        if let first = preferredLanguages.first { languages.append(first) }
        languages.append(localeIdentifier)
        return languages.contains { $0.lowercased().hasPrefix("ru") } ? "ru" : "other"
    }

    private static func orderedPhoneDiscoveryPaths(sweep: [[String: Any]]) -> [String] {
        var ordered: [String] = []
        var seen = Set<String>()
        func add(_ raw: String) {
            let path = normalizedPhonePath(raw)
            guard path.hasPrefix(phoneDataApplicationRoot + "/"), seen.insert(path).inserted else { return }
            ordered.append(path)
        }
        if let preferred = Hotd0gRouteMemory.phoneContainer { add(preferred) }
        for candidate in mobilePhoneCacheCandidates(in: sweep) { add(candidate.container) }
        for path in dataContainerPaths(in: sweep) { add(path) }
        let appRoot = phoneDataApplicationRoot
        if let names = try? FileManager.default.contentsOfDirectory(atPath: appRoot) {
            for name in names where name.range(of: "^[0-9A-Fa-f-]{8,}$", options: .regularExpression) != nil {
                add(appRoot + "/" + name)
            }
        }
        return ordered
    }

    private func accessiblePhoneCaches(createMissing: Bool) throws -> PhoneAccess {
        if !Engine.connected { _ = Engine.connect() }
        _ = Engine.prepareCarrier()
        let sweep = Engine.inodeSweep()
        let discoveryPaths = Self.orderedPhoneDiscoveryPaths(sweep: sweep)
        let candidates = Self.mobilePhoneCacheCandidates(in: sweep)
        let found = candidates.map { "\(URL(fileURLWithPath: $0.container).lastPathComponent)/TelephonyUI-\($0.version)" }.joined(separator: ",")
        Engine.diagnostic("phone operation=access stage=discovery candidates=\(candidates.count) containers=\(discoveryPaths.count) found=\(found.isEmpty ? "none" : found) preferredContainer=\(Hotd0gRouteMemory.phoneContainer ?? "none")")

        let identities = Engine.containerIdentities(paths: discoveryPaths)
        let readIdentities = identities.filter { !$0.identifier.isEmpty }
        let listed = readIdentities.prefix(24).map { "\($0.uuid.prefix(8))=\($0.identifier)" }.joined(separator: ";")
        let listedSuffix = readIdentities.count > 24 ? "…(+\(readIdentities.count - 24))" : ""
        Engine.diagnostic("phone operation=access stage=container-identities scanned=\(identities.count) read=\(readIdentities.count) list=\(listed.isEmpty ? "none" : listed)\(listedSuffix)")
        guard let phone = Self.phoneContainer(from: identities) else {
            Engine.diagnostic("phone operation=access stage=result error=no-mobilephone-container scanned=\(identities.count) read=\(readIdentities.count) detail=bundle-id-\(Self.phoneBundleIdentifier)-not-found")
            throw ThemeError.phoneContainerNotFound
        }
        let containerPath = Self.normalizedPhonePath(phone.path)
        let uuid = URL(fileURLWithPath: containerPath).lastPathComponent
        let containerURL = URL(fileURLWithPath: containerPath, isDirectory: true)
        let cachesURL = containerURL.appendingPathComponent("Library/Caches", isDirectory: true)
        let libraryURL = containerURL.appendingPathComponent("Library", isDirectory: true)
        Engine.diagnostic("phone operation=access stage=phone-container path=\(containerPath) uuid=\(uuid) bundleId=\(phone.identifier) source=\(phone.source) oldPreferred=\(Hotd0gRouteMemory.phoneContainer ?? "none")")

        let routeNames = [
            "photos-container-5dot", "photos-container-4dot", "photos-container-6dot",
            "fid-container", "fid-caches",
            "photos-caches-5dot", "photos-caches-4dot", "photos-caches-6dot",
            "bookmark-container", "bookmark-caches", "fid-library"
        ]
        var sharedGrant: GrantOutcome?
        var scopePath = ""
        var selectedRoute = ""
        var attempts = 0
        var lastError = "Hotd0g не дал доступа к контейнеру Телефона"

        func attempt(_ routeName: String, grant: GrantOutcome, scope: String) -> Bool {
            let inspection = Engine.inspectDirectory(at: scope)
            let granted = grant.ok && inspection.exists && inspection.isDirectory && inspection.readable && inspection.writable
            attempts += 1
            Engine.diagnostic("phone operation=access stage=variant-\(routeName) route=\(routeName) container=\(containerPath) scope=\(scope) resolved=\(grant.resolvedPath) tokenClass=\(grant.tokenClass) writable=\(inspection.writable) entries=\(inspection.entryCount) errno=\(inspection.listErrno)/\(inspection.statusErrno) granted=\(granted)")
            if granted { return true }
            lastError = "Hotd0g \(routeName) не дал доступа к \(scope): stage=\(grant.stage), detail=\(grant.detail), resolved=\(grant.resolvedPath), listErrno=\(inspection.listErrno), statusErrno=\(inspection.statusErrno)"
            return false
        }

        for routeName in Hotd0gRouteMemory.ordered(routeNames, preferred: Hotd0gRouteMemory.phoneRoute) {
            if sharedGrant != nil { break }
            let grant: GrantOutcome
            let scope: String
            var requiredResolvedPath: String? = nil
            switch routeName {
            case "photos-container-5dot", "photos-container-4dot", "photos-container-6dot":
                let dots = routeName == "photos-container-5dot" ? 5 : (routeName == "photos-container-4dot" ? 4 : 6)
                let item = String(repeating: "../", count: dots) + "Containers/Data/Application/\(uuid)"
                grant = Engine.grantPhotosTraversal(item: item, expectedPath: containerPath)
                scope = containerPath
                requiredResolvedPath = containerPath
            case "fid-container":
                grant = Engine.grantByInode(path: containerPath)
                scope = containerPath
            case "fid-caches":
                grant = Engine.grantByInode(path: cachesURL.path)
                scope = cachesURL.path
            case "photos-caches-5dot", "photos-caches-4dot", "photos-caches-6dot":
                let dots = routeName == "photos-caches-5dot" ? 5 : (routeName == "photos-caches-4dot" ? 4 : 6)
                let item = String(repeating: "../", count: dots) + "Containers/Data/Application/\(uuid)/Library/Caches"
                grant = Engine.grantPhotosTraversal(item: item, expectedPath: cachesURL.path)
                scope = cachesURL.path
                requiredResolvedPath = cachesURL.path
            case "bookmark-container":
                grant = Engine.grant(path: containerPath)
                scope = containerPath
            case "bookmark-caches":
                grant = Engine.grant(path: cachesURL.path)
                scope = cachesURL.path
            case "fid-library":
                grant = Engine.grantByInode(path: libraryURL.path)
                scope = libraryURL.path
            default:
                continue
            }
            var accepted = grant.ok
            if accepted, let required = requiredResolvedPath {
                accepted = Self.samePath(grant.resolvedPath, required)
            }
            if accepted, attempt(routeName, grant: grant, scope: scope) {
                sharedGrant = grant
                scopePath = scope
                selectedRoute = routeName
            } else {
                if accepted { lastError = "Hotd0g \(routeName) не дал доступа к \(scope)" }
                Engine.releaseGrant(handle: grant.handle)
            }
        }

        guard let grant = sharedGrant else {
            Engine.diagnostic("phone operation=access stage=result error=no-phone-container-access container=\(containerPath) uuid=\(uuid) attempts=\(attempts) last=\(lastError)")
            throw ThemeError.phoneAccessDenied(lastError)
        }
        var grants = [grant]
        func releaseShared() {
            for item in grants { Engine.releaseGrant(handle: item.handle) }
            grants.removeAll()
        }

        var cachesInspection = Engine.inspectDirectory(at: cachesURL.path)
        if !cachesInspection.exists || !cachesInspection.isDirectory {
            if createMissing && (Self.samePath(scopePath, containerPath) || Self.samePath(scopePath, libraryURL.path)) {
                do {
                    try fileManager.createDirectory(at: cachesURL, withIntermediateDirectories: true)
                    Engine.diagnostic("phone operation=access stage=caches-create path=\(cachesURL.path) result=created")
                } catch {
                    Engine.diagnostic("phone operation=access stage=caches-create path=\(cachesURL.path) result=failed error=\(error.localizedDescription)")
                }
                cachesInspection = Engine.inspectDirectory(at: cachesURL.path)
            }
        }
        guard cachesInspection.exists, cachesInspection.isDirectory, cachesInspection.readable, cachesInspection.writable else {
            let detail = "каталог Library/Caches контейнера Телефона недоступен для записи (exists=\(cachesInspection.exists), writable=\(cachesInspection.writable), listErrno=\(cachesInspection.listErrno))"
            Engine.diagnostic("phone operation=access stage=result error=caches-unavailable container=\(containerPath) uuid=\(uuid) detail=\(detail)")
            releaseShared()
            throw ThemeError.phoneAccessDenied(detail)
        }

        var targets: [PhoneCacheTarget] = []
        var creationError: String?
        for version in Self.phoneSupportedVersions {
            let target = cachesURL.appendingPathComponent("TelephonyUI-\(version)", isDirectory: true)
            let before = Engine.inspectDirectory(at: target.path)
            if before.exists {
                if before.isDirectory && before.readable && before.writable {
                    Engine.diagnostic("phone operation=access stage=cache-folder version=TelephonyUI-\(version) status=existing path=\(target.path) container=\(uuid)")
                    targets.append(PhoneCacheTarget(version: version, cache: target, createdDirectory: false))
                } else {
                    Engine.diagnostic("phone operation=access stage=cache-folder version=TelephonyUI-\(version) status=unusable path=\(target.path) exists=\(before.exists) isDir=\(before.isDirectory) readable=\(before.readable) writable=\(before.writable) listErrno=\(before.listErrno)")
                    lastError = "каталог TelephonyUI-\(version) в контейнере Телефона не подтвердил право записи"
                }
            } else if version == Self.phoneVersion && createMissing {
                if !Self.samePath(scopePath, cachesURL.path) && !Self.samePath(scopePath, containerPath) && !Self.samePath(scopePath, libraryURL.path) {
                    let detail = "нет права создать Library/Caches/TelephonyUI-10: доступ выдан только на \(scopePath)"
                    Engine.diagnostic("phone operation=access stage=cache-folder version=TelephonyUI-10 status=create-failed path=\(target.path) error=\(detail)")
                    creationError = detail
                    continue
                }
                do {
                    try fileManager.createDirectory(at: target, withIntermediateDirectories: true)
                    let after = Engine.inspectDirectory(at: target.path)
                    if after.exists && after.isDirectory && after.readable && after.writable {
                        Engine.diagnostic("phone operation=access stage=cache-folder version=TelephonyUI-10 status=created path=\(target.path) container=\(uuid)")
                        targets.append(PhoneCacheTarget(version: version, cache: target, createdDirectory: true))
                    } else {
                        let detail = "каталог TelephonyUI-10 создан, но не подтвердил право записи (writable=\(after.writable), listErrno=\(after.listErrno))"
                        Engine.diagnostic("phone operation=access stage=cache-folder version=TelephonyUI-10 status=create-unusable path=\(target.path) error=\(detail)")
                        creationError = detail
                    }
                } catch {
                    let detail = "не удалось создать \(target.path): \(error.localizedDescription)"
                    Engine.diagnostic("phone operation=access stage=cache-folder version=TelephonyUI-10 status=create-failed path=\(target.path) error=\(error.localizedDescription)")
                    creationError = detail
                }
            } else {
                Engine.diagnostic("phone operation=access stage=cache-folder version=TelephonyUI-\(version) status=absent path=\(target.path) action=skip container=\(uuid)")
            }
        }
        guard !targets.isEmpty else {
            let detail = creationError ?? lastError
            Engine.diagnostic("phone operation=access stage=result error=no-phone-cache container=\(containerPath) uuid=\(uuid) detail=\(detail)")
            releaseShared()
            throw ThemeError.phoneAccessDenied(detail)
        }
        if let creationError {
            Engine.diagnostic("phone operation=access stage=cache-create-warning container=\(containerPath) uuid=\(uuid) detail=\(creationError)")
        }
        let versions = targets.map(\.version).joined(separator: ",")
        let created = targets.filter(\.createdDirectory).map(\.version).joined(separator: ",")
        Engine.diagnostic("phone operation=access stage=selection result=granted route=\(selectedRoute) container=\(containerPath) uuid=\(uuid) bundleId=\(phone.identifier) cacheRoot=\(cachesURL.path) folder=\(scopePath) versions=\(versions) created=\(created.isEmpty ? "none" : created)")
        Hotd0gRouteMemory.rememberPhone(route: selectedRoute, container: containerPath)
        return PhoneAccess(container: containerPath, bundleIdentifier: phone.identifier, cacheRoot: cachesURL, route: selectedRoute, targets: targets, grants: grants)
    }

    private func restorePhoneOriginals() throws -> Report? {
        var existing: [(version: String, backupRoot: URL, manifest: BackupManifest)] = []
        for version in Self.phoneSupportedVersions {
            let backupRoot = phoneBackupDirectory(for: version)
            let manifestURL = backupRoot.appendingPathComponent("manifest.json")
            guard let data = try readRegularFileIfPresent(at: manifestURL) else { continue }
            guard let manifest = try? JSONDecoder().decode(BackupManifest.self, from: data),
                  Self.isValidPhoneManifest(manifest), !manifest.touchedNames.isEmpty else {
                throw ThemeError.failed("резервная копия клавиш Телефона TelephonyUI-\(version) повреждена или небезопасна; восстановление остановлено")
            }
            existing.append((version, backupRoot, manifest))
        }
        guard !existing.isEmpty else { return nil }

        let access = try accessiblePhoneCaches(createMissing: false)
        defer { for grant in access.grants { Engine.releaseGrant(handle: grant.handle) } }
        var restored = 0
        var restoredVersions: [String] = []
        var failures: [String] = []
        for (version, backupRoot, manifest) in existing {
            guard let item = access.targets.first(where: { $0.version == version }) else {
                failures.append("TelephonyUI-\(version): нет доступного кэша")
                continue
            }
            do {
                try restorePhone(version: version, backupRoot: backupRoot, manifest: manifest, cache: item.cache, createdDirectory: item.createdDirectory)
                restored += manifest.touchedNames.count
                restoredVersions.append(version)
            } catch {
                failures.append("TelephonyUI-\(version): \(error.localizedDescription)")
            }
        }
        if !failures.isEmpty {
            let detail = failures.joined(separator: "; ")
            if restored == 0 { throw ThemeError.phoneAccessDenied(detail) }
            throw ThemeError.failed("оригиналы Телефона восстановлены частично (\(restored) файлов, версии \(restoredVersions.joined(separator: ","))); ошибки: \(detail)")
        }
        Engine.diagnostic("phone operation=restore stage=verified versions=\(restoredVersions.joined(separator: ",")) files=\(restored) result=all-content-match")
        return Report(variant: "MobilePhone/TelephonyUI-\(restoredVersions.joined(separator: "+"))", installedFiles: restored,
                      detail: L("Сохранённые оригиналы Телефона восстановлены.", "Saved Phone originals were restored."))
    }

    private func restorePhone(version: String, backupRoot: URL, manifest: BackupManifest, cache: URL, createdDirectory: Bool) throws {
        var directoryStat = stat()
        guard lstat(cache.path, &directoryStat) == 0, (directoryStat.st_mode & S_IFMT) == S_IFDIR,
              fileManager.isWritableFile(atPath: cache.path) else {
            throw ThemeError.phoneAccessDenied("каталог TelephonyUI-\(version) не доступен для записи")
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
                    throw ThemeError.failed("не найдена оригинальная копия Телефона \(name); системные файлы не изменены")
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
                        throw ThemeError.failed("не удалось проверить восстановление Телефона \(name)")
                    }
                } else if before[name] != nil {
                    try fileManager.removeItem(at: target)
                    var removedStat = stat()
                    guard lstat(target.path, &removedStat) != 0, errno == ENOENT else {
                        throw ThemeError.failed("не удалось подтвердить удаление созданного файла Телефона \(name)")
                    }
                }
            }
            try fileManager.removeItem(at: backupRoot)
            var createdFolderRemoved = false
            if manifest.createdDirectory == true || createdDirectory {
                var folderStat = stat()
                if lstat(cache.path, &folderStat) == 0 {
                    if rmdir(cache.path) == 0 {
                        createdFolderRemoved = true
                        Engine.diagnostic("phone operation=restore stage=folder-removed version=TelephonyUI-\(version) path=\(cache.path) result=removed")
                    } else {
                        let code = errno
                        Engine.diagnostic("phone operation=restore stage=folder-removed version=TelephonyUI-\(version) path=\(cache.path) result=kept reason=\(code == ENOTEMPTY ? "not-empty" : "errno-\(code)")")
                    }
                }
            }
            Engine.diagnostic("phone operation=restore stage=verified version=TelephonyUI-\(version) path=\(cache.path) files=\(manifest.touchedNames.count) createdFolderRemoved=\(createdFolderRemoved) result=all-content-match")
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

    /// Returns TelephonyUI-* folder names found in a Caches listing.
    static func telephonyUICacheFolders(in entries: [String]) -> [String] {
        entries.filter { $0.range(of: "^TelephonyUI-[0-9]+$", options: .regularExpression) != nil }
    }

    /// Picks a TelephonyUI folder from a Caches listing, preferring the requested version.
    static func discoverTelephonyUICache(in entries: [String], preferredVersion: String? = nil) -> String? {
        let folders = telephonyUICacheFolders(in: entries)
        if let preferredVersion, folders.contains("TelephonyUI-\(preferredVersion)") {
            return "TelephonyUI-\(preferredVersion)"
        }
        let versions = folders.compactMap { name -> Int? in
            guard name.hasPrefix("TelephonyUI-") else { return nil }
            return Int(name.dropFirst("TelephonyUI-".count))
        }
        guard let highest = versions.max() else { return nil }
        return "TelephonyUI-\(highest)"
    }

    private func accessibleCache(matching version: String, allowOtherVersions: Bool = true) throws -> (URL, GrantOutcome) {
        guard Self.supportedVersions.contains(version) else { throw ThemeError.noCompatibleCache }
        let root = URL(fileURLWithPath: Self.passcodeCacheRoot, isDirectory: true)
        if !Engine.connected { _ = Engine.connect() }
        let preparedCarrier = Engine.prepareCarrier()
        Engine.diagnostic("passcode operation=access stage=carrier source=\(preparedCarrier.source) fpid=\(preparedCarrier.fpid ? "yes" : "no")")
        Engine.diagnostic("passcode operation=access stage=route-selected route=hotd0g path=\(root.appendingPathComponent("TelephonyUI-\(version)").path)")

        var versions = [version]
        if allowOtherVersions {
            versions += Self.supportedVersions.filter { $0 != version }
        }
        var lastError = "Hotd0g не дал доступа к TelephonyUI-\(version)"
        var totalAttempts = 0

        for candidateVersion in versions {
            let candidate = root.appendingPathComponent("TelephonyUI-\(candidateVersion)", isDirectory: true)
            var selectedGrant: GrantOutcome?
            var selectedName = ""

            func attempt(_ name: String, inodeSource: String, grant: GrantOutcome, inspection: DirectoryInspection, requiredResolvedPath: String? = nil) -> Bool {
                let carrier = Engine.carrierStatus()
                var granted = grant.ok && inspection.exists && inspection.isDirectory && inspection.readable && inspection.writable
                if granted, let required = requiredResolvedPath {
                    granted = Self.samePath(grant.resolvedPath, required)
                }
                totalAttempts += 1
                Engine.diagnostic("passcode operation=access stage=variant-\(name) version=\(candidateVersion) inode=\(grant.inode) inodeSource=\(inodeSource) resolved=\(grant.resolvedPath) tokenClass=\(grant.tokenClass) writable=\(inspection.writable) entries=\(inspection.entryCount) errno=\(inspection.listErrno)/\(inspection.statusErrno) granted=\(granted) carrierSource=\(carrier.source) fpid=\(carrier.fpid ? "yes" : "no")")
                if granted, selectedGrant == nil {
                    selectedGrant = grant
                    selectedName = name
                    return true
                }
                if !granted {
                    lastError = "Hotd0g \(name) не дал доступа к \(candidate.path): inode=\(grant.inode), inodeSource=\(inodeSource), stage=\(grant.stage), detail=\(grant.detail), resolved=\(grant.resolvedPath), listErrno=\(inspection.listErrno), statusErrno=\(inspection.statusErrno)"
                }
                return false
            }

            let routeNames = [
                "fid-caches", "fid-library", "fid-mobile", "fid-telephonyui-direct",
                "photos-5dot", "photos-4dot", "photos-6dot",
                "symlink-bookmark", "mobile-documents-library-route",
                "direct-bookmark-fallback", "bookmark-caches-fallback", "bookmark-library-fallback"
            ]
            for routeName in Hotd0gRouteMemory.ordered(routeNames, preferred: Hotd0gRouteMemory.passcodeRoute) {
                if selectedGrant != nil { break }
                let grant: GrantOutcome
                let inodeSource: String
                var requiredResolvedPath: String? = nil
                switch routeName {
                case "fid-caches":
                    inodeSource = "parent-walk"
                    grant = Engine.grantByInode(path: "/private/var/mobile/Library/Caches")
                case "fid-library":
                    inodeSource = "parent-walk"
                    grant = Engine.grantByInode(path: "/private/var/mobile/Library")
                case "fid-mobile":
                    inodeSource = "parent-walk"
                    grant = Engine.grantByInode(path: "/private/var/mobile")
                case "fid-telephonyui-direct":
                    inodeSource = "parent-walk"
                    grant = Engine.grantByInode(path: candidate.path)
                case "photos-5dot", "photos-4dot", "photos-6dot":
                    inodeSource = "photos-provider"
                    let dots = routeName == "photos-5dot" ? 5 : (routeName == "photos-4dot" ? 4 : 6)
                    let item = String(repeating: "../", count: dots) + "Library/Caches/TelephonyUI-\(candidateVersion)"
                    grant = Engine.grantPhotosTraversal(item: item, expectedPath: candidate.path)
                case "symlink-bookmark":
                    inodeSource = "bookmark"
                    let docs = fileManager.urls(for: .documentDirectory, in: .userDomainMask)[0]
                    let linkDir = docs.appendingPathComponent("mounted/PasscodeKeys", isDirectory: true)
                    try? fileManager.createDirectory(at: linkDir, withIntermediateDirectories: true)
                    let link = linkDir.appendingPathComponent("Caches")
                    try? fileManager.removeItem(at: link)
                    try? fileManager.createSymbolicLink(at: link, withDestinationURL: candidate)
                    Engine.diagnostic("passcode operation=access stage=symlink-created link=\(link.path) target=\(candidate.path)")
                    grant = Engine.grant(path: link.path)
                    requiredResolvedPath = candidate.path
                case "mobile-documents-library-route":
                    inodeSource = "library-route"
                    grant = Engine.grantLibraryRoute(path: candidate.path)
                case "direct-bookmark-fallback":
                    inodeSource = "bookmark"
                    grant = Engine.grant(path: candidate.path)
                case "bookmark-caches-fallback":
                    inodeSource = "bookmark"
                    grant = Engine.grant(path: "/private/var/mobile/Library/Caches")
                case "bookmark-library-fallback":
                    inodeSource = "bookmark"
                    grant = Engine.grant(path: "/private/var/mobile/Library")
                default:
                    continue
                }
                let inspection = Engine.inspectDirectory(at: candidate.path)
                if attempt(routeName, inodeSource: inodeSource, grant: grant, inspection: inspection, requiredResolvedPath: requiredResolvedPath) {
                    selectedGrant = grant
                } else {
                    Engine.releaseGrant(handle: grant.handle)
                }
            }

            if let grant = selectedGrant {
                let cachesInspection = Engine.inspectDirectory(at: root.path)
                let found = Self.telephonyUICacheFolders(in: cachesInspection.entries)
                Engine.diagnostic("passcode operation=access stage=cache-discovery path=\(root.path) found=\(found.joined(separator: ",")) chosen=TelephonyUI-\(candidateVersion)")
                Engine.diagnostic("passcode operation=access stage=variant-selection result=granted variant=\(selectedName) version=\(candidateVersion) inode=\(grant.inode) resolved=\(grant.resolvedPath) tokenClass=\(grant.tokenClass)")
                Hotd0gRouteMemory.rememberPasscode(selectedName)
                return (candidate, grant)
            }
        }

        Engine.diagnostic("passcode operation=access stage=variant-selection result=no-access attempts=\(totalAttempts) last=\(lastError)")
        throw ThemeError.accessDenied(lastError)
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

    /// True when NIME holds saved original key files that can be restored.
    func hasSavedOriginals() -> Bool {
        for version in Self.supportedVersions {
            let manifestURL = backupDirectory(for: version).appendingPathComponent("manifest.json")
            guard let data = try? Data(contentsOf: manifestURL),
                  let manifest = try? JSONDecoder().decode(BackupManifest.self, from: data) else { continue }
            if !manifest.touchedNames.isEmpty { return true }
        }
        for version in Self.phoneSupportedVersions {
            let phoneManifest = phoneBackupDirectory(for: version).appendingPathComponent("manifest.json")
            guard let data = try? Data(contentsOf: phoneManifest),
                  let manifest = try? JSONDecoder().decode(BackupManifest.self, from: data) else { continue }
            if !manifest.touchedNames.isEmpty { return true }
        }
        return false
    }

    private func backupDirectory(for version: String) -> URL {
        let support = fileManager.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return support.appendingPathComponent("PasscodeThemeBackups/TelephonyUI-\(version)", isDirectory: true)
    }

    private func phoneBackupDirectory(for version: String) -> URL {
        let support = fileManager.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return support.appendingPathComponent("PasscodeThemeBackups/MobilePhone/TelephonyUI-\(version)", isDirectory: true)
    }

    func loadPayload(archive: URL) throws -> ThemePayload {
        try ZipExtractor.validate(archive: archive, expectedExtension: "passthm")
        let tempRoot = fileManager.temporaryDirectory.appendingPathComponent("nime-passthm-\(UUID().uuidString)", isDirectory: true)
        defer { try? fileManager.removeItem(at: tempRoot) }
        let result = try ZipExtractor.extract(archive: archive, to: tempRoot, expectedExtension: "passthm")
        let archiveName = archive.lastPathComponent
        guard result.extractedCount > 0 else { throw ThemeError.invalidArchive("«\(archiveName)»: архив пуст") }

        var payloads: [String: [String: Data]] = [:]
        var bigMarkers: [String: Bool] = [:]
        for relative in result.entryNames {
            let name = relative.replacingOccurrences(of: "\\", with: "/")
            if name.isEmpty || name.hasSuffix("/") || name.hasPrefix("__MACOSX/") { continue }
            let leafName = (name as NSString).lastPathComponent.lowercased()
            if leafName == ".ds_store" || leafName == "thumbs.db" || leafName == "desktop.ini" || leafName.hasPrefix("._") { continue }
            guard let location = Self.archiveLocation(forRelativePath: name) else {
                throw ThemeError.invalidArchive("«\(archiveName)» → запись «\(name)»: ожидались только файлы TelephonyUI-8, -9 или -10 (в корне архива или в папке CustomPasscodeTheme/)")
            }
            let version = location.version
            let leaf = location.leaf
            if leaf == "_big" || leaf == "_small" {
                let markerURL = tempRoot.appendingPathComponent(name)
                guard ((try? Data(contentsOf: markerURL)) ?? Data()).isEmpty else {
                    throw ThemeError.invalidArchive("«\(archiveName)» → запись «\(name)»: маркер \(leaf) должен быть пустым")
                }
                if leaf == "_big" { bigMarkers[version] = true }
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
        guard let (version, files) = viable.first else {
            throw ThemeError.invalidArchive("«\(archiveName)»: не найдено поддерживаемых PNG")
        }
        if viable.count > 1 {
            Engine.diagnostic("passcode operation=load stage=multi-version versions=\(viable.map { $0.key }.joined(separator: ",")) selected=\(version)")
        }
        return ThemePayload(version: version, files: files, hasBigMarker: bigMarkers[version] ?? false)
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

    private static func isValidPhoneManifest(_ manifest: BackupManifest) -> Bool {
        let touched = Set(manifest.touchedNames)
        let originals = Set(manifest.originalNames)
        return touched.count == manifest.touchedNames.count
            && originals.count == manifest.originalNames.count
            && originals.isSubset(of: touched)
            && manifest.touchedNames.allSatisfy(isSafePhoneTargetName)
            && manifest.originalNames.allSatisfy(isSafePhoneTargetName)
    }

    /// Erosion/GestaltX read the locale prefix from the first existing TelephonyUI cache file.
    /// An empty cache uses ru for Russian locale and other otherwise.
    static func phoneFilePrefix(in entries: [String], fallback: String = PasscodeThemeInstaller.phoneFallbackPrefix()) -> String {
        for name in entries.sorted() where name.lowercased().hasSuffix(".png") {
            let parts = name.split(separator: "-", omittingEmptySubsequences: false).map(String.init)
            guard parts.count >= 2, let prefix = parts.first, !prefix.isEmpty else { continue }
            let key = parts[1]
            if key == "*" || key == "#" || (key.count == 1 && Int(key) != nil) {
                return prefix
            }
        }
        return fallback
    }

    /// Phone cache names include all six Erosion/GestaltX variants (`-hi-*` too).
    static func isSafePhoneTargetName(_ name: String) -> Bool {
        guard !name.contains("/"), !name.contains("\\"), !name.contains("..") else { return false }
        return name.range(of: "^(?:[\\p{L}\\p{N}_]+)?-[0-9#*]-[\\p{L}\\p{N}\\p{M} _+()#*!-]*(?:--(?:white|mask)(?:-bold)?|-hi-(?:white|mask))\\.png$", options: .regularExpression) != nil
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
    private static let imageBasePattern = #"[\p{L}\p{N}\p{M} _+()#*!-]+"#

    /// Real TelephonyUI cache files have no "PasscodeKey-" prefix: they are named
    /// exactly like the archive leaf, e.g. "en-0---white-bold.png" or
    /// "other-0-+--white-bold.png". Only existing cache files are replaced.
    /// Returns the keypad digit (0-9) for a TelephonyUI cache or archive file name.
    static func passcodeDigit(forArchiveImage name: String) -> String? {
        let stem = (name as NSString).deletingPathExtension
        let parts = stem.components(separatedBy: "-")
        for part in parts where part.count == 1 {
            if let value = Int(part), (0...9).contains(value) { return String(value) }
            if part == "*" || part == "#" { return part }
        }
        return nil
    }

    static func targetFileName(forArchiveImage name: String) -> String? {
        guard name.lowercased().hasSuffix(".png"),
              !name.lowercased().hasPrefix("passcodekey-"),
              !name.contains("/"), !name.contains("\\"), !name.contains(".."),
              name.range(of: "^\(imageBasePattern)\\.png$", options: .regularExpression) != nil else { return nil }
        return isSafeTargetName(name) ? name : nil
    }

    static func isPasscodeKeyCacheFile(_ name: String) -> Bool {
        // Accept both the real unprefixed cache name and a legacy prefixed one.
        // Real themes also ship mask layers and unicode/symbol keys such as # and *.
        name.range(of: "^(?:PasscodeKey-)?[\\p{L}\\p{N}]+-[0-9#*]-[\\p{L}\\p{N}\\p{M} _+()#*!-]*--(?:white|mask)(?:-bold)?\\.png$", options: .regularExpression) != nil
    }

    static func isWhiteKeyImage(_ name: String) -> Bool {
        isPasscodeKeyCacheFile(name) && name.lowercased().range(of: "--white(?:-bold)?\\.png$", options: .regularExpression) != nil
    }

    static func isMaskKeyImage(_ name: String) -> Bool {
        isPasscodeKeyCacheFile(name) && name.lowercased().range(of: "--mask(?:-bold)?\\.png$", options: .regularExpression) != nil
    }

    private static func isSafeTargetName(_ name: String) -> Bool {
        isPasscodeKeyCacheFile(name)
    }
}
