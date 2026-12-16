import Foundation

/// Status bar tweak features shown in the "Твики" tab.
enum StatusBarFeature: String, CaseIterable, Identifiable {
    case carrier
    case networkType
    case numericSignal
    case wifiSpeed
    case hideWiFi
    case batteryPercent
    case clockSeconds
    case hideBattery
    case hideBluetooth
    case hideSignal
    case hideFocus

    var id: String { rawValue }
}

/// Which status bar features are real without injection on a given iOS major version.
enum StatusBarAvailability {
    static func isSupported(_ feature: StatusBarFeature, iosMajor: Int) -> Bool {
        guard iosMajor >= 16 else { return false }
        switch feature {
        case .carrier, .networkType, .hideBluetooth, .hideFocus:
            return true
        case .numericSignal, .hideWiFi, .hideBattery, .hideSignal:
            return iosMajor < 27
        case .wifiSpeed, .batteryPercent, .clockSeconds:
            return false
        }
    }

    /// Short reason shown in the row and in the "?" sheet for unsupported items.
    static func unsupportedReason(_ feature: StatusBarFeature, iosMajor: Int) -> String {
        if iosMajor < 16 {
            return "Нужна iOS 16 или новее: на iOS 15 формат файла переопределений статус-бара другой."
        }
        switch feature {
        case .numericSignal:
            return "На iOS 27+ файл StatusBarOverrides.archive не поддерживает числовой уровень сигнала без инъекции."
        case .hideWiFi:
            return "На iOS 27+ скрытие значка Wi-Fi через StatusBarOverrides.archive не поддерживается."
        case .hideBattery:
            return "На iOS 27+ скрытие значка батареи через StatusBarOverrides.archive не поддерживается."
        case .hideSignal:
            return "На iOS 27+ скрытие индикатора сигнала через StatusBarOverrides.archive не поддерживается."
        case .wifiSpeed:
            return "Живая скорость Wi-Fi в реальном времени требует инъекции в SpringBoard: файл переопределений хранит только статичные значения."
        case .batteryPercent:
            return "Живой процент рядом со значком батареи нельзя задать без инъекции: переопределение хранит только фиксированное число или строку. Включи «Аккумулятор → Процент заряда» в настройках iOS — процент показывается внутри значка."
        case .clockSeconds:
            return "Секунды в часах статус-бара требуют инъекции: переопределение может только заменить часы статичной строкой, которая не тикает."
        case .carrier, .networkType, .hideBluetooth, .hideFocus:
            return ""
        }
    }
}

enum StatusBarNetworkType: Int, CaseIterable, Identifiable {
    case fourG = 5
    case lte = 6
    case fiveG = 10

    var id: Int { rawValue }

    var title: String {
        switch self {
        case .fourG: return "4G"
        case .lte: return "LTE"
        case .fiveG: return "5G"
        }
    }
}

struct StatusBarSettings: Codable, Equatable {
    var carrier: String?
    var networkType: Int?
    var numericSignal = false
    var hideWiFi = false
    var hideBattery = false
    var hideBluetooth = false
    var hideSignal = false
    var hideFocus = false

