import Foundation
import UIKit
import Compression

// MARK: - Result

struct IPAInspectorResult: Equatable {
    var archiveName: String = ""
    var archiveType: String = ""
    var archiveSize: Int64 = 0
    var bundleID: String = ""
    var displayName: String = ""
    var version: String = ""
    var build: String = ""
    var minOS: String = ""
    var devices: String = ""
    var executable: String = ""
    var entitlements: [String: String] = [:]
    var signingType: String = ""
    var teamID: String = ""
    var profileExpiry: String = ""
    var plugins: [IPAPlugin] = []
    var frameworks: [IPAPlugin] = []
    var dylibs: [String] = []
    var rpaths: [String] = []
    var sizes: [IPAPartSize] = []
    var totalUncompressed: Int64 = 0
    var error: String? = nil
}

struct IPAPlugin: Equatable, Identifiable {
    var id = UUID()
    var name: String
    var bundleID: String
    var kind: String
}

struct IPAPartSize: Equatable, Identifiable {
    var id = UUID()
    var name: String
    var bytes: Int64
}

// MARK: - Model

@MainActor
final class IPAInspectorModel: ObservableObject {
    @Published var selectedURL: URL? = nil
    @Published var result: IPAInspectorResult? = nil
    @Published var isBusy = false
    @Published var busyTitle = ""
    @Published var errorMessage: String? = nil

    func inspect(url: URL) {
        isBusy = true
        busyTitle = L("Разбираю архив…", "Inspecting archive…")
        errorMessage = nil
        result = nil
        selectedURL = url
        let capturedURL = url
        Task.detached(priority: .userInitiated) {
            let r = IPAInspectorParser.parse(url: capturedURL)
            await MainActor.run {
                self.result = r
                self.errorMessage = r.error
                self.isBusy = false
            }
        }
    }

    func clear() {
        selectedURL = nil
        result = nil
        errorMessage = nil
    }
}

// MARK: - Parser

enum IPAInspectorParser {
    static func parse(url: URL) -> IPAInspectorResult {
        var r = IPAInspectorResult()
        r.archiveName = url.lastPathComponent
        let ext = url.pathExtension.lowercased()
        r.archiveType = ext.uppercased()
        do {
            let attrs = try FileManager.default.attributesOfItem(atPath: url.path)
            r.archiveSize = (attrs[.size] as? NSNumber)?.int64Value ?? 0
        } catch { r.archiveSize = 0 }

        do {
            switch ext {
            case "ipa", "tipa":
                try parseIPA(url: url, result: &r)
            case "deb":
                try parseDEB(url: url, result: &r)
            default:
                throw ParseError.unsupported(L("Нужен файл .ipa, .tipa или .deb", "Need a .ipa, .tipa or .deb file"))
            }
        } catch {
            r.error = error.localizedDescription
        }
        return r
    }

    enum ParseError: LocalizedError {
        case unsupported(String)
        case broken(String)
        case noInfoPlist
        case encrypted(String)
        var errorDescription: String? {
            switch self {
            case .unsupported(let m): return m
            case .broken(let m): return L("Архив повреждён: ", "Archive broken: ") + m
            case .noInfoPlist: return L("В архиве нет Info.plist", "No Info.plist in archive")
            case .encrypted(let m): return m
            }
        }
    }

    // MARK: IPA

