import Foundation

/// Minimal binary property-list writer with NSKeyedArchiver UID support.
/// Used for the iOS 27+ SpringBoard StatusBarOverrides.archive file, which
/// SpringBoard only reads correctly when it is a binary plist.
enum StatusBarPlistValue {
    case dict([(String, StatusBarPlistValue)])
    case array([StatusBarPlistValue])
    case string(String)
    case int(Int)
    case bool(Bool)
    case uid(Int)
}

enum StatusBarBinaryPlist {
    static func encode(_ root: StatusBarPlistValue) -> Data {
        var nodes: [StatusBarPlistValue] = []
        var refs: [[Int]] = []

        func register(_ value: StatusBarPlistValue) -> Int {
            let index = nodes.count
            nodes.append(value)
            refs.append([])
            switch value {
            case .dict(let pairs):
                var childRefs: [Int] = []
                for (key, _) in pairs { childRefs.append(register(.string(key))) }
                for (_, child) in pairs { childRefs.append(register(child)) }
                refs[index] = childRefs
            case .array(let items):
                refs[index] = items.map { register($0) }
            default:
                break
            }
            return index
        }

        let top = register(root)
        let refSize = nodes.count < 256 ? 1 : 2

        func beBytes(_ value: Int, _ count: Int) -> [UInt8] {
            var out: [UInt8] = []
            for shift in stride(from: (count - 1) * 8, through: 0, by: -8) {
                out.append(UInt8((value >> shift) & 0xFF))
            }
            return out
        }

        func marker(_ base: UInt8, _ count: Int) -> [UInt8] {
            if count < 15 { return [base | UInt8(count)] }
            if count < 65536 { return [base | 0x0F, 0x11, UInt8((count >> 8) & 0xFF), UInt8(count & 0xFF)] }
            return [base | 0x0F, 0x12, UInt8((count >> 24) & 0xFF), UInt8((count >> 16) & 0xFF),
                    UInt8((count >> 8) & 0xFF), UInt8(count & 0xFF)]
        }

        var body = Data("bplist00".utf8)
        var offsets: [Int] = []

        for (index, node) in nodes.enumerated() {
            offsets.append(body.count)
            switch node {
            case .dict:
                let childRefs = refs[index]
                let count = childRefs.count / 2
                body.append(contentsOf: marker(0xD0, count))
                for ref in childRefs {
                    body.append(contentsOf: beBytes(ref, refSize))
                }
            case .array:
                let childRefs = refs[index]
                body.append(contentsOf: marker(0xA0, childRefs.count))
                for ref in childRefs {
                    body.append(contentsOf: beBytes(ref, refSize))
                }
            case .string(let text):
                if text.unicodeScalars.allSatisfy({ $0.isASCII }) {
                    let bytes = Array(text.utf8)
                    body.append(contentsOf: marker(0x50, bytes.count))
                    body.append(contentsOf: bytes)
                } else {
                    let units = Array(text.utf16)
                    body.append(contentsOf: marker(0x60, units.count))
                    for unit in units {
                        body.append(UInt8((unit >> 8) & 0xFF))
                        body.append(UInt8(unit & 0xFF))
                    }
                }
            case .int(let value):
                let v = max(0, value)
                if v < 0x100 {
                    body.append(contentsOf: [0x10, UInt8(v)] as [UInt8])
                } else if v < 0x10000 {
                    body.append(contentsOf: [0x11] as [UInt8])
                    body.append(contentsOf: beBytes(v, 2))
                } else if v < 0x1_0000_0000 {
                    body.append(contentsOf: [0x12] as [UInt8])
                    body.append(contentsOf: beBytes(v, 4))
                } else {
                    body.append(contentsOf: [0x13] as [UInt8])
                    body.append(contentsOf: beBytes(v, 8))
                }
            case .bool(let value):
                body.append(value ? 0x09 : 0x08)
            case .uid(let value):
                let bytes: [UInt8]
                if value < 0x100 { bytes = [UInt8(value)] }
                else if value < 0x1_0000 { bytes = beBytes(value, 2) }
                else if value < 0x1_0000_0000 { bytes = beBytes(value, 4) }
                else { bytes = beBytes(value, 8) }
                body.append(0x80 | UInt8(bytes.count - 1))
                body.append(contentsOf: bytes)
            }
        }

        let offsetTableOffset = body.count
        let offsetSize = offsetTableOffset < 0x100 ? 1 : (offsetTableOffset < 0x10000 ? 2 : 4)
        let table: [UInt8] = offsets.flatMap { beBytes($0, offsetSize) }

        var trailer = Data(repeating: 0, count: 6)
        trailer.append(UInt8(offsetSize))
        trailer.append(UInt8(refSize))
        trailer.append(contentsOf: beBytes(nodes.count, 8))
        trailer.append(contentsOf: beBytes(top, 8))
        trailer.append(contentsOf: beBytes(offsetTableOffset, 8))

        var out = body
        out.append(contentsOf: table)
        out.append(trailer)
        return out
    }
}

/// Builds the iOS 27+ NSKeyedArchiver binary plist that SpringBoard reads from
/// /var/mobile/Library/SpringBoard/StatusBarOverrides.archive.
enum StatusBarArchiveBuilder {
    static let path = "/private/var/mobile/Library/SpringBoard/StatusBarOverrides.archive"