    var isEmpty: Bool {
        let hasCarrier = !(carrier ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        return !hasCarrier && networkType == nil && !numericSignal && !hideWiFi
            && !hideBattery && !hideBluetooth && !hideSignal && !hideFocus
    }

    var activeFeatureCount: Int {
        var count = 0
        if !(carrier ?? "").isEmpty { count += 1 }
        if networkType != nil { count += 1 }
        if numericSignal { count += 1 }
        if hideWiFi { count += 1 }
        if hideBattery { count += 1 }
        if hideBluetooth { count += 1 }
        if hideSignal { count += 1 }
        if hideFocus { count += 1 }
        return count
    }

    func sanitized(for iosMajor: Int) -> StatusBarSettings {
        var value = self
        let trimmed = (carrier ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty || !StatusBarAvailability.isSupported(.carrier, iosMajor: iosMajor) {
            value.carrier = nil
        } else {
            value.carrier = String(trimmed.prefix(64))
        }
        if let type = networkType,
           StatusBarNetworkType(rawValue: type) != nil,
           StatusBarAvailability.isSupported(.networkType, iosMajor: iosMajor) {
            value.networkType = type
        } else {
            value.networkType = nil
        }
        if !StatusBarAvailability.isSupported(.numericSignal, iosMajor: iosMajor) { value.numericSignal = false }
        if !StatusBarAvailability.isSupported(.hideWiFi, iosMajor: iosMajor) { value.hideWiFi = false }
        if !StatusBarAvailability.isSupported(.hideBattery, iosMajor: iosMajor) { value.hideBattery = false }
        if !StatusBarAvailability.isSupported(.hideBluetooth, iosMajor: iosMajor) { value.hideBluetooth = false }
        if !StatusBarAvailability.isSupported(.hideSignal, iosMajor: iosMajor) { value.hideSignal = false }
        if !StatusBarAvailability.isSupported(.hideFocus, iosMajor: iosMajor) { value.hideFocus = false }
        return value
    }
}

enum StatusBarError: LocalizedError {
    case accessDenied(String)
    case invalidPath(String)
    case encodeFailed
    case writeFailed(String)
    case restoreFailed(String)
    case stateFailed(String)

    var errorDescription: String? {
        switch self {
        case .accessDenied(let detail):
            return "Нет доступа Hotd0g к настройкам статус-бара SpringBoard: \(detail)"
        case .invalidPath(let path):
            return "Путь вне папки SpringBoard, запись остановлена: \(path)"
        case .encodeFailed:
            return "Не удалось собрать данные переопределений статус-бара."
        case .writeFailed(let detail):
            return "Не удалось записать настройки статус-бара: \(detail)"
        case .restoreFailed(let detail):
            return "Не удалось вернуть оригинал статус-бара: \(detail)"
        case .stateFailed(let detail):
            return "Не удалось сохранить состояние твика: \(detail)"
        }
    }
}

/// Classic iOS 16-26 `statusBarOverrides` binary struct codec.
enum StatusBarClassicCodec {
    static var expectedSize: Int { Int(NIMEStatusBarOverridesSize()) }

    static func build(baseline: Data?, settings: StatusBarSettings, iosMajor: Int) -> Data {
        let active = settings.sanitized(for: iosMajor)
        var config = NIMEStatusBarConfig()
        if let carrier = active.carrier, !carrier.isEmpty {
            config.overrideCarrier = 1
        }
        if let type = active.networkType {
            config.overrideNetworkType = 1
            config.networkType = UInt32(type)
        }
        if active.numericSignal { config.displayNumericSignal = 1 }
        if active.hideWiFi { config.hideWiFi = 1 }
        if active.hideBattery { config.hideBattery = 1 }
        if active.hideBluetooth { config.hideBluetooth = 1 }
        if active.hideSignal { config.hideSignal = 1 }
        if active.hideFocus { config.hideFocus = 1 }
        return NIMEStatusBarOverridesData(baseline, config, active.carrier) as Data
    }

    static func describe(_ data: Data) -> [String: Any] {
        let raw = NIMEStatusBarDescribe(data)
        return raw as? [String: Any] ?? [:]
    }
}

struct StatusBarReport {
    let settings: StatusBarSettings
    let writtenBytes: Int
    let restoredFiles: Int
    let usedArchive: Bool
}

/// Reads, writes and reverts the SpringBoard status bar override file through Hotd0g.
final class StatusBarStore {
    static let tweakID = "statusbar"
    static let itemID = "overrides"
    static let springBoardDirectory = "/private/var/mobile/Library/SpringBoard"
    static let classicPath = "/private/var/mobile/Library/SpringBoard/statusBarOverrides"
    static let archivePath = "/private/var/mobile/Library/SpringBoard/StatusBarOverrides.archive"

    let backupStore: TweakBackupStore
    let iosMajor: Int
    let classicPath: String
    let archivePath: String
    let stateURL: URL
    let usesGrants: Bool

    static var defaultStateURL: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("NIMEStatusBarState.json", isDirectory: false)
    }

    init(backupStore: TweakBackupStore = TweakBackupStore(),
         iosMajor: Int = ProcessInfo.processInfo.operatingSystemVersion.majorVersion,
         classicPath: String = StatusBarStore.classicPath,
         archivePath: String = StatusBarStore.archivePath,
         stateURL: URL? = nil,
         usesGrants: Bool = true) {
        self.backupStore = backupStore
        self.iosMajor = iosMajor
        self.classicPath = classicPath
        self.archivePath = archivePath
        self.stateURL = stateURL ?? Self.defaultStateURL
        self.usesGrants = usesGrants
    }

    var usesArchive: Bool { iosMajor >= 27 }
    var activePath: String { usesArchive ? archivePath : classicPath }

    func isSupported(_ feature: StatusBarFeature) -> Bool {
        StatusBarAvailability.isSupported(feature, iosMajor: iosMajor)
    }

    func loadSettings() -> StatusBarSettings {
        guard let data = try? Data(contentsOf: stateURL),
              let decoded = try? JSONDecoder().decode(StatusBarSettings.self, from: data) else {
            return StatusBarSettings()
        }
        return decoded.sanitized(for: iosMajor)
    }

    func hasBackup() -> Bool {
        backupStore.hasBackup(tweakID: Self.tweakID, itemID: Self.itemID)
    }

    @discardableResult
    func apply(_ desired: StatusBarSettings) throws -> StatusBarReport {
        let normalized = desired.sanitized(for: iosMajor)
        if normalized.isEmpty {
            let restored = try revertAll()
            return StatusBarReport(settings: StatusBarSettings(), writtenBytes: 0,
                                   restoredFiles: restored, usedArchive: usesArchive)
        }
        return try withAccess { path in
            let previous = try TweakSystemFile.readOptional(atPath: path)
            do {
                try backupStore.captureIfNeeded(tweakID: Self.tweakID, itemID: Self.itemID,
                                                targetPath: path, original: previous)
            } catch {
                throw StatusBarError.writeFailed("не удалось сохранить оригинал в бэкап: \(error.localizedDescription)")
            }
            let baseline: Data?
            if usesArchive {
                baseline = nil
            } else {
                do {
                    baseline = try backupStore.originalData(tweakID: Self.tweakID, itemID: Self.itemID, targetPath: path)
                } catch {
                    throw StatusBarError.writeFailed("не удалось прочитать сохранённый оригинал: \(error.localizedDescription)")
                }
            }

            let payload: Data
            if usesArchive {
                guard let archive = StatusBarArchiveBuilder.data(from: normalized) else {
                    throw StatusBarError.encodeFailed
                }
                payload = archive
            } else {
                payload = StatusBarClassicCodec.build(baseline: baseline, settings: normalized, iosMajor: iosMajor)
            }
            guard !payload.isEmpty else { throw StatusBarError.encodeFailed }

            do {
                try TweakSystemFile.writeVerified(payload, toPath: path)
            } catch {
                let rollback = restorePrevious(previous, atPath: path)
                throw StatusBarError.writeFailed("\(error.localizedDescription). \(rollback)")
            }

            do {
                try saveSettings(normalized)
            } catch {
                let rollback = restorePrevious(previous, atPath: path)
                throw StatusBarError.stateFailed("\(error.localizedDescription). \(rollback)")
            }

            Engine.diagnostic("tweaks statusbar operation=apply path=\(path) bytes=\(payload.count) features=\(normalized.activeFeatureCount) result=verified")
            return StatusBarReport(settings: normalized, writtenBytes: payload.count,
                                   restoredFiles: 0, usedArchive: usesArchive)
        }
    }

    @discardableResult
    func revertAll() throws -> Int {
        try withAccess { _ in
            guard hasBackup() else {
                try saveSettings(StatusBarSettings())
                return 0
            }
            do {
                let restored = try backupStore.restore(tweakID: Self.tweakID, itemID: Self.itemID)
                try saveSettings(StatusBarSettings())
                Engine.diagnostic("tweaks statusbar operation=restore files=\(restored) result=verified")
                return restored
            } catch {
                throw StatusBarError.restoreFailed(error.localizedDescription)
            }
        }
    }

    private func restorePrevious(_ previous: Data?, atPath path: String) -> String {
        do {
            if let previous {
                try TweakSystemFile.writeVerified(previous, toPath: path)
            } else {
                try TweakSystemFile.removeIfExists(atPath: path)
            }
            return "Файл возвращён как был."
        } catch {
            return "Не удалось вернуть файл как был: \(error.localizedDescription)"
        }
    }

    private func saveSettings(_ settings: StatusBarSettings) throws {
        do {
            let directory = stateURL.deletingLastPathComponent()
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            let data = try JSONEncoder().encode(settings)
            try data.write(to: stateURL, options: .atomic)
        } catch {
            throw StatusBarError.stateFailed(error.localizedDescription)
        }
    }

    // MARK: - Hotd0g access

    private func withAccess<T>(_ body: (String) throws -> T) throws -> T {
        let path = activePath
        if !usesGrants {
            return try body(path)
        }
        guard path.hasPrefix(Self.springBoardDirectory + "/"),
              path == Self.classicPath || path == Self.archivePath else {
            throw StatusBarError.invalidPath(path)
        }
        if !Engine.connected { _ = Engine.connect() }
        var handles: [Int64] = []
        defer {
            for handle in handles where handle >= 0 {
                Engine.releaseGrant(handle: handle)
            }
        }
        let directory = (path as NSString).deletingLastPathComponent
        let candidates = [path, directory, "/private/var/mobile/Library"]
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
            throw StatusBarError.accessDenied(details.joined(separator: " | "))
        }
        return try body(path)
    }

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
}
