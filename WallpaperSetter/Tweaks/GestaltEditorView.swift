import SwiftUI
import UIKit
import Foundation
import CoreFoundation

/// Values of the MobileGestalt cache plist that the editor can change.
enum GestaltValueKind: String {
    case boolean = "Bool"
    case integer = "Int"
    case real = "Real"
    case string = "String"
    case data = "Data"
    case date = "Date"
    case array = "Array"
    case dictionary = "Dict"

    var editable: Bool {
        switch self {
        case .boolean, .integer, .real, .string: return true
        default: return false
        }
    }
}

/// File access for com.apple.MobileGestalt.plist through hotd0g (same engine as other tweaks).
enum GestaltDevice {
    static let devicePath = "/private/var/containers/Shared/SystemGroup/systemgroup.com.apple.mobilegestaltcache/Library/Caches/com.apple.MobileGestalt.plist"
    static let cachesDir = "/private/var/containers/Shared/SystemGroup/systemgroup.com.apple.mobilegestaltcache/Library/Caches"
    static let groupDir = "/private/var/containers/Shared/SystemGroup/systemgroup.com.apple.mobilegestaltcache"
    private static let candidates = [devicePath, cachesDir, groupDir, "/private/var/mobile/Library"]

    static var backupURL: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("NimeGestalt", isDirectory: true)
        try? FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
        return base.appendingPathComponent("original-com.apple.MobileGestalt.plist")
    }

    static func hasBackup() -> Bool {
        guard let attrs = try? FileManager.default.attributesOfItem(atPath: backupURL.path),
              let size = attrs[.size] as? NSNumber else { return false }
        return size.intValue > 0
    }

    static func backupDate() -> Date? {
        let url = backupURL
        return (try? FileManager.default.attributesOfItem(atPath: url.path))?[.modificationDate] as? Date
    }

    private static func readDirect(_ path: String) -> Data? {
        guard let data = try? Data(contentsOf: URL(fileURLWithPath: path), options: .mappedIfSafe), !data.isEmpty else { return nil }
        return data
    }

    /// Reads the plist through hotd0g's open/read when the sandbox still blocks the path.
    private static func readViaHotd0g() -> Data? {
        var result = Data()
        var offset: UInt64 = 0
        let chunk: UInt64 = 4 * 1024 * 1024
        for _ in 0..<8 {
            let raw = asDict(hd_read(devicePath, offset, chunk))
            guard bool(raw["ok"]), let part = raw["data"] as? Data else { return result.isEmpty ? nil : result }
            result.append(part)
            let size = (raw["size"] as? NSNumber)?.uint64Value ?? 0
            offset += UInt64(part.count)
            if part.isEmpty || offset >= size { break }
        }
        return result.isEmpty ? nil : result
    }

    private static func tryGrant(_ path: String, handles: inout [Int64]) -> Bool {
        if !Engine.connected { _ = Engine.connect() }
        let direct = Engine.grant(path: path)
        if direct.ok {
            if direct.handle >= 0 { handles.append(direct.handle) }
            return true
        }
        if direct.handle >= 0 { Engine.releaseGrant(handle: direct.handle) }
        let inode = Engine.grantByInode(path: path)
        if inode.ok {
            if inode.handle >= 0 { handles.append(inode.handle) }
            return true
        }
        if inode.handle >= 0 { Engine.releaseGrant(handle: inode.handle) }
        return false
    }

    static func read() -> (data: Data, source: String)? {
        if let data = readDirect(devicePath) {
            return (data, L("прямое чтение", "direct read"))
        }
        var handles: [Int64] = []
        defer { for handle in handles where handle >= 0 { Engine.releaseGrant(handle: handle) } }
        for candidate in candidates {
            if tryGrant(candidate, handles: &handles), let data = readDirect(devicePath) {
                return (data, "hotd0g: " + candidate)
            }
        }
        if let data = readViaHotd0g() {
            return (data, "hotd0g hd_read")
        }
        return nil
    }

    static func write(_ data: Data) -> String? {
        if (try? TweakSystemFile.writeVerified(data, toPath: devicePath)) != nil {
            return L("прямая запись", "direct write")
        }
        var handles: [Int64] = []
        defer { for handle in handles where handle >= 0 { Engine.releaseGrant(handle: handle) } }
        for candidate in candidates {
            if tryGrant(candidate, handles: &handles), (try? TweakSystemFile.writeVerified(data, toPath: devicePath)) != nil {
                return "hotd0g: " + candidate
            }
        }
        return nil
    }

    static func saveBackup(_ data: Data) -> Bool {
        do {
            try data.write(to: backupURL, options: .atomic)
            return true
        } catch {
            return false
        }
    }

    static func readBackup() -> Data? {
        try? Data(contentsOf: backupURL)
    }
}

/// Ready-made capabilities: a switch sets the proven MobileGestalt keys for a feature.
struct GestaltPresetEntry {
    let key: String
    let value: NSNumber
}

struct GestaltPreset: Identifiable {
    enum Category: String, CaseIterable {
        case display, device, intelligence
        var titleRu: String {
            switch self {
            case .display: return "Экран"
            case .device: return "Устройство"
            case .intelligence: return "Apple Intelligence"
            }
        }
        var titleEn: String {
            switch self {
            case .display: return "Display"
            case .device: return "Device"
            case .intelligence: return "Apple Intelligence"
            }
        }
    }
    let id: String
    let category: Category
    let titleRu: String
    let titleEn: String
    let detailRu: String
    let detailEn: String
    let caution: Bool
    let entries: [GestaltPresetEntry]

