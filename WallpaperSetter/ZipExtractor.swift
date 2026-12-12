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

        var errorDescription: String? {
            switch self {
            case .broken(let m): return "архив повреждён: \(m)"
            case .unsupported(let m): return "не поддержано: \(m)"
            }
        }
    }

    private struct Entry {
        let name: String
        let method: UInt16
        let compressedSize: Int
        let uncompressedSize: Int
        let localOffset: Int
    }

    /// Validate a candidate before marking it as selected in the UI.
    static func validate(archive: URL) throws {
        _ = try checkedArchive(archive)
    }

    static func extract(archive: URL, to destination: URL) throws -> (entryNames: [String], extractedCount: Int) {
        let (data, entries) = try checkedArchive(archive)
        let fm = FileManager.default
        try fm.createDirectory(at: destination, withIntermediateDirectories: true)
        let rootComponents = destination.standardizedFileURL.pathComponents
        var extractedCount = 0

        for entry in entries {
            var name = entry.name.replacingOccurrences(of: "\\", with: "/")
            name = name.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
            if name.isEmpty || name.hasPrefix("__MACOSX/") || name.hasSuffix("/") { continue }
            guard !name.split(separator: "/").contains("..") else { continue }

            // Append one component at a time and compare path components. String-prefix
            // containment fails for URLs with a trailing slash (and can admit sibling paths).
            let target = name.split(separator: "/").reduce(destination) { partial, component in
                partial.appendingPathComponent(String(component))
            }
            let targetComponents = target.standardizedFileURL.pathComponents
            guard targetComponents.count > rootComponents.count,
                  targetComponents.starts(with: rootComponents) else {
                throw ZipError.broken("путь «\(name)» выходит за пределы каталога распаковки")
            }
            try fm.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true)

            let payload = try rawPayload(data, entry: entry)
            let output: Data
            switch entry.method {
            case 0:
                output = payload
            case 8:
                output = try inflate(payload, expected: entry.uncompressedSize)
            default:
                throw ZipError.unsupported("метод сжатия \(entry.method) в «\(name)»")
            }
            try output.write(to: target, options: .atomic)
            extractedCount += 1
        }
        return (entries.map(\.name), extractedCount)
    }

    private static func checkedArchive(_ archive: URL) throws -> (Data, [Entry]) {
        let data = try Data(contentsOf: archive, options: .mappedIfSafe)
        guard data.count <= maximumExpandedBytes else {
            throw ZipError.unsupported("сжатый архив превышает лимит 512 МБ")
        }
        let entries = try centralDirectory(in: data)
        guard !entries.isEmpty else { throw ZipError.broken("пустой архив") }
        let expandedSize = entries.reduce(Int64(0)) { $0 + Int64($1.uncompressedSize) }
        guard expandedSize <= Int64(maximumExpandedBytes) else {
            throw ZipError.unsupported("распакованный архив превышает лимит 512 МБ")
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
            // ZIP names are UTF-8 when bit 11 is set; older archives commonly use a legacy
            // single-byte encoding. Preserve those names instead of silently dropping entries.
            let name = String(data: nameData, encoding: .utf8)
                ?? String(data: nameData, encoding: .isoLatin1)
                ?? ""
            entries.append(Entry(name: name,
                                 method: method,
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
        guard data.count >= 4 else { return nil }
        let lowerBound = max(0, data.count - 66_000)
        var index = data.count - 4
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
        guard !input.isEmpty else {
            guard expected == 0 else { throw ZipError.broken("пустые сжатые данные") }
            return Data()
        }
        guard expected > 0 else { throw ZipError.broken("размер распакованных данных не совпадает") }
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
