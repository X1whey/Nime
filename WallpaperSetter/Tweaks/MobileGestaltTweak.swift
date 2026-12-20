import SwiftUI
import Foundation
import CoreFoundation

enum MGValueKind: String, CaseIterable, Identifiable {
    case string = "String"
    case integer = "Integer"
    case real = "Real"
    case boolean = "Boolean"
    case data = "Data"
    case date = "Date"
    case array = "Array"
    case dictionary = "Dictionary"

    var id: String { rawValue }

    var title: String {
        switch self {
        case .string: return L("Строка", "String")
        case .integer: return L("Целое", "Integer")
        case .real: return L("Дробное", "Real")
        case .boolean: return L("Да / Нет", "Boolean")
        case .data: return L("Данные (Base64)", "Data (Base64)")
        case .date: return L("Дата (ISO 8601)", "Date (ISO 8601)")
        case .array: return L("Массив (XML plist)", "Array (XML plist)")
        case .dictionary: return L("Словарь (XML plist)", "Dictionary (XML plist)")
        }
    }

    static func detect(_ value: Any) -> MGValueKind {
        if let number = value as? NSNumber {
            if CFGetTypeID(number) == CFBooleanGetTypeID() { return .boolean }
            let objCType = String(cString: number.objCType)
            return (objCType == "f" || objCType == "d") ? .real : .integer
        }
        if value is Date { return .date }
        if value is Data { return .data }
        if value is [String: Any] { return .dictionary }
        if value is [Any] { return .array }
        return .string
    }

    func parse(_ text: String) throws -> Any {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        switch self {
        case .string:
            return text
        case .integer:
            if let value = Int64(trimmed) { return NSNumber(value: value) }
            guard let value = UInt64(trimmed) else {
                throw MobileGestaltError.invalidValue(L("Введи целое число.", "Enter a whole number."))
            }
            return NSNumber(value: value)
        case .real:
            guard let value = Double(trimmed), value.isFinite else {
                throw MobileGestaltError.invalidValue(L("Введи конечное дробное число.", "Enter a finite decimal number."))
            }
            return NSNumber(value: value)
        case .boolean:
            switch trimmed.lowercased() {
            case "true", "1", "да", "yes": return NSNumber(value: true)
            case "false", "0", "нет", "no": return NSNumber(value: false)
            default:
                throw MobileGestaltError.invalidValue(L("Используй true или false.", "Use true or false."))
            }
        case .date:
            let pattern = #"^[0-9]{4}-[0-9]{2}-[0-9]{2}[Tt][0-9]{2}:[0-9]{2}:[0-9]{2}(?:\.[0-9]+)?(?:[Zz]|[+-][0-9]{2}:?[0-9]{2})$"#
            guard trimmed.range(of: pattern, options: .regularExpression) != nil else {
                throw MobileGestaltError.invalidValue(L("Введи дату ISO 8601, например 2026-11-09T12:00:00Z.", "Enter an ISO 8601 date, for example 2026-11-09T12:00:00Z."))
            }
            let formatter = ISO8601DateFormatter()
            formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
            if let value = formatter.date(from: trimmed) { return value }
            formatter.formatOptions = [.withInternetDateTime]
            guard let value = formatter.date(from: trimmed) else {
                throw MobileGestaltError.invalidValue(L("Введи дату ISO 8601, например 2026-11-09T12:00:00Z.", "Enter an ISO 8601 date, for example 2026-11-09T12:00:00Z."))
            }
            return value
        case .data:
            guard let value = Data(base64Encoded: trimmed.filter { !$0.isWhitespace }) else {
                throw MobileGestaltError.invalidValue(L("Введи корректные данные Base64.", "Enter valid Base64 data."))
            }
            return value
        case .array, .dictionary:
            let xml = "<?xml version=\"1.0\" encoding=\"UTF-8\"?><plist version=\"1.0\">\(text)</plist>"
            guard let value = try? PropertyListSerialization.propertyList(from: Data(xml.utf8), options: [], format: nil),
                  (self == .array && value is [Any]) || (self == .dictionary && value is [String: Any]) else {
                throw MobileGestaltError.invalidValue(L("Введи XML-фрагмент plist нужного типа.", "Enter an XML plist fragment of the selected type."))
            }
            return value
        }
    }

    func text(for value: Any) -> String { Self.text(for: value) }

    static func text(for value: Any) -> String {
        let kind = detect(value)
        switch kind {
        case .boolean:
            return (value as? NSNumber)?.boolValue == true ? "true" : "false"
        case .date:
            let formatter = ISO8601DateFormatter()
            formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
            return (value as? Date).map { formatter.string(from: $0) } ?? ""
        case .data:
            return (value as? Data)?.base64EncodedString() ?? ""
        case .array, .dictionary:
            guard let data = try? PropertyListSerialization.data(fromPropertyList: value, format: .xml, options: 0),
                  let xml = String(data: data, encoding: .utf8),
                  let start = xml.range(of: "<plist version=\"1.0\">"),
                  let end = xml.range(of: "</plist>", options: .backwards) else { return "" }
            return String(xml[start.upperBound..<end.lowerBound]).trimmingCharacters(in: .whitespacesAndNewlines)
        default:
            return String(describing: value)
        }
    }