    static func single(_ key: String, _ value: NSNumber = NSNumber(value: 1)) -> [GestaltPresetEntry] {
        [GestaltPresetEntry(key: key, value: value)]
    }

    static let all: [GestaltPreset] = [
        // Display
        GestaltPreset(id: "dynamicIsland", category: .display,
                      titleRu: "Dynamic Island", titleEn: "Dynamic Island",
                      detailRu: "Включает альтернативную возможность Dynamic Island. Может не проявиться на старых экранах.",
                      detailEn: "Enables the alternate Dynamic Island capability. May not show on older panels.",
                      caution: false, entries: single("YlEtTtHlNesRBMal1CqRaA")),
        GestaltPreset(id: "aod", category: .display,
                      titleRu: "Always-On Display", titleEn: "Always-On Display",
                      detailRu: "Экран всегда включён. На дисплеях без поддержки AOD функции не будет, расход батареи может вырасти.",
                      detailEn: "Always-On Display. Not available on panels without AOD hardware, battery use may grow.",
                      caution: true, entries: [
                        GestaltPresetEntry(key: "2OOJf1VhaM7NxfRok3HbWQ", value: NSNumber(value: 1)),
                        GestaltPresetEntry(key: "j8/Omm6s1lsmTDFsXjsBfA", value: NSNumber(value: 1)),
                      ]),
        GestaltPreset(id: "aodVibrancy", category: .display,
                      titleRu: "AOD Vibrancy", titleEn: "AOD Vibrancy",
                      detailRu: "Настройка яркости Always-On Display.",
                      detailEn: "Adjusts Always-On rendering capabilities.",
                      caution: false, entries: single("ykpu7qyhqFweVMKtxNylWA")),
        GestaltPreset(id: "aodHighLuminance", category: .display,
                      titleRu: "Яркий Always-On Display", titleEn: "High-Luminance Always-On",
                      detailRu: "Разрешает Always-On Display более высокую яркость.",
                      detailEn: "Allows Always-On Display to reach a higher brightness level.",
                      caution: true, entries: single("7brdL5xrEUWnlF9C0kdg5A")),
        GestaltPreset(id: "aodFlipbook", category: .display,
                      titleRu: "AOD Flipbook", titleEn: "AOD Flipbook",
                      detailRu: "Включает Flipbook-виджеты Always-On Display на экране блокировки.",
                      detailEn: "Enables AOD flipbook widgets on the Lock Screen.",
                      caution: false, entries: single("aoJSd/MXk7M40NgXTM6x+g")),
        GestaltPreset(id: "hdrPhotoDisplay", category: .display,
                      titleRu: "HDR-фото на экране", titleEn: "HDR Photo Display",
                      detailRu: "Включает настоящий HDR при показе фотографий.",
                      detailEn: "Enables true HDR rendering for photos.",
                      caution: false, entries: single("a1r7npIrhXsZ7SmKRKC1eA")),
        GestaltPreset(id: "parallax", category: .display,
                      titleRu: "Убрать эффект параллакса обоев", titleEn: "Disable Wallpaper Parallax",
                      detailRu: "Обои перестают двигаться при наклоне телефона. Тумблер включает отключение.",
                      detailEn: "Wallpaper stops moving with device motion. The switch turns the off state on.",
                      caution: false, entries: single("UIParallaxCapability", NSNumber(value: 0))),
        // Device
        GestaltPreset(id: "bootChime", category: .device,
                      titleRu: "Звук включения и выключения", titleEn: "Boot & Shutdown Chime",
                      detailRu: "Показывает звук старта и выключения в настройках.",
                      detailEn: "Exposes the startup and shutdown sound capability.",
                      caution: false, entries: single("QHxt+hGLaBPbQJbXiUJX3w")),
        GestaltPreset(id: "chargeLimit", category: .device,
                      titleRu: "Заряд до 80%", titleEn: "Charge Limit",
                      detailRu: "Показывает настройку лимита зарядки. Работа зависит от железа.",
                      detailEn: "Shows charging limit settings. Actual charging control depends on hardware.",
                      caution: false, entries: single("37NVydb//GP/GrhuTN+exg")),
        GestaltPreset(id: "tapToWake", category: .device,
                      titleRu: "Включение касанием", titleEn: "Tap to Wake",
                      detailRu: "Показывает включение экрана касанием.",
                      detailEn: "Exposes tap-to-wake.",
                      caution: false, entries: single("yZf3GTRMGTuwSV/lD7Cagw")),
        GestaltPreset(id: "actionButton", category: .device,
                      titleRu: "Кнопка Action Button", titleEn: "Action Button",
                      detailRu: "Показывает страницу настроек Action Button. Физическая кнопка не появится.",
                      detailEn: "Shows the Action Button settings page. No physical button is added.",
                      caution: true, entries: single("cT44WE1EohiwRzhsZ8xEsw")),
        GestaltPreset(id: "cameraControl", category: .device,
                      titleRu: "Camera Control", titleEn: "Camera Control",
                      detailRu: "Показывает настройки Camera Control. Кнопка не появится.",
                      detailEn: "Shows Camera Control settings. Does not add a physical button.",
                      caution: true, entries: [
                        GestaltPresetEntry(key: "CwvKxM2cEogD3p+HYgaW0Q", value: NSNumber(value: 1)),
                        GestaltPresetEntry(key: "oOV1jhJbdV3AddkcCg0AEA", value: NSNumber(value: 1)),
                      ]),
        GestaltPreset(id: "collisionSOS", category: .device,
                      titleRu: "Collision SOS", titleEn: "Collision SOS",
                      detailRu: "Показывает обнаружение аварии в настройках SOS.",
                      detailEn: "Shows collision detection in Emergency SOS settings.",
                      caution: true, entries: single("HCzWusHQwZDea6nNhaKndw")),
        GestaltPreset(id: "audioMix", category: .device,
                      titleRu: "Audio Mix", titleEn: "Audio Mix",
                      detailRu: "Включает audio mix для поддерживаемых медиа.",
                      detailEn: "Enables the audio mix capability for supported media.",
                      caution: false, entries: single("aVL5GE3tx0LSCI/ErfrJGA")),
        GestaltPreset(id: "spatialFaceTimeAudio", category: .device,
                      titleRu: "Пространственный звук FaceTime", titleEn: "Spatial FaceTime Audio",
                      detailRu: "Включает пространственное аудио в FaceTime.",
                      detailEn: "Enables spatial audio playback for FaceTime.",
                      caution: false, entries: single("/EVOCjM/Nmb2roP5ebtEFA")),
        // Intelligence
        GestaltPreset(id: "ai", category: .intelligence,
                      titleRu: "Apple Intelligence", titleEn: "Apple Intelligence",
                      detailRu: "Включает возможность генеративных моделей. Нужны поддерживаемое устройство, регион и сервисы Apple. Перезагрузите iPhone.",
                      detailEn: "Sets the generative models capability. Needs supported hardware, region and Apple services. Restart required.",
                      caution: true, entries: single("A62OafQ85EJAiiqKn4agtg")),
        GestaltPreset(id: "siriAIMode", category: .intelligence,
                      titleRu: "Siri AI Mode", titleEn: "Siri AI Mode",
                      detailRu: "Ставит SiriMode = 2. Экспериментально, загрузка ресурсов не гарантируется.",
                      detailEn: "Sets SiriMode to 2. Experimental; resource downloads are not guaranteed.",
                      caution: true, entries: single("a3n5T9sFtlyQ74NEp9ESxg", NSNumber(value: 2))),
        GestaltPreset(id: "audioIntelligence", category: .intelligence,
                      titleRu: "Audio Intelligence", titleEn: "Audio Intelligence",
                      detailRu: "Возможность аудио-интеллекта iOS 27.",
                      detailEn: "Advertises the iOS 27 audio intelligence capability.",
                      caution: true, entries: single("rb2tKZxlj0Gm2tBmUQSLqQ")),
        GestaltPreset(id: "personalTranslator", category: .intelligence,
                      titleRu: "Личный переводчик", titleEn: "Personal Translator",
                      detailRu: "Возможность личного переводчика.",
                      detailEn: "Advertises the personal translator capability.",
                      caution: true, entries: single("M1n2sAqf33NAOgZRGxQYBA")),
        GestaltPreset(id: "photosCleanUp", category: .intelligence,
                      titleRu: "Очистка в Фото (Clean Up)", titleEn: "Photos Clean Up",
                      detailRu: "Возможность удаления лишнего на фото.",
                      detailEn: "Advertises the photos Clean Up capability.",
                      caution: true, entries: single("XNCjqOupLM/S8fNyxRNQTA")),
        GestaltPreset(id: "handwritingSynthesis", category: .intelligence,
                      titleRu: "Синтез почерка", titleEn: "Handwriting Synthesis",
                      detailRu: "Возможность модели синтеза почерка.",
                      detailEn: "Advertises the handwriting synthesis model capability.",
                      caution: true, entries: single("YgYIIViDt1kgzyIsIV61vA")),
        GestaltPreset(id: "alwaysListeningSiri", category: .intelligence,
                      titleRu: "Siri всегда слушает «Привет, Siri»", titleEn: "Always-Listening Hey Siri",
                      detailRu: "Возможность always-listening Hey Siri.",
                      detailEn: "Advertises always-listening Hey Siri support.",
                      caution: true, entries: single("TusANsf9Lfe3P/9fIXXSrQ")),
    ]

