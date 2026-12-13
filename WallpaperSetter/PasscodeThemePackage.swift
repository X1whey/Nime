import Foundation
import ImageIO

/// A validated, expanded set of passcode keycap PNGs from a `.passthm` ZIP package.
struct PasscodeThemePackage {
    struct Asset {
        let name: String
        let data: Data
    }

    enum PackageError: LocalizedError {
        case noKeycaps
        case invalidImage(String)
        case tooLarge

        var errorDescription: String? {
            switch self {
            case .noKeycaps:
                return "В .passthm не найдены PNG-клавиши с распознаваемыми именами."
            case .invalidImage(let name):
                return "Изображение клавиши «\(name)» повреждено или не поддерживается."
            case .tooLarge:
                return "После подготовки универсальной темы размер или число файлов превысило безопасный лимит."
            }
        }
    }

    private struct SourceKey {
        let locale: String?
        let digit: String
        let subtext: String
        let name: String
        let data: Data
    }

    private static let locales = ["en", "other", "ru", "uk", "es", "fr", "de", "it", "pt", "tr", "pl", "nl", "ja", "ko", "zh", "ar", "he"]
    private static let latinSubtext: [String: String] = [
        "0": "+", "2": "A B C", "3": "D E F", "4": "G H I", "5": "J K L",
        "6": "M N O", "7": "P Q R S", "8": "T U V", "9": "W X Y Z"
    ]
    private static let russianSubtext: [String: String] = [
        "2": "А Б В Г", "3": "Д Е Ж З", "4": "И Й К Л", "5": "М Н О П",
        "6": "Р С Т У", "7": "Ф Х Ц Ч", "8": "Ш Щ Ъ Ы", "9": "Ь Э Ю Я"
    ]
    private static let ukrainianSubtext: [String: String] = [
        "2": "А Б В Г", "3": "Д Е Ж З", "4": "І Ї Й К", "5": "Л М Н О",
        "6": "П Р С Т", "7": "У Ф Х Ц", "8": "Ч Ш Щ Ь", "9": "Ю Я"
    ]
    private static let maximumAssets = 2_000
    private static let maximumMatrixBytes = 256 * 1024 * 1024

    static func read(archive: URL, to destination: URL) throws -> [Asset] {
        let extraction = try ZipExtractor.extract(archive: archive, to: destination, allowedExtensions: ["passthm"])
        guard extraction.extractedCount > 0 else { throw PackageError.noKeycaps }

        var sourceKeys: [SourceKey] = []
        let fileManager = FileManager.default
        guard let enumerator = fileManager.enumerator(at: destination, includingPropertiesForKeys: [.isRegularFileKey], options: [.skipsHiddenFiles]) else {
            throw PackageError.noKeycaps
        }

        for case let url as URL in enumerator {
            guard url.pathExtension.lowercased() == "png" else { continue }
            let name = url.lastPathComponent
            guard let parsed = parse(name: name) else { continue }
            let data = try Data(contentsOf: url, options: .mappedIfSafe)
            guard data.count <= 12 * 1024 * 1024,
                  let source = CGImageSourceCreateWithData(data as CFData, nil),
                  let image = CGImageSourceCreateImageAtIndex(source, 0, nil),
                  image.width <= 2_048,
                  image.height <= 2_048 else {
                throw PackageError.invalidImage(name)
            }
            sourceKeys.append(SourceKey(locale: parsed.locale,
                                        digit: parsed.digit,
                                        subtext: parsed.subtext,
                                        name: name,
                                        data: data))
        }

        guard !sourceKeys.isEmpty else { throw PackageError.noKeycaps }
        return try buildMatrix(from: sourceKeys)
    }

    /// Expands a small keycap set to the locale and font-style filenames used by iOS.
    /// Source filenames are retained, and only image data from validated keycap PNGs is copied.
    private static func buildMatrix(from sources: [SourceKey]) throws -> [Asset] {
        var output: [String: Data] = [:]
        for source in sources where output[source.name] == nil {
            output[source.name] = source.data
        }

        let digits = Set(sources.map(\.digit)).sorted()
        for digit in digits {
            let candidates = sources.filter { $0.digit == digit }.sorted {
                localePriority($0.locale) == localePriority($1.locale)
                    ? $0.name.localizedStandardCompare($1.name) == .orderedAscending
                    : localePriority($0.locale) < localePriority($1.locale)
            }
            guard let source = candidates.first else { continue }

            for locale in locales {
                var labels = [String]()
                if let latin = latinSubtext[digit], !latin.isEmpty { labels.append(latin) }
                if locale == "ru", let cyrillic = russianSubtext[digit] { labels.append(cyrillic) }
                if locale == "uk", let cyrillic = ukrainianSubtext[digit] { labels.append(cyrillic) }
                if !source.subtext.isEmpty, !labels.contains(source.subtext) { labels.append(source.subtext) }

                for suffix in ["", "-bold"] {
                    insert(source.data, as: "\(locale)-\(digit)---white\(suffix).png", into: &output)
                    for label in labels {
                        insert(source.data, as: "\(locale)-\(digit)-\(label)--white\(suffix).png", into: &output)
                        let compactLabel = label.replacingOccurrences(of: " ", with: "")
                        if compactLabel != label {
                            insert(source.data, as: "\(locale)-\(digit)-\(compactLabel)--white\(suffix).png", into: &output)
                        }
                    }
                }
            }
            guard output.count <= maximumAssets else { throw PackageError.tooLarge }
        }

        let byteCount = output.values.reduce(Int64(0)) { $0 + Int64($1.count) }
        guard output.count <= maximumAssets, byteCount <= Int64(maximumMatrixBytes) else {
            throw PackageError.tooLarge
        }
        return output.keys.sorted().map { Asset(name: $0, data: output[$0]!) }
    }

    private static func insert(_ data: Data, as name: String, into output: inout [String: Data]) {
        if output[name] == nil { output[name] = data }
    }

    private static func localePriority(_ locale: String?) -> Int {
        guard let locale else { return 2 }
        switch locale.lowercased() {
        case "other": return 0
        case "en": return 1
        default: return 3
        }
    }

    private static func parse(name: String) -> (locale: String?, digit: String, subtext: String)? {
        let lowercased = name.lowercased()
        let suffix: String
        if lowercased.hasSuffix("--white-bold.png") {
            suffix = "--white-bold.png"
        } else if lowercased.hasSuffix("--white.png") {
            suffix = "--white.png"
        } else {
            return nil
        }

        let stem = String(name.dropLast(suffix.count))
        let fields = stem.split(separator: "-", maxSplits: 2, omittingEmptySubsequences: false).map(String.init)
        guard let first = fields.first else { return nil }

        let locale: String?
        let digit: String
        let subtext: String
        if first.count == 1, "0123456789*#".contains(first) {
            locale = nil
            digit = first
            subtext = fields.count > 1 ? fields[1] : ""
        } else {
            guard fields.count >= 2,
                  first.unicodeScalars.allSatisfy({ $0.isASCII && CharacterSet.letters.contains($0) }),
                  fields[1].count == 1,
                  "0123456789*#".contains(fields[1]) else { return nil }
            locale = first.lowercased()
            digit = fields[1]
            subtext = fields.count > 2 ? fields[2] : ""
        }
        guard subtext.count <= 32 else { return nil }
        return (locale, digit, subtext)
    }
}