    static func compactPreview(for value: Any) -> String {
        let text = Self.text(for: value).replacingOccurrences(of: "\n", with: " ")
        return text.count > 64 ? String(text.prefix(64)) + "…" : text
    }
}

struct MobileGestaltJournalEntry: Codable, Equatable, Identifiable {
    let id: String
    let key: String
    let oldText: String
    let newText: String
    let date: Date

    var kind: String {
        let text = newText.isEmpty ? oldText : newText
        if text == "true" || text == "false" { return "Boolean" }
        if Int64(text) != nil { return "Integer" }
        if Double(text) != nil { return "Real" }
        if text.hasPrefix("<") { return "Collection" }
        return "Text"
    }
}

struct MobileGestaltRegionPreset: Identifiable, Equatable {
    let id: String
    let title: String
    let code: String
    let info: String

    static let all: [MobileGestaltRegionPreset] = [
        MobileGestaltRegionPreset(id: "US", title: "США (LL/A)", code: "LL", info: "LL/A"),
        MobileGestaltRegionPreset(id: "HK", title: "Гонконг (ZA/A)", code: "ZA", info: "ZA/A"),
        MobileGestaltRegionPreset(id: "JP", title: "Япония (J/A)", code: "J", info: "J/A"),
        MobileGestaltRegionPreset(id: "CN", title: "Китай (CH/A)", code: "CH", info: "CH/A"),
        MobileGestaltRegionPreset(id: "TW", title: "Тайвань (TA/A)", code: "TA", info: "TA/A"),
        MobileGestaltRegionPreset(id: "UK", title: "Великобритания (B/A)", code: "B", info: "B/A"),
        MobileGestaltRegionPreset(id: "CA", title: "Канада (C/A)", code: "C", info: "C/A")
    ]
}

struct MobileGestaltFlagPreset: Identifiable, Equatable {
    let id: String
    let key: String
    let title: String
    let value: NSNumber

    static let all: [MobileGestaltFlagPreset] = [
        MobileGestaltFlagPreset(id: "parallax-off", key: MobileGestaltKeys.parallax, title: L("Выключить параллакс обоев", "Disable wallpaper parallax"), value: NSNumber(value: 0)),
        MobileGestaltFlagPreset(id: "parallax-on", key: MobileGestaltKeys.parallax, title: L("Включить параллакс обоев", "Enable wallpaper parallax"), value: NSNumber(value: 1)),
        MobileGestaltFlagPreset(id: "hdr-on", key: MobileGestaltKeys.hdrPhoto, title: L("Включить HDR-фото", "Enable HDR Photo Display"), value: NSNumber(value: 1)),
        MobileGestaltFlagPreset(id: "island-on", key: MobileGestaltKeys.dynamicIsland, title: L("Включить Dynamic Island", "Enable Dynamic Island"), value: NSNumber(value: 1))
    ]
}

enum MobileGestaltKeys {
    static let devicePath = "/private/var/containers/Shared/SystemGroup/systemgroup.com.apple.mobilegestaltcache/Library/Caches/com.apple.MobileGestalt.plist"
    static let artwork = "oPeik/9e8lQWMszEjbPzng"
    static let regionCode = "h63QSdBCiT/z0WU6rdQv6Q"
    static let regionInfo = "zHeENZu+wbg7PUprwNwBWg"
    static let legacyRegionInfo = "yK+xavymRGZ3xWc1tb8XDg"
    static let parallax = "UIParallaxCapability"
    static let hdrPhoto = "a1r7npIrhXsZ7SmKRKC1eA"
    static let dynamicIsland = "YlEtTtHlNesRBMal1CqRaA"
}

enum MobileGestaltError: LocalizedError {
    case unsafeField(String)
    case invalidValue(String)
    case invalidPlist
    case noBackup
    case accessDenied(String)
    case writeFailed(String)
    case restoreFailed(String)

    var errorDescription: String? {
        switch self {
        case .unsafeField(let key):
            return L("Поле «\(key)» не входит в список безопасных и доступно только для просмотра.", "The field \(key) is not in the safe list and is read-only.")
        case .invalidValue(let detail):
            return detail
        case .invalidPlist:
            return L("Файл MobileGestalt.plist повреждён или не содержит CacheExtra.", "MobileGestalt.plist is damaged or has no CacheExtra.")
        case .noBackup:
            return L("Сохранённой резервной копии MobileGestalt нет.", "There is no saved MobileGestalt backup.")
        case .accessDenied(let detail):
            return L("Нет доступа Hotd0g к MobileGestalt: \(detail)", "Hotd0g has no access to MobileGestalt: \(detail)")
        case .writeFailed(let detail):
            return L("Не удалось записать MobileGestalt: \(detail)", "Could not write MobileGestalt: \(detail)")
        case .restoreFailed(let detail):
            return L("Не удалось вернуть MobileGestalt: \(detail)", "Could not restore MobileGestalt: \(detail)")
        }
    }
}