    static func all(in category: Category) -> [GestaltPreset] {
        all.filter { $0.category == category }
    }
}

final class GestaltEditorModel: ObservableObject {
    @Published var keys: [String] = []
    @Published var searchText = ""
    @Published var busy = false
    @Published var busyTitle = ""
    @Published var statusMessage: String?
    @Published var statusIsError = false
    @Published var loaded = false
    @Published var sourceDescription = ""
    @Published var byteCount = 0
    @Published var cacheUUID = ""
    @Published var pendingCount = 0
    @Published var hasBackup = false
    @Published var backupDateText = ""
    @Published var revision = 0

    private var workingRoot: [String: Any]?
    private var originalRoot: [String: Any]?

    private static let knownNames: [String: String] = [
        "h63QSdBCiT/z0WU6rdQv6Q": "RegionCode",
        "zHeENZu+wbg7PUprNwNwBWg": "RegionInfo",
        "yK+xavymRGZ3xWc1tb8XDg": "LegacyRegionInfo",
        "h9jDsbgj7xIVeIQ8S3/X3Q": "ProductType",
        "97JDvERpVwO+GHtthIh7hA": "ModelNumber",
        "oYicEKzVTz4/CxxE05pEgQ": "HardwareModel",
        "5pYKlGnYYBzGvAlIU8RjEQ": "CPU",
        "a3n5T9sFtlyQ74NEp9ESxg": "SiriMode",
        "oPeik/9e8lQWMszEjbPzng": "Artwork",
    ]