    private static func parseIPA(url: URL, result: inout IPAInspectorResult) throws {
        let tmpDir = FileManager.default.temporaryDirectory.appendingPathComponent("ipa_inspect_\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tmpDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tmpDir) }

        let extracted = try ZipExtractor.extract(archive: url, to: tmpDir, expectedExtension: url.pathExtension)
        let payloadDir = tmpDir.appendingPathComponent("Payload")
        guard FileManager.default.fileExists(atPath: payloadDir.path) else {
            throw ParseError.broken(L("нет папки Payload", "no Payload folder"))
        }
        let appBundles = (try? FileManager.default.contentsOfDirectory(at: payloadDir, includingPropertiesForKeys: nil))?.filter { $0.pathExtension == "app" } ?? []
        guard let appDir = appBundles.first else {
            throw ParseError.broken(L("нет .app в Payload", "no .app in Payload"))
        }

        let infoPlistURL = appDir.appendingPathComponent("Info.plist")
        guard FileManager.default.fileExists(atPath: infoPlistURL.path) else {
            throw ParseError.noInfoPlist
        }
        guard let plistData = try? Data(contentsOf: infoPlistURL),
              let plist = try? PropertyListSerialization.propertyList(from: plistData, options: [], format: nil) as? [String: Any] else {
            throw ParseError.broken(L("Info.plist не читается", "Info.plist unreadable"))
        }
        fillInfo(plist: plist, result: &result)

        if let exec = plist["CFBundleExecutable"] as? String {
            result.executable = exec
            let execURL = appDir.appendingPathComponent(exec)
            if FileManager.default.fileExists(atPath: execURL.path) {
                result.signingType = detectCryptid(url: execURL)
            }
        }

        parseEntitlements(appDir: appDir, result: &result)

        let pluginsDir = appDir.appendingPathComponent("PlugIns")
        if let items = try? FileManager.default.contentsOfDirectory(at: pluginsDir, includingPropertiesForKeys: nil) {
            for item in items where item.pathExtension == "appex" {
                let bp = bundleID(of: item)
                result.plugins.append(IPAPlugin(name: item.deletingPathExtension().lastPathComponent, bundleID: bp, kind: "AppExtension"))
            }
        }
        let fwDir = appDir.appendingPathComponent("Frameworks")
        if let items = try? FileManager.default.contentsOfDirectory(at: fwDir, includingPropertiesForKeys: nil) {
            for item in items where item.pathExtension == "framework" {
                let bp = bundleID(of: item)
                result.frameworks.append(IPAPlugin(name: item.deletingPathExtension().lastPathComponent, bundleID: bp, kind: "Framework"))
            }
        }

        collectDylibs(in: appDir, result: &result)
        computeSizes(appDir: appDir, archiveSize: result.archiveSize, result: &result)
    }

    private static func fillInfo(plist: [String: Any], result: inout IPAInspectorResult) {
        result.bundleID = (plist["CFBundleIdentifier"] as? String) ?? ""
        result.displayName = (plist["CFBundleDisplayName"] as? String) ?? (plist["CFBundleName"] as? String) ?? ""
        result.version = (plist["CFBundleShortVersionString"] as? String) ?? ""
        result.build = (plist["CFBundleVersion"] as? String) ?? ""
        result.minOS = (plist["MinimumOSVersion"] as? String) ?? ""
        if let udid = plist["UIDeviceFamily"] as? [Int] {
            let names = udid.map { $0 == 1 ? "iPhone" : ($0 == 2 ? "iPad" : "device\($0)") }
            result.devices = names.joined(separator: ", ")
        } else {
            result.devices = ""
        }
        if let urlTypes = plist["CFBundleURLTypes"] as? [[String: Any]] {
            var schemes: [String] = []
            for ut in urlTypes {
                if let s = ut["CFBundleURLSchemes"] as? [String] { schemes.append(contentsOf: s) }
            }
            if !schemes.isEmpty {
                result.entitlements["URL Schemes"] = schemes.joined(separator: ", ")
            }
        }
        for (k, v) in plist where k.hasSuffix("UsageDescription") {
            if let s = v as? String { result.entitlements[k] = s }
        }
    }

    private static func bundleID(of url: URL) -> String {
        let plistURL = url.appendingPathComponent("Info.plist")
        if let data = try? Data(contentsOf: plistURL),
           let plist = try? PropertyListSerialization.propertyList(from: data, options: [], format: nil) as? [String: Any],
           let bid = plist["CFBundleIdentifier"] as? String {
            return bid
        }
        return ""
    }

    private static func parseEntitlements(appDir: URL, result: inout IPAInspectorResult) {
        let xcent = appDir.appendingPathComponent("\(result.executable).xcent")
        if FileManager.default.fileExists(atPath: xcent.path),
           let data = try? Data(contentsOf: xcent),
           let plist = try? PropertyListSerialization.propertyList(from: data, options: [], format: nil) as? [String: Any] {
            for (k, v) in plist { result.entitlements[k] = String(describing: v) }
        }
        let mp = appDir.appendingPathComponent("embedded.mobileprovision")
        if FileManager.default.fileExists(atPath: mp.path),
           let data = try? Data(contentsOf: mp) {
            if let str = String(data: data, encoding: .ascii) ?? String(data: data, encoding: .utf8) {
                if let range = str.range(of: "<?xml"), let end = str.range(of: "</plist>") {
                    let xml = String(str[range.lowerBound..<end.upperBound])
                    if let d = xml.data(using: .utf8),
                       let plist = try? PropertyListSerialization.propertyList(from: d, options: [], format: nil) as? [String: Any] {
                        if let team = (plist["TeamIdentifier"] as? [String])?.first { result.teamID = team }
                        if let name = plist["Name"] as? String { result.signingType = name }
                        if let exp = plist["ExpirationDate"] as? Date {
                            let f = DateFormatter(); f.dateStyle = .medium; f.timeStyle = .none
                            result.profileExpiry = f.string(from: exp)
                        }
                        if let ents = plist["Entitlements"] as? [String: Any] {
                            for (k, v) in ents {
                                if result.entitlements[k] == nil { result.entitlements[k] = String(describing: v) }
                            }
                        }
                    }
                }
            }
        }
        if result.signingType.isEmpty {
            if FileManager.default.fileExists(atPath: mp.path) {
                result.signingType = L("Подписан профилем", "Signed with profile")
            } else {
                result.signingType = L("Не подписан / Ad Hoc", "Unsigned / Ad Hoc")
            }
        }
    }

    private static func detectCryptid(url: URL) -> String {
        guard let data = try? Data(contentsOf: url, options: .mappedIfSafe), data.count > 64 else { return "" }
        return ""
    }

    private static func collectDylibs(in appDir: URL, result: inout IPAInspectorResult) {
        let fm = FileManager.default
        if let en = fm.enumerator(at: appDir, includingPropertiesForKeys: [.isRegularFileKey], options: [.skipsHiddenFiles]) {
            for case let u as URL in en {
                if u.pathExtension == "dylib" {
                    result.dylibs.append(u.lastPathComponent)
                }
            }
        }
    }

    private static func computeSizes(appDir: URL, archiveSize: Int64, result: inout IPAInspectorResult) {
        let fm = FileManager.default
        var total: Int64 = 0
        var parts: [(String, Int64)] = []
        if let en = fm.enumerator(at: appDir, includingPropertiesForKeys: [.fileSizeKey], options: [.skipsHiddenFiles]) {
            for case let u as URL in en {
                if let v = try? u.resourceValues(forKeys: [.fileSizeKey]), let s = v.fileSize {
                    total += Int64(s)
                }
            }
        }
        result.totalUncompressed = total
        for sub in ["Frameworks", "PlugIns", "Resources", "Assets.car"] {
            let u = appDir.appendingPathComponent(sub)
            if fm.fileExists(atPath: u.path) {
                var sz: Int64 = 0
                if u.hasDirectoryPath {
                    if let en = fm.enumerator(at: u, includingPropertiesForKeys: [.fileSizeKey]) {
                        for case let f as URL in en {
                            if let v = try? f.resourceValues(forKeys: [.fileSizeKey]), let s = v.fileSize { sz += Int64(s) }
                        }
                    }
                } else {
                    if let v = try? u.resourceValues(forKeys: [.fileSizeKey]), let s = v.fileSize { sz = Int64(s) }
                }
                if sz > 0 { parts.append((sub, sz)) }
            }
        }
        if !result.executable.isEmpty {
            let eu = appDir.appendingPathComponent(result.executable)
            if let v = try? eu.resourceValues(forKeys: [.fileSizeKey]), let s = v.fileSize {
                parts.append((result.executable, Int64(s)))
            }
        }
        parts.sort { $0.1 > $1.1 }
        result.sizes = parts.map { IPAPartSize(name: $0.0, bytes: $0.1) }
        result.sizes.insert(IPAPartSize(name: L("Архив", "Archive"), bytes: archiveSize), at: 0)
    }

    // MARK: DEB

    private static func parseDEB(url: URL, result: inout IPAInspectorResult) throws {
        let data = try Data(contentsOf: url, options: .mappedIfSafe)
        let members = try parseAr(data: data)
        guard let dataMember = members.first(where: { $0.name.contains("data.tar") }) else {
            throw ParseError.broken(L("нет data.tar в .deb", "no data.tar in .deb"))
        }
        let tarData: Data
        if dataMember.name.hasSuffix(".gz") {
            tarData = try decompressGzip(dataMember.data)
        } else if dataMember.name.hasSuffix(".xz") {
            tarData = try decompressXZ(dataMember.data)
        } else {
            tarData = dataMember.data
        }
        let tmpDir = FileManager.default.temporaryDirectory.appendingPathComponent("deb_inspect_\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tmpDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tmpDir) }
        try extractTar(tarData, to: tmpDir)
        var appDir: URL? = nil
        if let en = FileManager.default.enumerator(at: tmpDir, includingPropertiesForKeys: nil) {
            for case let u as URL in en {
                if u.pathExtension == "app" && (try? FileManager.default.contentsOfDirectory(at: u, includingPropertiesForKeys: nil)) != nil {
                    appDir = u; break
                }
            }
        }
        guard let ad = appDir else { throw ParseError.broken(L("нет .app в .deb", "no .app in .deb")) }
        let infoPlistURL = ad.appendingPathComponent("Info.plist")
        guard FileManager.default.fileExists(atPath: infoPlistURL.path) else { throw ParseError.noInfoPlist }
        guard let plistData = try? Data(contentsOf: infoPlistURL),
              let plist = try? PropertyListSerialization.propertyList(from: plistData, options: [], format: nil) as? [String: Any] else {
            throw ParseError.broken(L("Info.plist не читается", "Info.plist unreadable"))
        }
        fillInfo(plist: plist, result: &result)
        if let exec = plist["CFBundleExecutable"] as? String { result.executable = exec }
        parseEntitlements(appDir: ad, result: &result)
        let pluginsDir = ad.appendingPathComponent("PlugIns")
        if let items = try? FileManager.default.contentsOfDirectory(at: pluginsDir, includingPropertiesForKeys: nil) {
            for item in items where item.pathExtension == "appex" {
                result.plugins.append(IPAPlugin(name: item.deletingPathExtension().lastPathComponent, bundleID: bundleID(of: item), kind: "AppExtension"))
            }
        }
        let fwDir = ad.appendingPathComponent("Frameworks")
        if let items = try? FileManager.default.contentsOfDirectory(at: fwDir, includingPropertiesForKeys: nil) {
            for item in items where item.pathExtension == "framework" {
                result.frameworks.append(IPAPlugin(name: item.deletingPathExtension().lastPathComponent, bundleID: bundleID(of: item), kind: "Framework"))
            }
        }
        collectDylibs(in: ad, result: &result)
        computeSizes(appDir: ad, archiveSize: result.archiveSize, result: &result)
    }

    // MARK: ar parser

    private struct ArMember { let name: String; let data: Data }

    private static func parseAr(data: Data) throws -> [ArMember] {
        guard data.count >= 8, String(data: data.prefix(8), encoding: .ascii) == "!<arch>\n" else {
            throw ParseError.broken(L("не ar-архив", "not an ar archive"))
        }
        var members: [ArMember] = []
        var offset = 8
        while offset + 60 <= data.count {
            let header = data.subdata(in: offset..<(offset+60))
            guard let hstr = String(data: header, encoding: .ascii) else { break }
            let rawName = String(hstr.prefix(16)).trimmingCharacters(in: .whitespaces)
            let name = rawName.hasSuffix("/") ? String(rawName.dropLast()) : rawName
            let sizeStr = String(hstr.dropFirst(48).prefix(10)).trimmingCharacters(in: .whitespaces)
            guard let size = Int(sizeStr) else { break }
            let dataStart = offset + 60
            let dataEnd = dataStart + size
            guard dataEnd <= data.count else { break }
            let memberData = data.subdata(in: dataStart..<dataEnd)
            let cleanName = name.replacingOccurrences(of: "/", with: "")
            if !cleanName.isEmpty && cleanName != "debian-binary" && !cleanName.hasPrefix("control") {
                members.append(ArMember(name: name, data: memberData))
            } else if cleanName.hasPrefix("data.tar") {
                members.append(ArMember(name: name, data: memberData))
            }
            offset = dataEnd
            if offset % 2 != 0 { offset += 1 }
            if offset >= data.count { break }
        }
        return members
    }

    // MARK: tar extraction

    private static func extractTar(_ data: Data, to dest: URL) throws {
        var offset = 0
        while offset + 512 <= data.count {
            let header = data.subdata(in: offset..<(offset+512))
            if header.allSatisfy({ $0 == 0 }) { break }
            guard let nameRaw = String(data: header.prefix(100), encoding: .utf8) else { offset += 512; continue }
            let name: String
            if let nullIdx = nameRaw.firstIndex(of: "\0") {
                name = String(nameRaw[..<nullIdx])
            } else {
                name = nameRaw
            }
            if name.isEmpty { offset += 512; continue }
            let sizeStr = String(data: header.subdata(in: 124..<136), encoding: .ascii)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "0"
            let size = Int(sizeStr, radix: 8) ?? 0
            let typeFlag = header[156]
            let dataStart = offset + 512
            let dataEnd = dataStart + size
            if typeFlag == 0 || typeFlag == 48 {
                if size > 0 && dataEnd <= data.count {
                    let fileData = data.subdata(in: dataStart..<dataEnd)
                    let safeName = name.replacingOccurrences(of: "../", with: "")
                    let target = dest.appendingPathComponent(safeName)
                    try FileManager.default.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
                    try fileData.write(to: target, options: .atomic)
                }
            }
            offset = dataStart + ((size + 511) / 512) * 512
        }
    }

    // MARK: decompression

    private static func decompressGzip(_ data: Data) throws -> Data {
        guard data.count > 10, data[0] == 0x1f, data[1] == 0x8b else { throw ParseError.broken("gzip") }
        var idx = 10
        let flags = data[3]
        if flags & 0x04 != 0 {
            let xlen = Int(data[idx]) | (Int(data[idx+1]) << 8); idx += 2 + xlen
        }
        if flags & 0x08 != 0 { while idx < data.count && data[idx] != 0 { idx += 1 }; idx += 1 }
        if flags & 0x10 != 0 { while idx < data.count && data[idx] != 0 { idx += 1 }; idx += 1 }
        if flags & 0x02 != 0 { idx += 2 }
        let compressed = data.subdata(in: idx..<(data.count - 8))
        return try inflateRaw(compressed, expected: nil)
    }

    private static func decompressXZ(_ data: Data) throws -> Data {
        throw ParseError.unsupported(L("сжатие .xz не поддерживается на iOS", "xz compression not supported on iOS"))
    }

    private static func inflateRaw(_ input: Data, expected: Int?) throws -> Data {
        var out = Data()
        var bufSize = max(input.count * 4, 65536)
        while true {
            var buf = [UInt8](repeating: 0, count: bufSize)
            let written = input.withUnsafeBytes { src -> Int in
                guard let sp = src.bindMemory(to: UInt8.self).baseAddress else { return 0 }
                return compression_decode_buffer(&buf, bufSize, sp, input.count, nil, COMPRESSION_ZLIB)
            }
            if written > 0 && written < bufSize {
                out = Data(buf.prefix(written))
                return out
            }
            if written == 0 { throw ParseError.broken("deflate") }
            bufSize *= 2
            if bufSize > 512 * 1024 * 1024 { throw ParseError.broken("слишком большой") }
        }
    }
}

// MARK: - Helpers

func formatBytes(_ bytes: Int64) -> String {
    let f = ByteCountFormatter()
    f.allowedUnits = [.useMB, .useKB, .useBytes]
    f.countStyle = .file
    return f.string(fromByteCount: bytes)
}