/// Edits only allowlisted, non-identifying CacheExtra fields with a byte backup and a per-field journal.
final class MobileGestaltStore {
    static let tweakID = "mobilegestalt"
    static let itemID = "cache"

    /// Safe, non-identifying fields. Hardware model, board, CPU, Face ID and unique IDs are never editable.
    static let safeKeys: Set<String> = [
        MobileGestaltKeys.artwork,
        MobileGestaltKeys.regionCode,
        MobileGestaltKeys.regionInfo,
        MobileGestaltKeys.legacyRegionInfo,
        MobileGestaltKeys.parallax,
        MobileGestaltKeys.hdrPhoto,
        MobileGestaltKeys.dynamicIsland
    ]

    let plistPath: String
    let backupStore: TweakBackupStore
    let stateURL: URL
    let usesGrants: Bool

    static var defaultStateURL: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("NIMEMobileGestaltJournal.json", isDirectory: false)
    }

    init(plistPath: String = MobileGestaltKeys.devicePath,
         backupStore: TweakBackupStore = TweakBackupStore(),
         stateURL: URL? = nil,
         usesGrants: Bool = true) {
        self.plistPath = plistPath
        self.backupStore = backupStore
        self.stateURL = stateURL ?? Self.defaultStateURL
        self.usesGrants = usesGrants
    }

    static func isSafeField(_ key: String) -> Bool {
        safeKeys.contains(key)
    }

    static func filterKeys(_ keys: [String], query: String) -> [String] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let sorted = keys.sorted()
        guard !trimmed.isEmpty else { return sorted }
        return sorted.filter { $0.lowercased().contains(trimmed) }
    }

    func hasBackup() -> Bool {
        backupStore.hasBackup(tweakID: Self.tweakID, itemID: Self.itemID)
    }

    func loadJournal() -> [MobileGestaltJournalEntry] {
        guard let data = try? Data(contentsOf: stateURL),
              let list = try? JSONDecoder().decode([MobileGestaltJournalEntry].self, from: data) else {
            return []
        }
        return list
    }

    private func saveJournal(_ list: [MobileGestaltJournalEntry]) throws {
        do {
            try FileManager.default.createDirectory(at: stateURL.deletingLastPathComponent(), withIntermediateDirectories: true)
            let data = try JSONEncoder().encode(list)
            try data.write(to: stateURL, options: .atomic)
        } catch {
            throw MobileGestaltError.writeFailed(error.localizedDescription)
        }
    }

    private func parseRoot(_ data: Data) throws -> (root: [String: Any], format: PropertyListSerialization.PropertyListFormat) {
        var format = PropertyListSerialization.PropertyListFormat.binary
        guard let object = try? PropertyListSerialization.propertyList(from: data, options: [], format: &format),
              let root = object as? [String: Any],
              root["CacheExtra"] is [String: Any] else {
            throw MobileGestaltError.invalidPlist
        }
        return (root, format)
    }

    func loadCacheExtra() throws -> [String: Any] {
        try withAccess { path in
            guard let data = try TweakSystemFile.readOptional(atPath: path) else {
                throw MobileGestaltError.invalidPlist
            }
            let parsed = try parseRoot(data)
            return parsed.root["CacheExtra"] as? [String: Any] ?? [:]
        }
    }

    func originalCacheExtra() throws -> [String: Any]? {
        guard let entry = try? backupStore.entry(tweakID: Self.tweakID, itemID: Self.itemID, targetPath: plistPath),
              entry.existed else { return nil }
        guard let data = try backupStore.originalData(tweakID: Self.tweakID, itemID: Self.itemID, targetPath: plistPath) else {
            throw MobileGestaltError.noBackup
        }
        let parsed = try parseRoot(data)
        return parsed.root["CacheExtra"] as? [String: Any] ?? [:]
    }

    /// Writes one allowlisted field. The original plist is backed up once before the first write.
    @discardableResult
    func updateField(key: String, value: Any) throws -> MobileGestaltJournalEntry {
        guard Self.isSafeField(key) else { throw MobileGestaltError.unsafeField(key) }
        return try withAccess { path in
            guard let previous = try TweakSystemFile.readOptional(atPath: path) else {
                throw MobileGestaltError.invalidPlist
            }
            do {
                try backupStore.captureIfNeeded(tweakID: Self.tweakID, itemID: Self.itemID,
                                                targetPath: path, original: previous)
            } catch {
                throw MobileGestaltError.writeFailed(L("не удалось сохранить оригинал: \(error.localizedDescription)", "could not save the original: \(error.localizedDescription)"))
            }
            let parsed = try parseRoot(previous)
            var extra = parsed.root["CacheExtra"] as? [String: Any] ?? [:]
            let oldValue = extra[key]
            let oldText = oldValue.map { MGValueKind.text(for: $0) } ?? ""
            extra[key] = value
            var root = parsed.root
            root["CacheExtra"] = extra
            let payload: Data
            do {
                payload = try PropertyListSerialization.data(fromPropertyList: root, format: parsed.format, options: 0)
            } catch {
                throw MobileGestaltError.writeFailed(error.localizedDescription)
            }
            do {
                try TweakSystemFile.writeVerified(payload, toPath: path)
            } catch {
                throw MobileGestaltError.writeFailed(error.localizedDescription)
            }
            let entry = MobileGestaltJournalEntry(id: UUID().uuidString, key: key, oldText: oldText,
                                                  newText: MGValueKind.text(for: value), date: Date())
            var journal = loadJournal()
            journal.append(entry)
            try saveJournal(journal)
            Engine.diagnostic("mobilegestalt operation=update key=\(key) kind=\(MGValueKind.detect(value).rawValue) bytes=\(payload.count) result=verified")
            return entry
        }
    }

    /// Restores the value of one key from the saved original backup.
    func rollbackField(key: String) throws {
        guard Self.isSafeField(key) else { throw MobileGestaltError.unsafeField(key) }
        try withAccess { path in
            guard let originalExtra = try originalCacheExtra() else {
                throw MobileGestaltError.noBackup
            }
            guard let current = try TweakSystemFile.readOptional(atPath: path) else {
                throw MobileGestaltError.invalidPlist
            }
            let parsed = try parseRoot(current)
            var extra = parsed.root["CacheExtra"] as? [String: Any] ?? [:]
            let currentValue = extra[key]
            let currentText = currentValue.map { MGValueKind.text(for: $0) } ?? ""
            if let originalValue = originalExtra[key] {
                extra[key] = originalValue
            } else {
                extra.removeValue(forKey: key)
            }
            var root = parsed.root
            root["CacheExtra"] = extra
            let payload: Data
            do {
                payload = try PropertyListSerialization.data(fromPropertyList: root, format: parsed.format, options: 0)
            } catch {
                throw MobileGestaltError.writeFailed(error.localizedDescription)
            }
            do {
                try TweakSystemFile.writeVerified(payload, toPath: path)
            } catch {
                throw MobileGestaltError.restoreFailed(error.localizedDescription)
            }
            let restoredText = originalExtra[key].map { MGValueKind.text(for: $0) } ?? ""
            let entry = MobileGestaltJournalEntry(id: UUID().uuidString, key: key, oldText: currentText,
                                                  newText: restoredText, date: Date())
            var journal = loadJournal()
            journal.append(entry)
            try saveJournal(journal)
        }
    }

    /// Restores the whole MobileGestalt plist from the byte backup and clears the journal.
    @discardableResult
    func rollbackAll() throws -> Int {
        try withAccess { _ in
            guard hasBackup() else { throw MobileGestaltError.noBackup }
            let restored: Int
            do {
                restored = try backupStore.restore(tweakID: Self.tweakID, itemID: Self.itemID)
            } catch {
                throw MobileGestaltError.restoreFailed(error.localizedDescription)
            }
            try saveJournal([])
            Engine.diagnostic("mobilegestalt operation=rollback-all files=\(restored) result=verified")
            return restored
        }
    }

    // MARK: - Hotd0g access

    private func withAccess<T>(_ body: (String) throws -> T) throws -> T {
        let path = plistPath
        if !usesGrants { return try body(path) }
        if !Engine.connected { _ = Engine.connect() }
        let directory = (path as NSString).deletingLastPathComponent
        let allowedPrefixes = [
            "/private/var/containers/Shared/SystemGroup/systemgroup.com.apple.mobilegestaltcache/",
            "/private/var/mobile/Library/"
        ]
        guard allowedPrefixes.contains(where: { path.hasPrefix($0) }) else {
            throw MobileGestaltError.accessDenied(L("путь вне разрешённой области: \(path)", "path outside the allowed area: \(path)"))
        }
        var handles: [Int64] = []
        defer {
            for handle in handles where handle >= 0 { Engine.releaseGrant(handle: handle) }
        }
        var details: [String] = []
        var granted = false
        for candidate in [path, directory] {
            let direct = Engine.grant(path: candidate)
            if direct.ok {
                if direct.handle >= 0 { handles.append(direct.handle) }
                granted = true
                break
            }
            if direct.handle >= 0 { Engine.releaseGrant(handle: direct.handle) }
            details.append("bookmark \(candidate): \(direct.detail)")
            let inode = Engine.grantByInode(path: candidate)
            if inode.ok {
                if inode.handle >= 0 { handles.append(inode.handle) }
                granted = true
                break
            }
            if inode.handle >= 0 { Engine.releaseGrant(handle: inode.handle) }
            details.append("inode \(candidate): \(inode.detail)")
        }
        guard granted else {
            throw MobileGestaltError.accessDenied(details.joined(separator: " | "))
        }
        return try body(path)
    }
}