    var filteredKeys: [String] {
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !query.isEmpty else { return keys }
        return keys.filter { key in
            key.lowercased().contains(query) || Self.knownNames[key, default: ""].lowercased().contains(query)
        }
    }

    func displayName(for key: String) -> String {
        Self.knownNames[key] ?? key
    }

    func value(for key: String) -> Any? {
        guard let extra = workingRoot?["CacheExtra"] as? [String: Any] else { return nil }
        return extra[key]
    }

    func kind(of value: Any?) -> GestaltValueKind {
        guard let value else { return .data }
        if let number = value as? NSNumber {
            if CFGetTypeID(number) == CFBooleanGetTypeID() { return .boolean }
            let type = String(cString: number.objCType)
            if type == "f" || type == "d" { return .real }
            return .integer
        }
        if value is String { return .string }
        if value is Data { return .data }
        if value is Date { return .date }
        if value is [String: Any] { return .dictionary }
        if value is [Any] { return .array }
        return .data
    }

    func summary(for key: String) -> String {
        let value = value(for: key)
        let kind = kind(of: value)
        switch kind {
        case .boolean:
            let flag = (value as? NSNumber)?.boolValue ?? false
            return flag ? "1 (true)" : "0 (false)"
        case .integer:
            return "\((value as? NSNumber)?.int64Value ?? 0)"
        case .real:
            return "\((value as? NSNumber)?.doubleValue ?? 0)"
        case .string:
            return value as? String ?? ""
        case .data:
            let count = (value as? Data)?.count ?? 0
            return L("Data · \(count) байт (только чтение)", "Data · \(count) bytes (read only)")
        case .date:
            return L("Дата (только чтение)", "Date (read only)")
        case .array:
            let count = (value as? [Any])?.count ?? 0
            return L("Array · \(count) элементов (только чтение)", "Array · \(count) items (read only)")
        case .dictionary:
            let count = (value as? [String: Any])?.count ?? 0
            return L("Dict · \(count) ключей (только чтение)", "Dict · \(count) keys (read only)")
        }
    }

    func refreshBackupInfo() {
        hasBackup = GestaltDevice.hasBackup()
        if let date = GestaltDevice.backupDate() {
            let formatter = DateFormatter()
            formatter.locale = Locale(identifier: "ru_RU")
            formatter.dateFormat = "dd.MM HH:mm"
            backupDateText = formatter.string(from: date)
        } else {
            backupDateText = ""
        }
    }

    func load() {
        guard !busy else { return }
        busy = true
        busyTitle = L("Читаю MobileGestalt…", "Reading MobileGestalt…")
        statusMessage = nil
        statusIsError = false
        DispatchQueue.global(qos: .userInitiated).async {
            let read = GestaltDevice.read()
            var parsedRoot: [String: Any]?
            var parseError: String?
            var bytes = 0
            var source = ""
            if let read {
                bytes = read.data.count
                source = read.source
                do {
                    let plist = try PropertyListSerialization.propertyList(from: read.data, options: [], format: nil)
                    if let dict = plist as? [String: Any], dict["CacheExtra"] is [String: Any] {
                        parsedRoot = dict
                    } else {
                        parseError = L("В файле нет словаря CacheExtra", "The file has no CacheExtra dictionary")
                    }
                } catch {
                    parseError = error.localizedDescription
                }
            }
            DispatchQueue.main.async {
                self.busy = false
                self.loaded = true
                self.sourceDescription = source
                self.byteCount = bytes
                if let parsedRoot {
                    self.originalRoot = parsedRoot
                    self.workingRoot = parsedRoot
                    let extra = parsedRoot["CacheExtra"] as? [String: Any] ?? [:]
                    self.keys = extra.keys.sorted()
                    self.cacheUUID = parsedRoot["CacheUUID"] as? String ?? ""
                    self.pendingCount = 0
                    self.revision += 1
                    self.refreshBackupInfo()
                    self.statusMessage = L("Прочитано полей: \(self.keys.count). Выберите поле, чтобы изменить значение.", "Fields read: \(self.keys.count). Pick a field to change its value.")
                    self.statusIsError = false
                    TweakOperationLog.shared.append("MobileGestalt: прочитано полей — \(self.keys.count), \(bytes) байт (\(source))")
                } else if let parseError {
                    self.statusMessage = parseError
                    self.statusIsError = true
                    TweakOperationLog.shared.append("MobileGestalt: ошибка чтения — \(parseError)")
                } else {
                    self.statusMessage = L("Нет доступа к файлу MobileGestalt. Hotd0g не выдал разрешение на системную папку.", "No access to the MobileGestalt file. Hotd0g did not grant access to the system folder.")
                    self.statusIsError = true
                    TweakOperationLog.shared.append("MobileGestalt: нет доступа к файлу")
                }
            }
        }
    }

