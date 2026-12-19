import Foundation
import Compression

/// Минимальный разбор ZIP (store + deflate), без внешних зависимостей.
/// Нужен только для импорта .tendies-архивов.
enum ZipExtractor {
    // Reject unexpectedly large input/output before allocating or writing attacker-controlled data.
    private static let maximumExpandedBytes = 512 * 1024 * 1024
    private static let maximumEntries = 10_000

    enum ZipError: LocalizedError {
        case broken(String)
        case unsupported(String)
        case unsupportedType(String)

        var errorDescription: String? {
            switch self {
            case .broken(let m): return "архив повреждён: \(m)"
            case .unsupported(let m): return "не поддержано: \(m)"
            case .unsupportedType(let extensions): return "нужен архив с расширением: \(extensions)"
            }
        }
    }

    private struct Entry {
        let name: String
        let method: UInt16
        let crc32: UInt32
        let compressedSize: Int
        let uncompressedSize: Int
        let localOffset: Int
    }

    /// Fully validate type, ZIP bounds, safe relative paths, decompression, and every CRC
    /// before the picker result becomes an imported app-owned file.
    static func validate(archive: URL, expectedExtension: String = "tendies") throws {
        let (data, entries) = try checkedArchive(archive, expectedExtension: expectedExtension)
        for entry in entries {
            let name = entry.name.replacingOccurrences(of: "\\", with: "/")
            if name.isEmpty || name.hasPrefix("__MACOSX/") || name.hasSuffix("/") { continue }
            _ = try safeComponents(for: name)
            let output = try decodedPayload(data, entry: entry, name: name)
            guard crc32(output) == entry.crc32 else {
                throw ZipError.broken("контрольная сумма CRC не совпадает: «\(name)»")
            }
        }
    }