struct MobileGestaltEditTarget: Identifiable {
    let id = UUID()
    let key: String
    let kind: MGValueKind
    let text: String
}

final class MobileGestaltModel: ObservableObject {
    @Published var fields: [String: Any] = [:]
    @Published var keys: [String] = []
    @Published var query = ""
    @Published var journal: [MobileGestaltJournalEntry] = []
    @Published var message: String?
    @Published var messageIsError = false
    @Published var busy = false
    @Published var hasBackup = false
    @Published var editTarget: MobileGestaltEditTarget?
    @Published var pendingRegion: MobileGestaltRegionPreset?
    @Published var pendingFlag: MobileGestaltFlagPreset?
    @Published var showRollbackAllConfirmation = false

    let store: MobileGestaltStore

    init(store: MobileGestaltStore = MobileGestaltStore()) {
        self.store = store
    }

    var filteredKeys: [String] {
        MobileGestaltStore.filterKeys(keys, query: query)
    }

    func load() {
        guard !busy else { return }
        busy = true
        message = nil
        DispatchQueue.global(qos: .userInitiated).async {
            let result = Result { try self.store.loadCacheExtra() }
            let journal = self.store.loadJournal()
            let backup = self.store.hasBackup()
            DispatchQueue.main.async {
                self.busy = false
                self.journal = journal
                self.hasBackup = backup
                switch result {
                case .success(let extra):
                    self.fields = extra
                    self.keys = extra.keys.sorted()
                    self.message = L("Полей CacheExtra: \(extra.count). Редактировать можно только безопасные поля, остальные открыты для просмотра.", "CacheExtra fields: \(extra.count). Only safe fields are editable; the rest are read-only.")
                    self.messageIsError = false
                case .failure(let error):
                    self.fields = [:]
                    self.keys = []
                    self.message = error.localizedDescription
                    self.messageIsError = true
                }
            }
        }
    }

