import Foundation
import Compression

/// Минимальный разбор ZIP (store + deflate), без внешних зависимостей.
/// Нужен только для импорта .tendies-архивов.
enum ZipExtractor {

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

    static func extract(archive: URL, to destination: URL) throws {
        let data = try Data(contentsOf: archive, options: .mappedIfSafe)
        let entries = try centralDirectory(in: data)
        guard !entries.isEmpty else { throw ZipError.broken("пустой архив") }

        let fm = FileManager.default
        try fm.createDirectory(at: destination, withIntermediateDirectories: true)
        let base = destination.standardizedFileURL.path

        for entry in entries {
            var name = entry.name.replacingOccurrences(of: "\\", with: "/")
            name = name.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
            if name.isEmpty || name.hasPrefix("__MACOSX/") || name.hasSuffix("/") { continue }
            guard !name.split(separator: "/").contains("..") else { continue }

            let target = destination.appendingPathComponent(name)
            guard target.standardizedFileURL.path.hasPrefix(base + "/") else { continue }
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
        }
    }

    // MARK: - центральный каталог

    private static func centralDirectory(in data: Data) throws -> [Entry] {
        guard let eocd = lastEOCD(in: data) else { throw ZipError.broken("нет оглавления") }
        let count = Int(u16(data, eocd + 10))
        let cdOffset = Int(u32(data, eocd + 16))
        guard cdOffset > 0, cdOffset < data.count else { throw ZipError.broken("смещение оглавления") }

        var entries: [Entry] = []
        var p = cdOffset
        for _ in 0..<count {
            guard p + 46 <= data.count, u32(data, p) == 0x0201_4b50 else { break }
            let method = u16(data, p + 10)
            let compressed = Int(u32(data, p + 20))
            let uncompressed = Int(u32(data, p + 24))
            let nameLen = Int(u16(data, p + 28))
            let extraLen = Int(u16(data, p + 30))
            let commentLen = Int(u16(data, p + 32))
            let localOffset = Int(u32(data, p + 42))
            guard p + 46 + nameLen <= data.count else { throw ZipError.broken("имя вне файла") }
            let nameData = data.subdata(in: (p + 46)..<(p + 46 + nameLen))
            let name = String(data: nameData, encoding: .utf8) ?? ""
            entries.append(Entry(name: name,
                                 method: method,
                                 compressedSize: compressed,
                                 uncompressedSize: uncompressed,
                                 localOffset: localOffset))
            p += 46 + nameLen + extraLen + commentLen
        }
        return entries
    }

    private static func lastEOCD(in data: Data) -> Int? {
        let signature: UInt32 = 0x0605_4b50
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
        guard !input.isEmpty else { return Data() }
        var capacity = max(expected, 4096)
        for _ in 0..<5 {
            var output = Data(count: capacity)
            let written = output.withUnsafeMutableBytes { dst -> Int in
                guard let dstPtr = dst.bindMemory(to: UInt8.self).baseAddress else { return 0 }
                return input.withUnsafeBytes { src -> Int in
                    guard let srcPtr = src.bindMemory(to: UInt8.self).baseAddress else { return 0 }
                    return compression_decode_buffer(dstPtr, capacity, srcPtr, input.count, nil, COMPRESSION_ZLIB)
                }
            }
            if written > 0 {
                output.removeSubrange(written..<output.count)
                return output
            }
            capacity *= 4
        }
        throw ZipError.unsupported("не удалось распаковать поток deflate")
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