    static func extract(archive: URL, to destination: URL, expectedExtension: String = "tendies") throws -> (entryNames: [String], extractedCount: Int) {
        let (data, entries) = try checkedArchive(archive, expectedExtension: expectedExtension)
        let fm = FileManager.default
        try fm.createDirectory(at: destination, withIntermediateDirectories: true)
        var extractedCount = 0

        for entry in entries {
            let name = entry.name.replacingOccurrences(of: "\\", with: "/")
            if name.isEmpty || name.hasPrefix("__MACOSX/") || name.hasSuffix("/") { continue }
            let components = try safeComponents(for: name)

            // Build from sanitized relative components. Do not compare URL path strings:
            // Foundation may normalize the root differently from the child URL on iOS.
            let target = components.reduce(destination) { partial, component in
                partial.appendingPathComponent(component)
            }
            try fm.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true)

            let output = try decodedPayload(data, entry: entry, name: name)
            guard crc32(output) == entry.crc32 else {
                throw ZipError.broken("контрольная сумма CRC не совпадает: «\(name)»")
            }
            try output.write(to: target, options: .atomic)
            extractedCount += 1
        }
        return (entries.map { $0.name.replacingOccurrences(of: "\\", with: "/") }, extractedCount)
    }

    private static func safeComponents(for name: String) throws -> [String] {
        guard !name.hasPrefix("/"), !name.hasPrefix("~") else {
            throw ZipError.broken("абсолютный путь «\(name)» запрещён")
        }
        let components = name.split(separator: "/").map(String.init)
        guard !components.isEmpty,
              !components.contains(where: { component in
                  component == "." || component == ".." || component.unicodeScalars.contains { $0.value == 0 }
              }) else {
            throw ZipError.broken("небезопасный путь «\(name)»")
        }
        return components
    }

    private static func decodedPayload(_ data: Data, entry: Entry, name: String) throws -> Data {
        let payload = try rawPayload(data, entry: entry)
        switch entry.method {
        case 0:
            return payload
        case 8:
            return try inflate(payload, expected: entry.uncompressedSize)
        default:
            throw ZipError.unsupported("метод сжатия \(entry.method) в «\(name)»")
        }
    }

    private static func checkedArchive(_ archive: URL, expectedExtension: String) throws -> (Data, [Entry]) {
        guard archive.pathExtension.lowercased() == expectedExtension.lowercased() else {
            throw ZipError.unsupportedType(".\(expectedExtension)")
        }
        let data = try Data(contentsOf: archive, options: .mappedIfSafe)
        let isPasscodeTheme = expectedExtension.lowercased() == "passthm"
        let byteLimit = isPasscodeTheme ? 32 * 1024 * 1024 : maximumExpandedBytes
        guard data.count <= byteLimit else {
            throw ZipError.unsupported("сжатый архив превышает лимит \(byteLimit / 1024 / 1024) МБ")
        }
        let entries = try centralDirectory(in: data)
        guard !entries.isEmpty else { throw ZipError.broken("пустой архив") }
        let normalizedNames = entries.map { $0.name.replacingOccurrences(of: "\\", with: "/") }
        guard Set(normalizedNames).count == normalizedNames.count else {
            throw ZipError.broken("архив содержит повторяющиеся имена записей")
        }
        if isPasscodeTheme && entries.count > 256 {
            throw ZipError.unsupported("тема код-пароля содержит слишком много файлов")
        }
        let expandedSize = entries.reduce(Int64(0)) { $0 + Int64($1.uncompressedSize) }
        guard expandedSize <= Int64(byteLimit) else {
            throw ZipError.unsupported("распакованный архив превышает лимит \(byteLimit / 1024 / 1024) МБ")
        }
        return (data, entries)
    }

    // MARK: - центральный каталог

    private static func centralDirectory(in data: Data) throws -> [Entry] {
        guard let eocd = lastEOCD(in: data) else { throw ZipError.broken("нет оглавления") }
        let count = Int(u16(data, eocd + 10))
        let cdSize = Int(u32(data, eocd + 12))
        let cdOffset = Int(u32(data, eocd + 16))
        guard count <= maximumEntries,
              cdOffset >= 0, cdSize >= 0,
              cdOffset <= data.count, cdSize <= data.count - cdOffset else {
            throw ZipError.broken("границы центрального каталога")
        }

        var entries: [Entry] = []
        var p = cdOffset
        for _ in 0..<count {
            guard p <= data.count - 46, u32(data, p) == 0x0201_4b50 else {
                throw ZipError.broken("неполная запись центрального каталога")
            }
            let method = u16(data, p + 10)
            let crc = u32(data, p + 16)
            let compressed = Int(u32(data, p + 20))
            let uncompressed = Int(u32(data, p + 24))
            let nameLen = Int(u16(data, p + 28))
            let extraLen = Int(u16(data, p + 30))
            let commentLen = Int(u16(data, p + 32))
            let localOffset = Int(u32(data, p + 42))
            let recordLength = 46 + nameLen + extraLen + commentLen
            guard recordLength >= 46,
                  recordLength <= data.count - p,
                  p + recordLength <= cdOffset + cdSize else {
                throw ZipError.broken("запись центрального каталога вне файла")
            }
            let nameData = data.subdata(in: (p + 46)..<(p + 46 + nameLen))
            // Try UTF-8 first even when bit 11 is clear: real .passthm archives store UTF-8
            // Cyrillic names without setting the flag. Fall back to single-byte names instead
            // of silently dropping entries.
            let name = String(data: nameData, encoding: .utf8)
                ?? String(data: nameData, encoding: .isoLatin1)
                ?? ""
            entries.append(Entry(name: name,
                                 method: method,
                                 crc32: crc,
                                 compressedSize: compressed,
                                 uncompressedSize: uncompressed,
                                 localOffset: localOffset))
            p += recordLength
        }
        guard entries.count == count else { throw ZipError.broken("число записей центрального каталога не совпало") }
        return entries
    }

    private static func lastEOCD(in data: Data) -> Int? {
        let signature: UInt32 = 0x0605_4b50
        let eocdSize = 22
        let maximumCommentLength = 65_535
        guard data.count >= eocdSize else { return nil }
        let lowerBound = max(0, data.count - eocdSize - maximumCommentLength)
        var index = data.count - eocdSize
        while index >= lowerBound {
            if u32(data, index) == signature { return index }
            index -= 1
        }
        return nil
    }

    private static func rawPayload(_ data: Data, entry: Entry) throws -> Data {
        let header = entry.localOffset
        guard header + 30 <= data.count, u32(data, header) == 0x0403_4b50 else {
            throw ZipError.broken("локальный заголовок «\(entry.name)»")
        }
        let nameLen = Int(u16(data, header + 26))
        let extraLen = Int(u16(data, header + 28))
        let start = header + 30 + nameLen + extraLen
        let end = start + entry.compressedSize
        guard start <= data.count, end <= data.count else {
            throw ZipError.broken("данные «\(entry.name)» вне файла")
        }
        return data.subdata(in: start..<end)
    }

    // MARK: - deflate

    private static func inflate(_ input: Data, expected: Int) throws -> Data {
        guard expected >= 0, expected <= maximumExpandedBytes else {
            throw ZipError.unsupported("размер распакованного файла превышает лимит")
        }
        // Real themes store empty marker files (_small, _big) as an empty deflate stream:
        // compressedSize is 2 bytes while uncompressedSize is 0.
        if expected == 0 { return Data() }
        guard !input.isEmpty else { throw ZipError.broken("пустые сжатые данные") }
        var output = Data(count: expected)
        let written = output.withUnsafeMutableBytes { dst -> Int in
            guard let dstPtr = dst.bindMemory(to: UInt8.self).baseAddress else { return 0 }
            return input.withUnsafeBytes { src -> Int in
                guard let srcPtr = src.bindMemory(to: UInt8.self).baseAddress else { return 0 }
                return compression_decode_buffer(dstPtr, expected, srcPtr, input.count, nil, COMPRESSION_ZLIB)
            }
        }
        guard written == expected else {
            throw ZipError.broken("не удалось распаковать поток deflate или размер не совпадает")
        }
        return output
    }

    // MARK: - CRC-32 (ZIP/IEEE)

    private static func crc32(_ data: Data) -> UInt32 {
        var crc: UInt32 = 0xffff_ffff
        for byte in data {
            crc ^= UInt32(byte)
            for _ in 0..<8 {
                crc = (crc & 1) == 1 ? (crc >> 1) ^ 0xedb8_8320 : crc >> 1
            }
        }
        return crc ^ 0xffff_ffff
    }

    // MARK: - чтение чисел

    private static func u16(_ data: Data, _ offset: Int) -> UInt16 {
        guard offset + 2 <= data.count else { return 0 }
        return UInt16(data[offset]) | (UInt16(data[offset + 1]) << 8)
    }

    private static func u32(_ data: Data, _ offset: Int) -> UInt32 {
        guard offset + 4 <= data.count else { return 0 }
        return UInt32(data[offset])
            | (UInt32(data[offset + 1]) << 8)
            | (UInt32(data[offset + 2]) << 16)
            | (UInt32(data[offset + 3]) << 24)
    }
}