    func beginEdit(key: String) {
        let value = fields[key]
        let kind = value.map { MGValueKind.detect($0) } ?? .string
        let text = value.map { MGValueKind.text(for: $0) } ?? ""
        editTarget = MobileGestaltEditTarget(key: key, kind: kind, text: text)
    }

    func save(key: String, kind: MGValueKind, text: String) {
        guard !busy, MobileGestaltStore.isSafeField(key) else {
            message = MobileGestaltError.unsafeField(key).localizedDescription
            messageIsError = true
            return
        }
        let value: Any
        do {
            value = try kind.parse(text)
        } catch {
            message = error.localizedDescription
            messageIsError = true
            return
        }
        busy = true
        DispatchQueue.global(qos: .userInitiated).async {
            let result = Result { try self.store.updateField(key: key, value: value) }
            DispatchQueue.main.async {
                self.busy = false
                switch result {
                case .success:
                    self.editTarget = nil
                    self.message = L("Поле «\(key)» сохранено и проверено чтением. Оригинал сохранён в бэкапе NIME.", "Field \(key) saved and verified by reading. The original is stored in the NIME backup.")
                    self.messageIsError = false
                    TweakOperationLog.shared.append("MobileGestalt: изменено поле \(key)")
                    self.reloadFieldsOnly()
                case .failure(let error):
                    self.message = error.localizedDescription
                    self.messageIsError = true
                    TweakOperationLog.shared.append("MobileGestalt: ошибка — \(error.localizedDescription)")
                }
            }
        }
    }

    private func reloadFieldsOnly() {
        DispatchQueue.global(qos: .userInitiated).async {
            let result = Result { try self.store.loadCacheExtra() }
            let journal = self.store.loadJournal()
            let backup = self.store.hasBackup()
            DispatchQueue.main.async {
                if case .success(let extra) = result {
                    self.fields = extra
                    self.keys = extra.keys.sorted()
                }
                self.journal = journal
                self.hasBackup = backup
            }
        }
    }

    func rollback(key: String) {
        guard !busy else { return }
        busy = true
        DispatchQueue.global(qos: .userInitiated).async {
            let result = Result { try self.store.rollbackField(key: key) }
            DispatchQueue.main.async {
                self.busy = false
                switch result {
                case .success:
                    self.message = L("Поле «\(key)» возвращено к оригиналу.", "Field \(key) restored to the original.")
                    self.messageIsError = false
                    TweakOperationLog.shared.append("MobileGestalt: откат поля \(key)")
                    self.reloadFieldsOnly()
                case .failure(let error):
                    self.message = error.localizedDescription
                    self.messageIsError = true
                }
            }
        }
    }

    func rollbackAll() {
        guard !busy else { return }
        busy = true
        DispatchQueue.global(qos: .userInitiated).async {
            let result = Result { try self.store.rollbackAll() }
            DispatchQueue.main.async {
                self.busy = false
                switch result {
                case .success(let restored):
                    self.journal = []
                    self.message = L("Полный откат выполнен: оригинал восстановлен байт в байт (файлов: \(restored)). Журнал очищен.", "Full rollback done: the original was restored byte for byte (files: \(restored)). Journal cleared.")
                    self.messageIsError = false
                    TweakOperationLog.shared.append("MobileGestalt: полный откат (файлов \(restored))")
                    self.reloadFieldsOnly()
                case .failure(let error):
                    self.message = error.localizedDescription
                    self.messageIsError = true
                }
            }
        }
    }

