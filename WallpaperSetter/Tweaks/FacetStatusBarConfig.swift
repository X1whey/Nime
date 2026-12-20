// Ported from Facet StatusBarStore.swift (config part).

import Foundation

enum FacetStatusBarStoreError: LocalizedError {
    case access(String)
    case io(String)

    var errorDescription: String? {
        switch self {
        case .access(let s): return L("Нет доступа Hotd0g: ", "Hotd0g access failed: ") + s
        case .io(let s): return L("Ошибка чтения/записи: ", "Read/write failed: ") + s
        }
    }
}

/// The user-facing override set. Each `…On` flag gates its value.
struct FacetStatusBarConfig: Equatable, Codable {
    var carrierOn = false
    var carrier = ""
    var cellularType = 10
    var secondaryCarrierOn = false
    var secondaryCarrier = ""
    var timeOn = false
    var time = ""
    var hideClock = false
    var batteryOn = false
    var battery = 100
    var hideBatteryIcon = false
    var gsmOn = false
    var gsmBars = 4
    var secondaryGsmOn = false
    var secondaryGsmBars = 4
    var wifiOn = false
    var wifiBars = 3
    var breadcrumbOn = false
    var breadcrumb = ""
    var hideVPN = false
    var hideLocation = false
    var hideRotationLock = false
    var hideAlarm = false
    var hideRingerSilence = false
    var hideQuietMode = false
    var hideBluetooth = false

    init() {}

    enum CodingKeys: String, CodingKey {
        case carrierOn, carrier, cellularType, secondaryCarrierOn, secondaryCarrier
        case timeOn, time, hideClock, batteryOn, battery, hideBatteryIcon
        case gsmOn, gsmBars, secondaryGsmOn, secondaryGsmBars, wifiOn, wifiBars
        case breadcrumbOn, breadcrumb
        case hideVPN, hideLocation, hideRotationLock, hideAlarm, hideRingerSilence, hideQuietMode, hideBluetooth
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        carrierOn = try c.decodeIfPresent(Bool.self, forKey: .carrierOn) ?? false
        carrier = try c.decodeIfPresent(String.self, forKey: .carrier) ?? ""
        cellularType = try c.decodeIfPresent(Int.self, forKey: .cellularType) ?? 10
        secondaryCarrierOn = try c.decodeIfPresent(Bool.self, forKey: .secondaryCarrierOn) ?? false
        secondaryCarrier = try c.decodeIfPresent(String.self, forKey: .secondaryCarrier) ?? ""
        timeOn = try c.decodeIfPresent(Bool.self, forKey: .timeOn) ?? false
        time = try c.decodeIfPresent(String.self, forKey: .time) ?? ""
        hideClock = try c.decodeIfPresent(Bool.self, forKey: .hideClock) ?? false
        batteryOn = try c.decodeIfPresent(Bool.self, forKey: .batteryOn) ?? false
        battery = try c.decodeIfPresent(Int.self, forKey: .battery) ?? 100
        hideBatteryIcon = try c.decodeIfPresent(Bool.self, forKey: .hideBatteryIcon) ?? false
        gsmOn = try c.decodeIfPresent(Bool.self, forKey: .gsmOn) ?? false
        gsmBars = try c.decodeIfPresent(Int.self, forKey: .gsmBars) ?? 4
        secondaryGsmOn = try c.decodeIfPresent(Bool.self, forKey: .secondaryGsmOn) ?? false
        secondaryGsmBars = try c.decodeIfPresent(Int.self, forKey: .secondaryGsmBars) ?? 4
        wifiOn = try c.decodeIfPresent(Bool.self, forKey: .wifiOn) ?? false
        wifiBars = try c.decodeIfPresent(Int.self, forKey: .wifiBars) ?? 3
        breadcrumbOn = try c.decodeIfPresent(Bool.self, forKey: .breadcrumbOn) ?? false
        breadcrumb = try c.decodeIfPresent(String.self, forKey: .breadcrumb) ?? ""
        hideVPN = try c.decodeIfPresent(Bool.self, forKey: .hideVPN) ?? false
        hideLocation = try c.decodeIfPresent(Bool.self, forKey: .hideLocation) ?? false
        hideRotationLock = try c.decodeIfPresent(Bool.self, forKey: .hideRotationLock) ?? false
        hideAlarm = try c.decodeIfPresent(Bool.self, forKey: .hideAlarm) ?? false
        hideRingerSilence = try c.decodeIfPresent(Bool.self, forKey: .hideRingerSilence) ?? false
        hideQuietMode = try c.decodeIfPresent(Bool.self, forKey: .hideQuietMode) ?? false
        hideBluetooth = try c.decodeIfPresent(Bool.self, forKey: .hideBluetooth) ?? false
    }

    var isEmpty: Bool { self == FacetStatusBarConfig() }

    var hasHiddenIcons: Bool {
        hideVPN || hideLocation || hideRotationLock || hideAlarm || hideRingerSilence || hideQuietMode || hideBluetooth
    }

    var hasCarrierName: Bool {
        (carrierOn && !carrier.isEmpty) || (secondaryCarrierOn && !secondaryCarrier.isEmpty)
    }

    var hasAnyArchiveOverride: Bool {
        hasCarrierName
            || (timeOn && !time.isEmpty)
            || hideClock
            || batteryOn
            || hideBatteryIcon
            || gsmOn
            || secondaryGsmOn
            || wifiOn
            || (breadcrumbOn && !breadcrumb.isEmpty)
            || hasHiddenIcons
    }

    func restoresLastHiddenIcon(from previous: FacetStatusBarConfig) -> Bool {
        previous.hasHiddenIcons && !hasAnyArchiveOverride
            && !carrierOn && !secondaryCarrierOn && !timeOn && !breadcrumbOn
    }

    func toNative() -> FacetStatusBarNativeConfig {
        var c = FacetStatusBarNativeConfig()
        c.overrideCarrier = carrierOn ? 1 : 0
        c.overrideSecondaryCarrier = secondaryCarrierOn ? 1 : 0
        c.overrideTime = timeOn ? 1 : 0
        c.overrideBattery = batteryOn ? 1 : 0
        c.batteryCapacity = Int32(battery)
        c.overrideGSMBars = gsmOn ? 1 : 0
        c.gsmBars = Int32(gsmBars)
        c.overrideSecondaryGSMBars = secondaryGsmOn ? 1 : 0
        c.secondaryGsmBars = Int32(secondaryGsmBars)
        c.overrideWiFiBars = wifiOn ? 1 : 0
        c.wifiBars = Int32(wifiBars)
        c.overrideBreadcrumb = breadcrumbOn ? 1 : 0
        setCString(carrier, into: &c.carrier)
        setCString(secondaryCarrier, into: &c.secondaryCarrier)
        setCString(time, into: &c.timeText)
        setCString(breadcrumb, into: &c.breadcrumb)
        return c
    }
}

/// Copies a Swift string into a fixed C char array tuple, truncating to fit.
private func setCString<T>(_ s: String, into dest: inout T) {
    withUnsafeMutableBytes(of: &dest) { raw in
        guard let base = raw.baseAddress else { return }
        let cap = raw.count
        memset(base, 0, cap)
        let bytes = Array(s.utf8.prefix(cap - 1))
        bytes.withUnsafeBytes { src in
            if let s = src.baseAddress { memcpy(base, s, bytes.count) }
        }
    }
}