    func setValue(_ value: Any, for key: String) {
        guard var root = workingRoot, var extra = root["CacheExtra"] as? [String: Any] else { return }
        extra[key] = value
        root["CacheExtra"] = extra
        workingRoot = root
        recalcPending()
        revision += 1
    }

    private func recalcPending() {
        guard let original = originalRoot?["CacheExtra"] as? [String: Any],
              let working = workingRoot?["CacheExtra"] as? [String: Any] else {
            pendingCount = 0
            return
        }
        var count = 0
        for (key, value) in working {
            guard let old = original[key] else { count += 1; continue }
            if !Self.valuesEqual(old, value) { count += 1 }
        }
        pendingCount = count
    }

    private static func valuesEqual(_ a: Any, _ b: Any) -> Bool {
        if let na = a as? NSNumber, let nb = b as? NSNumber {
            return na.isEqual(to: nb)
        }
        if let sa = a as? String, let sb = b as? String { return sa == sb }
        if let da = a as? Data, let db = b as? Data { return da == db }
        return false
    }

    func discardEdits() {
        guard let original = originalRoot else { return }
        workingRoot = original
        pendingCount = 0
        revision += 1
        statusMessage = L("Правки сброшены.", "Changes discarded.")
        statusIsError = false
    }

    func isPresetOn(_ preset: GestaltPreset) -> Bool {
        guard let extra = workingRoot?["CacheExtra"] as? [String: Any] else { return false }
        for entry in preset.entries {
            guard let number = extra[entry.key] as? NSNumber, number.isEqual(to: entry.value) else { return false }
        }
        return true
    }

    func setPreset(_ preset: GestaltPreset, on: Bool) {
        guard var root = workingRoot, var extra = root["CacheExtra"] as? [String: Any],
              let original = originalRoot?["CacheExtra"] as? [String: Any] else { return }
        for entry in preset.entries {
            if on {
                extra[entry.key] = entry.value
            } else if let old = original[entry.key] {
                extra[entry.key] = old
            } else {
                extra.removeValue(forKey: entry.key)
            }
        }
        root["CacheExtra"] = extra
        workingRoot = root
        recalcPending()
        revision += 1
    }

    func save() {
        guard !busy, let root = workingRoot, pendingCount > 0 else { return }
        busy = true
        busyTitle = L("Записываю MobileGestalt…", "Writing MobileGestalt…")
        statusMessage = nil
        DispatchQueue.global(qos: .userInitiated).async {
            guard let data = try? PropertyListSerialization.data(fromPropertyList: root, format: .binary, options: 0) else {
                DispatchQueue.main.async {
                    self.busy = false
                    self.statusMessage = L("Не удалось собрать plist для записи.", "Could not build the plist for writing.")
                    self.statusIsError = true
                }
                return
            }
            let backupSaved: Bool
            if GestaltDevice.hasBackup() {
                backupSaved = true
            } else if let device = GestaltDevice.read()?.data {
                backupSaved = GestaltDevice.saveBackup(device)
            } else {
                backupSaved = false
            }
            let whereWritten = GestaltDevice.write(data)
            DispatchQueue.main.async {
                self.busy = false
                if let whereWritten {
                    self.originalRoot = root
                    self.pendingCount = 0
                    self.revision += 1
                    self.refreshBackupInfo()
                    let backupNote = backupSaved
                        ? L("Оригинал сохранён в NIME.", "Original saved in NIME.")
                        : L("Бэкап оригинала сделать не удалось.", "Could not back up the original.")
                    self.statusMessage = L("Записано (\(whereWritten)). \(backupNote) Перезагрузите iPhone, чтобы изменения применились.", "Written (\(whereWritten)). \(backupNote) Restart the iPhone to apply the changes.")
                    self.statusIsError = false
                    TweakOperationLog.shared.append("MobileGestalt: записано (\(whereWritten)), \(data.count) байт")
                } else {
                    self.statusMessage = L("Запись не удалась: Hotd0g не дал доступ к файлу MobileGestalt.", "Write failed: Hotd0g did not grant access to the MobileGestalt file.")
                    self.statusIsError = true
                    TweakOperationLog.shared.append("MobileGestalt: ошибка записи")
                }
            }
        }
    }

    func restoreOriginal() {
        guard !busy else { return }
        guard let backup = GestaltDevice.readBackup(), !backup.isEmpty else {
            statusMessage = L("Сохранённого оригинала нет.", "No saved original found.")
            statusIsError = true
            return
        }
        busy = true
        busyTitle = L("Возвращаю оригинал…", "Restoring original…")
        statusMessage = nil
        DispatchQueue.global(qos: .userInitiated).async {
            let whereWritten = GestaltDevice.write(backup)
            DispatchQueue.main.async {
                self.busy = false
                if let whereWritten {
                    self.statusMessage = L("Оригинал возвращён (\(whereWritten)). Перезагрузите iPhone.", "Original restored (\(whereWritten)). Restart the iPhone.")
                    self.statusIsError = false
                    TweakOperationLog.shared.append("MobileGestalt: оригинал возвращён (\(whereWritten))")
                    self.originalRoot = nil
                    self.workingRoot = nil
                    self.loaded = false
                    self.keys = []
                } else {
                    self.statusMessage = L("Вернуть оригинал не удалось: нет доступа к файлу.", "Could not restore the original: no access to the file.")
                    self.statusIsError = true
                    TweakOperationLog.shared.append("MobileGestalt: ошибка возврата оригинала")
                }
            }
        }
    }
}