    func confirmRegion() {
        guard let preset = pendingRegion, !busy else { return }
        pendingRegion = nil
        busy = true
        DispatchQueue.global(qos: .userInitiated).async {
            let result = Result { () -> Void in
                _ = try self.store.updateField(key: MobileGestaltKeys.regionCode, value: preset.code)
                let original = (try? self.store.originalCacheExtra()) ?? self.fields
                let infoKeys = [MobileGestaltKeys.regionInfo, MobileGestaltKeys.legacyRegionInfo]
                let present = infoKeys.filter { original[$0] != nil || self.fields[$0] != nil }
                for key in present.isEmpty ? [MobileGestaltKeys.regionInfo] : present {
                    _ = try self.store.updateField(key: key, value: preset.info)
                }
            }
            DispatchQueue.main.async {
                self.busy = false
                switch result {
                case .success:
                    self.message = L("Пресет региона «\(preset.title)» записан. Для применения может понадобиться перезагрузка. Откат доступен в журнале.", "Region preset \(preset.title) written. A restart may be needed to apply it. Rollback is available in the journal.")
                    self.messageIsError = false
                    TweakOperationLog.shared.append("MobileGestalt: регион \(preset.id)")
                    self.reloadFieldsOnly()
                case .failure(let error):
                    self.message = error.localizedDescription
                    self.messageIsError = true
                }
            }
        }
    }

    func confirmFlag() {
        guard let preset = pendingFlag, !busy else { return }
        pendingFlag = nil
        busy = true
        DispatchQueue.global(qos: .userInitiated).async {
            let result = Result { try self.store.updateField(key: preset.key, value: preset.value) }
            DispatchQueue.main.async {
                self.busy = false
                switch result {
                case .success:
                    self.message = L("Флаг «\(preset.title)» записан. Может понадобиться перезагрузка. Откат доступен в журнале.", "Flag \(preset.title) written. A restart may be needed. Rollback is available in the journal.")
                    self.messageIsError = false
                    TweakOperationLog.shared.append("MobileGestalt: флаг \(preset.id)")
                    self.reloadFieldsOnly()
                case .failure(let error):
                    self.message = error.localizedDescription
                    self.messageIsError = true
                }
            }
        }
    }
}

struct MobileGestaltView: View {
    let onClose: () -> Void

    @EnvironmentObject private var themeManager: ThemeManager
    @Environment(\.colorScheme) private var colorScheme
    @StateObject private var model = MobileGestaltModel()

    private var accentColor: Color { themeManager.accentColor }
    private var readableAccentText: Color { NIMEReadableTextColor.foreground(for: colorScheme) }

    var body: some View {
        TweakSheetScaffold(title: L("MobileGestalt", "MobileGestalt"),
                           subtitle: L("Просмотр и безопасное редактирование CacheExtra", "View and safe editing of CacheExtra"),
                           info: TweakCatalog.mobileGestaltInfo,
                           identifier: "mobilegestalt-editor",
                           onClose: onClose) {
            TweakWarningBlock(text: L("Face ID, модель, плата, CPU и уникальные идентификаторы не редактируются. Меняй только безопасные поля и пресеты региона или флагов. Перед первой записью оригинал plist сохраняется в NIME, каждое изменение попадает в журнал.", "Face ID, model, board, CPU and unique identifiers are not editable. Change only safe fields and region or flag presets. Before the first write the original plist is saved in NIME and every change goes to the journal."))

            presetsCard
            journalCard
            searchAndFields

            if let message = model.message {
                TweakStatusText(message: message, isError: model.messageIsError, identifier: "mobilegestalt-status-message")
            }
        }
        .sheet(item: $model.editTarget) { target in
            MobileGestaltFieldEditor(target: target, busy: model.busy) { kind, text in
                model.save(key: target.key, kind: kind, text: text)
            } onCancel: {
                model.editTarget = nil
            }
            .environmentObject(themeManager)
        }
        .confirmationDialog(L("Применить пресет региона?", "Apply the region preset?"), isPresented: Binding(get: { model.pendingRegion != nil }, set: { if !$0 { model.pendingRegion = nil } }), titleVisibility: .visible) {
            Button(L("Записать пресет", "Write preset"), role: .destructive) {
                model.confirmRegion()
            }
            Button(L("Отмена", "Cancel"), role: .cancel) { model.pendingRegion = nil }
        } message: {
            if let preset = model.pendingRegion {
                Text(L("Будут изменены поля региона CacheExtra на «\(preset.title)». Может понадобиться перезагрузка. Полный откат вернёт оригинал.", "CacheExtra region fields will change to \(preset.title). A restart may be needed. Full rollback restores the original."))
            }
        }
        .confirmationDialog(L("Применить пресет флага?", "Apply the flag preset?"), isPresented: Binding(get: { model.pendingFlag != nil }, set: { if !$0 { model.pendingFlag = nil } }), titleVisibility: .visible) {
            Button(L("Записать флаг", "Write flag"), role: .destructive) {
                model.confirmFlag()
            }
            Button(L("Отмена", "Cancel"), role: .cancel) { model.pendingFlag = nil }
        } message: {
            if let preset = model.pendingFlag {
                Text(L("Будет изменено поле «\(preset.key)». Может понадобиться перезагрузка. Откат поля или полный откат вернут оригинал.", "Field \(preset.key) will change. A restart may be needed. Field rollback or full rollback restores the original."))
            }
        }
        .confirmationDialog(L("Полный откат MobileGestalt?", "Full MobileGestalt rollback?"), isPresented: $model.showRollbackAllConfirmation, titleVisibility: .visible) {
            Button(L("Вернуть оригинал", "Restore original"), role: .destructive) {
                model.rollbackAll()
            }
            .accessibilityIdentifier("mobilegestalt-confirm-rollback-all")
            Button(L("Отмена", "Cancel"), role: .cancel) { }
        } message: {
            Text(L("Исходный MobileGestalt.plist будет записан обратно байт в байт, журнал изменений очистится.", "The original MobileGestalt.plist will be written back byte for byte and the change journal will be cleared."))
        }
        .onAppear { model.load() }
    }