    private static let cellularChain = [
        "STStatusBarDataCellularEntry", "STStatusBarDataNetworkEntry",
        "STStatusBarDataIntegerEntry", "STStatusBarDataEntry", "NSObject",
    ]
    private static let quietModeChain = [
        "STStatusBarDataQuietModeEntry", "STStatusBarDataBoolImageEntry",
        "STStatusBarDataImageEntry", "STStatusBarDataEntry", "NSObject",
    ]
    private static let bluetoothChain = [
        "STStatusBarDataBluetoothEntry", "STStatusBarDataEntry", "NSObject",
    ]

    private static func classDef(_ name: String, _ chain: [String]) -> StatusBarPlistValue {
        .dict([
            ("$classname", .string(name)),
            ("$classes", .array(chain.map { .string($0) })),
        ])
    }

    static func data(from settings: StatusBarSettings) -> Data? {
        var objects: [StatusBarPlistValue] = [.string("$null")]
        func add(_ value: StatusBarPlistValue) -> Int {
            objects.append(value)
            return objects.count - 1
        }

        var dataPairs: [(String, StatusBarPlistValue)] = []
        var rootPairs: [(String, StatusBarPlistValue)] = []
        let rootIndex = add(.dict([]))
        let dataIndex = add(.dict([]))
        rootPairs.append(("statusBarData", .uid(dataIndex)))

        var classCache: [String: Int] = [:]
        func classUID(_ name: String, _ chain: [String]) -> StatusBarPlistValue {
            if let existing = classCache[name] { return .uid(existing) }
            let idx = add(classDef(name, chain))
            classCache[name] = idx
            return .uid(idx)
        }

        func addCellular(_ carrier: String?, type: Int) -> Int {
            let clampedType = max(0, min(15, type))
            let textRef: StatusBarPlistValue
            if let carrier, !carrier.isEmpty {
                textRef = .uid(add(.string(String(carrier.prefix(64)))))
            } else {
                textRef = .uid(0)
            }
            let pairs: [(String, StatusBarPlistValue)] = [
                ("badgeString", .uid(0)),
                ("callForwardingEnabled", .bool(false)),
                ("crossfadeString", textRef),
                ("displayRawValue", .int(0)),
                ("displayValue", .int(4)),
                ("enabled", .bool(true)),
                ("isBootstrapCellular", .bool(false)),
                ("lowDataModeActive", .bool(false)),
                ("numberSharingState", .int(0)),
                ("rawValue", .int(4)),
                ("showsSOSWhenDisabled", .bool(false)),
                ("sosAvailable", .bool(false)),
                ("status", .int(5)),
                ("string", textRef),
                ("suffixString", .uid(0)),
                ("type", .int(clampedType)),
                ("wifiCallingEnabled", .bool(false)),
                ("$class", classUID("STStatusBarDataCellularEntry", cellularChain)),
            ]
            return add(.dict(pairs))
        }

        func addDisabledEntry() -> Int {
            let pairs: [(String, StatusBarPlistValue)] = [
                ("enabled", .bool(false)),
                ("$class", classUID("STStatusBarDataEntry", ["STStatusBarDataEntry", "NSObject"])),
            ]
            return add(.dict(pairs))
        }

        func addDisabledQuietModeEntry() -> Int {
            let pairs: [(String, StatusBarPlistValue)] = [
                ("boolValue", .bool(false)),
                ("enabled", .bool(false)),
                ("focusName", .uid(0)),
                ("imageName", .uid(0)),
                ("$class", classUID("STStatusBarDataQuietModeEntry", quietModeChain)),
            ]
            return add(.dict(pairs))
        }

        func addDisabledBluetoothEntry() -> Int {
            let pairs: [(String, StatusBarPlistValue)] = [
                ("batteryEntry", .uid(0)),
                ("enabled", .bool(false)),
                ("state", .int(0)),
                ("$class", classUID("STStatusBarDataBluetoothEntry", bluetoothChain)),
            ]
            return add(.dict(pairs))
        }

        let hasCellular = (settings.carrier?.isEmpty == false) || settings.networkType != nil
        if hasCellular {
            let name = settings.carrier?.isEmpty == false ? settings.carrier : nil
            let type = settings.networkType ?? 10
            dataPairs.append(("cellularEntry", .uid(addCellular(name, type: type))))
        }
        if settings.hideFocus {
            dataPairs.append(("quietModeEntry", .uid(addDisabledQuietModeEntry())))
        }
        if settings.hideBluetooth {
            dataPairs.append(("bluetoothEntry", .uid(addDisabledBluetoothEntry())))
        }

        dataPairs.append(("$class", classUID("STStatusBarData", ["STStatusBarData", "NSObject"])))
        objects[dataIndex] = .dict(dataPairs)

        let setClass = classUID("NSSet", ["NSSet", "NSObject"])
        rootPairs.append(("suppressedBackgroundActivityIdentifiers",
                          .uid(add(.dict([
                            ("$class", setClass),
                            ("NS.objects", .array([])),
                          ])))))
        rootPairs.append(("$class", classUID(
            "_SBSystemStatusStatusBarOverridesArchiveRecord",
            ["_SBSystemStatusStatusBarOverridesArchiveRecord", "NSObject"])))
        objects[rootIndex] = .dict(rootPairs)

        let archive = StatusBarPlistValue.dict([
            ("$archiver", .string("NSKeyedArchiver")),
            ("$version", .int(100000)),
            ("$top", .dict([("root", .uid(rootIndex))])),
            ("$objects", .array(objects)),
        ])
        let encoded = StatusBarBinaryPlist.encode(archive)
        return encoded.isEmpty ? nil : encoded
    }
}