struct GestaltEditorView: View {
    let topInset: CGFloat
    let onClose: () -> Void
    @StateObject private var model = GestaltEditorModel()
    @State private var expandedKey: String?
    @EnvironmentObject private var themeManager: ThemeManager
    @Environment(\.colorScheme) private var colorScheme

    private var accentColor: Color { themeManager.accentColor }
    private var readableAccentText: Color { NIMEReadableTextColor.foreground(for: colorScheme) }

    var body: some View {
        ScrollView(showsIndicators: false) {
            VStack(alignment: .leading, spacing: 16) {
                headerRow
                accessCard
                if model.loaded {
                    presetsCard
                    searchCard
                    if model.pendingCount > 0 || model.hasBackup {
                        actionsCard
                    }
                    if let message = model.statusMessage, !message.isEmpty {
                        statusCard(message)
                    }
                    fieldsCard
                } else if let message = model.statusMessage, !message.isEmpty {
                    statusCard(message)
                }
                Spacer(minLength: 8)
            }
            .frame(maxWidth: 720, alignment: .leading)
            .frame(maxWidth: .infinity, alignment: .center)
            .padding(.horizontal, 20)
            .padding(.top, topInset + 10)
        }
        .nimeTransparentScrollSurface()
        .safeAreaInset(edge: .bottom, spacing: 0) {
            Color.clear.frame(height: 20).accessibilityHidden(true)
        }
        .accessibilityIdentifier("gestalt-scroll-view")
        .onAppear {
            model.refreshBackupInfo()
            if !model.loaded && !model.busy {
                model.load()
            }
        }
    }