    private var presetsCard: some View {
        GlassCard {
            VStack(alignment: .leading, spacing: 12) {
                Text(L("ПРЕСЕТЫ РЕГИОНА", "REGION PRESETS"))
                    .nimeFont(size: 9, weight: .bold, design: .rounded)
                    .foregroundStyle(readableAccentText)
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 130), spacing: 8)], spacing: 8) {
                    ForEach(MobileGestaltRegionPreset.all) { preset in
                        TweakCapsuleButton(title: preset.title) {
                            model.pendingRegion = preset
                        }
                        .disabled(model.busy)
                        .accessibilityIdentifier("mobilegestalt-region-\(preset.id)")
                    }
                }
                Text(L("ПРЕСЕТЫ БЕЗОПАСНЫХ ФЛАГОВ", "SAFE FLAG PRESETS"))
                    .nimeFont(size: 9, weight: .bold, design: .rounded)
                    .foregroundStyle(readableAccentText)
                    .padding(.top, 4)
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 150), spacing: 8)], spacing: 8) {
                    ForEach(MobileGestaltFlagPreset.all) { preset in
                        TweakCapsuleButton(title: preset.title) {
                            model.pendingFlag = preset
                        }
                        .disabled(model.busy)
                        .accessibilityIdentifier("mobilegestalt-flag-\(preset.id)")
                    }
                }
            }
        }
    }

    private var journalCard: some View {
        GlassCard {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Text(L("ЖУРНАЛ ИЗМЕНЕНИЙ", "CHANGE JOURNAL"))
                        .nimeFont(size: 9, weight: .bold, design: .rounded)
                        .foregroundStyle(readableAccentText)
                    Spacer()
                    Text("\(model.journal.count)")
                        .nimeFont(size: 10, weight: .bold, design: .rounded)
                        .foregroundStyle(.secondary)
                }
                if model.journal.isEmpty {
                    Text(L("Изменений пока нет.", "No changes yet."))
                        .nimeFont(size: 11, weight: .medium, design: .rounded)
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(model.journal.suffix(12).reversed()) { entry in
                        VStack(alignment: .leading, spacing: 3) {
                            Text(entry.key)
                                .nimeFont(size: 10, weight: .semibold, design: .monospaced)
                                .foregroundStyle(.primary)
                            Text(verbatim: "\(entry.oldText.prefix(40)) → \(entry.newText.prefix(40))")
                                .nimeFont(size: 9, weight: .medium, design: .monospaced)
                                .foregroundStyle(.secondary)
                                .lineLimit(2)
                            if MobileGestaltStore.isSafeField(entry.key) {
                                TweakCapsuleButton(title: L("Откатить поле", "Rollback field")) {
                                    model.rollback(key: entry.key)
                                }
                                .disabled(model.busy)
                                .accessibilityIdentifier("mobilegestalt-rollback-\(entry.key)")
                            }
                        }
                        .padding(.vertical, 3)
                        Rectangle().fill(Color.secondary.opacity(0.12)).frame(height: 1)
                    }
                }
                GlassButton {
                    model.showRollbackAllConfirmation = true
                } label: {
                    Label(L("Полный откат", "Full rollback"), systemImage: "arrow.uturn.backward")
                        .nimeFont(size: 12, weight: .semibold, design: .rounded)
                        .frame(maxWidth: .infinity, minHeight: 44)
                }
                .disabled(model.busy || !model.hasBackup)
                .accessibilityIdentifier("mobilegestalt-rollback-all-button")
            }
        }
    }

    private var searchAndFields: some View {
        GlassCard {
            VStack(alignment: .leading, spacing: 10) {
                Text(L("ПОЛЯ CACHEEXTRA", "CACHEEXTRA FIELDS"))
                    .nimeFont(size: 9, weight: .bold, design: .rounded)
                    .foregroundStyle(readableAccentText)
                TextField(L("Поиск по ключу", "Search by key"), text: $model.query)
                    .nimeFont(size: 12, weight: .medium, design: .rounded)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .padding(.horizontal, 10)
                    .frame(minHeight: 40)
                    .background(Color.secondary.opacity(0.10), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .accessibilityIdentifier("mobilegestalt-search-field")
                Text(L("Показано: \(model.filteredKeys.count) из \(model.keys.count)", "Showing \(model.filteredKeys.count) of \(model.keys.count)"))
                    .nimeFont(size: 10, weight: .medium, design: .rounded)
                    .foregroundStyle(.secondary)
                ForEach(Array(model.filteredKeys.prefix(120)), id: \.self) { key in
                    fieldRow(key)
                    if key != model.filteredKeys.prefix(120).last {
                        Rectangle().fill(Color.secondary.opacity(0.10)).frame(height: 1)
                    }
                }
                if model.filteredKeys.isEmpty && !model.keys.isEmpty {
                    Text(L("Ничего не найдено.", "Nothing found."))
                        .nimeFont(size: 11, weight: .medium, design: .rounded)
                        .foregroundStyle(.secondary)
                }
            }
        }
    }

    private func fieldRow(_ key: String) -> some View {
        let value = model.fields[key]
        let safe = MobileGestaltStore.isSafeField(key)
        return VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .top, spacing: 8) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(key)
                        .nimeFont(size: 10, weight: .semibold, design: .monospaced)
                        .foregroundStyle(.primary)
                        .lineLimit(2)
                    if let value {
                        Text("\(MGValueKind.detect(value).rawValue) · \(MGValueKind.compactPreview(for: value))")
                            .nimeFont(size: 9, weight: .medium, design: .rounded)
                            .foregroundStyle(.secondary)
                            .lineLimit(2)
                    }
                }
                Spacer(minLength: 0)
                if safe {
                    TweakCapsuleButton(title: L("Изменить", "Edit")) {
                        model.beginEdit(key: key)
                    }
                    .disabled(model.busy)
                    .accessibilityIdentifier("mobilegestalt-edit-\(key)")
                } else {
                    TweakScopePill(text: L("только просмотр", "read-only"), active: false)
                }
            }
        }
        .padding(.vertical, 6)
    }
}

struct MobileGestaltFieldEditor: View {
    let target: MobileGestaltEditTarget
    let busy: Bool
    let onSave: (MGValueKind, String) -> Void
    let onCancel: () -> Void

    @EnvironmentObject private var themeManager: ThemeManager
    @Environment(\.colorScheme) private var colorScheme
    @State private var kind: MGValueKind
    @State private var text: String

    init(target: MobileGestaltEditTarget, busy: Bool,
         onSave: @escaping (MGValueKind, String) -> Void,
         onCancel: @escaping () -> Void) {
        self.target = target
        self.busy = busy
        self.onSave = onSave
        self.onCancel = onCancel
        _kind = State(initialValue: target.kind)
        _text = State(initialValue: target.text)
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                HStack {
                    Text(target.key)
                        .nimeFont(size: 14, weight: .bold, design: .monospaced)
                        .foregroundStyle(.primary)
                        .lineLimit(2)
                    Spacer()
                    Button {
                        onCancel()
                    } label: {
                        Image(systemName: "xmark")
                            .nimeFont(size: 11, weight: .bold)
                            .foregroundStyle(NIMEReadableTextColor.foreground(for: colorScheme))
                            .frame(width: 30, height: 30)
                            .background(themeManager.accentColor.opacity(0.14), in: Circle())
                    }
                    .accessibilityLabel(L("Закрыть", "Close"))
                    .accessibilityIdentifier("mobilegestalt-editor-close")
                }
                Text(L("Тип значения", "Value type"))
                    .nimeFont(size: 10, weight: .bold, design: .rounded)
                    .foregroundStyle(.secondary)
                Picker(L("Тип", "Type"), selection: $kind) {
                    ForEach(MGValueKind.allCases) { item in
                        Text(item.title).tag(item)
                    }
                }
                .pickerStyle(.menu)
                .accessibilityIdentifier("mobilegestalt-kind-picker")
                Text(kind == .array || kind == .dictionary
                     ? L("Введи XML-фрагмент, например <array><string>a</string></array>.", "Enter an XML fragment, for example <array><string>a</string></array>.")
                     : L("Значение", "Value"))
                    .nimeFont(size: 10, weight: .semibold, design: .rounded)
                    .foregroundStyle(.secondary)
                TextEditor(text: $text)
                    .nimeFont(size: 12, weight: .regular, design: .monospaced)
                    .frame(minHeight: 140)
                    .padding(8)
                    .background(Color.secondary.opacity(0.10), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .autocapitalization(.none)
                    .disableAutocorrection(true)
                    .accessibilityIdentifier("mobilegestalt-value-field")
                GlassButton(prominent: true) {
                    onSave(kind, text)
                } label: {
                    Text(busy ? L("Сохраняю…", "Saving…") : L("Сохранить поле", "Save field"))
                        .nimeFont(size: 13, weight: .semibold, design: .rounded)
                        .frame(maxWidth: .infinity, minHeight: 46)
                }
                .disabled(busy)
                .accessibilityIdentifier("mobilegestalt-save-button")
                Text(L("Перед первой записью NIME сохраняет исходный plist целиком. Ошибка проверки чтением отменяет успех.", "Before the first write NIME saves the whole original plist. A read-back verification failure cancels success."))
                    .nimeFont(size: 10, weight: .medium, design: .rounded)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(20)
        }
        .nimeTransparentScrollSurface()
        .background(ThemeBackground(accent: themeManager.accentColor).ignoresSafeArea())
        .accessibilityIdentifier("mobilegestalt-field-editor")
    }
}