    private var headerRow: some View {
        HStack(alignment: .top, spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                Text(L("КАСТОМИЗАЦИЯ", "CUSTOMIZATION"))
                    .nimeFont(size: 10, weight: .bold, design: .rounded)
                    .foregroundStyle(readableAccentText)
                Text(L("Гештальт", "Gestalt"))
                    .nimeFont(size: 34, weight: .bold)
                    .foregroundStyle(.primary)
                Text(L("Готовые функции и редактор полей CacheExtra, запись с бэкапом", "Ready features and CacheExtra field editor, writing with a backup"))
                    .nimeFont(size: 14, weight: .medium, design: .rounded)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, 2)
            }
            Spacer(minLength: 0)
            Button {
                onClose()
            } label: {
                Image(systemName: "xmark")
                    .nimeFont(size: 11, weight: .bold)
                    .foregroundStyle(readableAccentText)
                    .frame(width: 30, height: 30)
                    .background(accentColor.opacity(0.14), in: Circle())
            }
            .accessibilityLabel(L("Закрыть", "Close"))
            .accessibilityIdentifier("gestalt-close-button")
        }
    }

    private var accessCard: some View {
        GlassCard(surface: .featured) {
            VStack(alignment: .leading, spacing: 10) {
                Text(L("УСТРОЙСТВО", "DEVICE"))
                    .nimeFont(size: 9, weight: .bold, design: .rounded)
                    .foregroundStyle(readableAccentText)
                if model.loaded {
                    Text(L("Полей CacheExtra: \(model.keys.count) · \(model.byteCount) байт", "CacheExtra fields: \(model.keys.count) · \(model.byteCount) bytes"))
                        .nimeFont(size: 12, weight: .semibold, design: .rounded)
                        .foregroundStyle(.primary)
                    if !model.cacheUUID.isEmpty {
                        Text("CacheUUID: \(model.cacheUUID)")
                            .nimeFont(size: 10, weight: .medium, design: .rounded)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    if !model.sourceDescription.isEmpty {
                        Text(L("Источник: \(model.sourceDescription)", "Source: \(model.sourceDescription)"))
                            .nimeFont(size: 10, weight: .medium, design: .rounded)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                } else {
                    Text(L("Файл com.apple.MobileGestalt.plist читается через Hotd0g.", "com.apple.MobileGestalt.plist is read through Hotd0g."))
                        .nimeFont(size: 12, weight: .medium, design: .rounded)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                GlassButton {
                    model.load()
                } label: {
                    HStack(spacing: 8) {
                        if model.busy {
                            ProgressView()
                        } else {
                            Image(systemName: "arrow.clockwise")
                        }
                        Text(model.busy ? model.busyTitle : L("Прочитать из устройства", "Read from device"))
                            .nimeFont(size: 12, weight: .semibold, design: .rounded)
                    }
                    .frame(maxWidth: .infinity, minHeight: 40)
                }
                .disabled(model.busy)
                .accessibilityIdentifier("gestalt-read-button")
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private var presetsCard: some View {
        GlassCard(surface: .featured) {
            VStack(alignment: .leading, spacing: 12) {
                Text(L("ГОТОВЫЕ ФУНКЦИИ", "READY FEATURES"))
                    .nimeFont(size: 9, weight: .bold, design: .rounded)
                    .foregroundStyle(readableAccentText)
                Text(L("Тумблер сам меняет нужные ключи. После выбора нажмите «Записать в устройство» и перезагрузите iPhone.", "A switch sets the needed keys itself. After choosing, tap «Write to device» and restart the iPhone."))
                    .nimeFont(size: 11, weight: .medium, design: .rounded)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                ForEach(GestaltPreset.Category.allCases, id: \.rawValue) { category in
                    VStack(alignment: .leading, spacing: 8) {
                        Text(L(category.titleRu, category.titleEn).uppercased())
                            .nimeFont(size: 9, weight: .bold, design: .rounded)
                            .foregroundStyle(readableAccentText.opacity(0.85))
                            .padding(.top, 4)
                        ForEach(GestaltPreset.all(in: category)) { preset in
                            Toggle(isOn: Binding(
                                get: { model.isPresetOn(preset) },
                                set: { model.setPreset(preset, on: $0) })) {
                                VStack(alignment: .leading, spacing: 2) {
                                    HStack(spacing: 5) {
                                        Text(L(preset.titleRu, preset.titleEn))
                                            .nimeFont(size: 13, weight: .semibold, design: .rounded)
                                            .foregroundStyle(.primary)
                                        if preset.caution {
                                            Image(systemName: "exclamationmark.triangle.fill")
                                                .nimeFont(size: 10, weight: .bold)
                                                .foregroundStyle(Color.orange)
                                        }
                                    }
                                    Text(L(preset.detailRu, preset.detailEn))
                                        .nimeFont(size: 10, weight: .medium, design: .rounded)
                                        .foregroundStyle(.secondary)
                                        .fixedSize(horizontal: false, vertical: true)
                                }
                            }
                            .tint(accentColor)
                            .disabled(model.busy)
                            .accessibilityIdentifier("gestalt-preset-\(preset.id)")
                        }
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .id(model.revision)
    }

    private var searchCard: some View {
        GlassCard(surface: .standard) {
            VStack(alignment: .leading, spacing: 8) {
                Text(L("ПОИСК", "SEARCH"))
                    .nimeFont(size: 9, weight: .bold, design: .rounded)
                    .foregroundStyle(readableAccentText)
                TextField(L("Ключ или название, например RegionCode", "Key or name, for example RegionCode"), text: $model.searchText)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .nimeFont(size: 13, weight: .medium, design: .rounded)
                    .accessibilityIdentifier("gestalt-search-field")
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private var actionsCard: some View {
        GlassCard(surface: .featured) {
            VStack(alignment: .leading, spacing: 10) {
                Text(L("ИЗМЕНЕНИЯ", "CHANGES"))
                    .nimeFont(size: 9, weight: .bold, design: .rounded)
                    .foregroundStyle(readableAccentText)
                Text(model.pendingCount > 0
                     ? L("Изменено полей: \(model.pendingCount). Запись изменит системный кэш MobileGestalt.", "Changed fields: \(model.pendingCount). Writing changes the system MobileGestalt cache.")
                     : L("Несохранённых правок нет.", "No pending changes."))
                    .nimeFont(size: 12, weight: .medium, design: .rounded)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                GlassButton(prominent: true) {
                    model.save()
                } label: {
                    HStack(spacing: 8) {
                        if model.busy { ProgressView().tint(.white) }
                        else { Image(systemName: "square.and.arrow.down.fill") }
                        Text(model.busy ? model.busyTitle : L("Записать в устройство", "Write to device"))
                            .nimeFont(size: 12, weight: .semibold, design: .rounded)
                    }
                    .frame(maxWidth: .infinity, minHeight: 46)
                }
                .disabled(model.busy || model.pendingCount == 0)
                .opacity(model.pendingCount == 0 ? 0.55 : 1)
                .accessibilityIdentifier("gestalt-save-button")
                if model.pendingCount > 0 {
                    GlassButton {
                        model.discardEdits()
                    } label: {
                        Label(L("Сбросить правки", "Discard changes"), systemImage: "arrow.uturn.backward")
                            .nimeFont(size: 12, weight: .semibold, design: .rounded)
                            .frame(maxWidth: .infinity, minHeight: 38)
                    }
                    .disabled(model.busy)
                    .accessibilityIdentifier("gestalt-discard-button")
                }
                if model.hasBackup {
                    GlassButton {
                        model.restoreOriginal()
                    } label: {
                        Label(L("Вернуть оригинал из бэкапа", "Restore original from backup"), systemImage: "clock.arrow.circlepath")
                            .nimeFont(size: 12, weight: .semibold, design: .rounded)
                            .frame(maxWidth: .infinity, minHeight: 38)
                    }
                    .disabled(model.busy)
                    .accessibilityIdentifier("gestalt-restore-button")
                    if !model.backupDateText.isEmpty {
                        Text(L("Бэкап оригинала: \(model.backupDateText)", "Original backup: \(model.backupDateText)"))
                            .nimeFont(size: 10, weight: .medium, design: .rounded)
                            .foregroundStyle(.secondary)
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func statusCard(_ message: String) -> some View {
        Text(message)
            .nimeFont(size: 11, weight: .medium, design: .rounded)
            .foregroundStyle(model.statusIsError ? Color(red: 1, green: 0.42, blue: 0.44) : .secondary)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityIdentifier("gestalt-status-message")
    }

    private var fieldsCard: some View {
        GlassCard(surface: .standard) {
            VStack(alignment: .leading, spacing: 0) {
                Text(L("ПОЛЯ CACHEEXTRA", "CACHEEXTRA FIELDS"))
                    .nimeFont(size: 9, weight: .bold, design: .rounded)
                    .foregroundStyle(readableAccentText)
                    .padding(.bottom, 6)
                let keys = model.filteredKeys
                if keys.isEmpty {
                    Text(L("Ничего не найдено", "Nothing found"))
                        .nimeFont(size: 12, weight: .medium, design: .rounded)
                        .foregroundStyle(.secondary)
                        .padding(.vertical, 8)
                } else {
                    ForEach(Array(keys.prefix(400).enumerated()), id: \.element) { index, key in
                        if index > 0 {
                            Rectangle()
                                .fill(Color.secondary.opacity(0.16))
                                .frame(height: 1)
                        }
                        fieldRow(key)
                    }
                    if keys.count > 400 {
                        Text(L("Показаны первые 400 полей. Уточните поиск.", "The first 400 fields are shown. Narrow the search."))
                            .nimeFont(size: 10, weight: .medium, design: .rounded)
                            .foregroundStyle(.secondary)
                            .padding(.top, 8)
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .id(model.revision)
    }

    @ViewBuilder
    private func fieldRow(_ key: String) -> some View {
        let name = model.displayName(for: key)
        let expanded = expandedKey == key
        Button {
            withAnimation(NIMEAnimation.ease(reduceMotion: false, baseDuration: 0.2)) {
                expandedKey = expanded ? nil : key
            }
        } label: {
            HStack(alignment: .top, spacing: 8) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(name)
                        .nimeFont(size: 12, weight: .semibold, design: .rounded)
                        .foregroundStyle(.primary)
                        .multilineTextAlignment(.leading)
                    if name != key {
                        Text(key)
                            .nimeFont(size: 9, weight: .medium, design: .monospaced)
                            .foregroundStyle(.tertiary)
                            .multilineTextAlignment(.leading)
                    }
                    Text(model.summary(for: key))
                        .nimeFont(size: 11, weight: .medium, design: .rounded)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.leading)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 4)
                Image(systemName: expanded ? "chevron.up" : "chevron.down")
                    .nimeFont(size: 10, weight: .bold)
                    .foregroundStyle(.tertiary)
                    .padding(.top, 2)
            }
            .padding(.vertical, 10)
            .contentShape(Rectangle())
        }
        .buttonStyle(NIMEPressButtonStyle(scale: 0.98))
        .accessibilityIdentifier("gestalt-field-\(key)")
        if expanded {
            fieldEditor(key: key)
                .padding(.bottom, 12)
        }
    }

    @ViewBuilder
    private func fieldEditor(key: String) -> some View {
        let value = model.value(for: key)
        let kind = model.kind(of: value)
        if kind.editable {
            VStack(alignment: .leading, spacing: 8) {
                Text(kind.rawValue)
                    .nimeFont(size: 9, weight: .bold, design: .rounded)
                    .foregroundStyle(readableAccentText)
                switch kind {
                case .boolean:
                    Toggle(isOn: Binding(get: { (value as? NSNumber)?.boolValue ?? false }, set: { model.setValue(NSNumber(value: $0), for: key) })) {
                        Text(L("Значение", "Value"))
                            .nimeFont(size: 12, weight: .semibold, design: .rounded)
                    }
                    .accessibilityIdentifier("gestalt-edit-toggle-\(key)")
                case .integer:
                    TextField(L("Целое число", "Integer"), text: Binding(
                        get: { "\((value as? NSNumber)?.int64Value ?? 0)" },
                        set: { text in
                            let cleaned = text.trimmingCharacters(in: .whitespacesAndNewlines)
                            if let parsed = Int64(cleaned) { model.setValue(NSNumber(value: parsed), for: key) }
                        }))
                        .keyboardType(.numbersAndPunctuation)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .nimeFont(size: 13, weight: .medium, design: .monospaced)
                        .accessibilityIdentifier("gestalt-edit-int-\(key)")
                case .real:
                    TextField(L("Число", "Number"), text: Binding(
                        get: { "\((value as? NSNumber)?.doubleValue ?? 0)" },
                        set: { text in
                            let cleaned = text.trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(of: ",", with: ".")
                            if let parsed = Double(cleaned) { model.setValue(NSNumber(value: parsed), for: key) }
                        }))
                        .keyboardType(.numbersAndPunctuation)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .nimeFont(size: 13, weight: .medium, design: .monospaced)
                        .accessibilityIdentifier("gestalt-edit-real-\(key)")
                default:
                    TextField(L("Строка", "String"), text: Binding(
                        get: { value as? String ?? "" },
                        set: { model.setValue($0, for: key) }))
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .nimeFont(size: 13, weight: .medium, design: .monospaced)
                        .accessibilityIdentifier("gestalt-edit-string-\(key)")
                }
            }
        } else {
            Text(L("Это поле только для чтения: редактор меняет Bool, Int, Real и String.", "This field is read-only: the editor changes Bool, Int, Real and String values."))
                .nimeFont(size: 11, weight: .medium, design: .rounded)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}
