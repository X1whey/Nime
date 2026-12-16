import SwiftUI
import UIKit
import ImageIO
import Combine

private func editorHaptic() {
    UIImpactFeedbackGenerator(style: .light).impactOccurred()
}

enum PasscodeScreenMode {
    case apply
    case editor
}

enum PasscodeSliceMode: String, CaseIterable, Identifiable {
    case posterSlice
    case individualKeys

    var id: String { rawValue }
    var title: String {
        switch self {
        case .posterSlice: return L("Постер", "Poster Slice")
        case .individualKeys: return L("Отдельные клавиши", "Individual Keys")
        }
    }
}

enum PasscodeTelephonyTarget: String, CaseIterable, Identifiable {
    case all
    case version10
    case version9
    case version8

    var id: String { rawValue }
    var code: String {
        switch self {
        case .all: return "all"
        case .version10: return "10"
        case .version9: return "9"
        case .version8: return "8"
        }
    }
    var title: String {
        switch self {
        case .all: return L("Все (10 / 9 / 8)", "All (10 / 9 / 8)")
        case .version10: return "TelephonyUI-10"
        case .version9: return "TelephonyUI-9"
        case .version8: return "TelephonyUI-8"
        }
    }
}

enum PasscodeLanguageTarget: String, CaseIterable, Identifiable {
    case all
    case uk
    case ru
    case en
    case other
    case es
    case de
    case fr
    case pl
    case it
    case pt
    case tr
    case ja
    case ko
    case zh
    case ar
    case he

    var id: String { rawValue }
    var code: String {
        switch self {
        case .all: return "all"
        case .other: return "other"
        default: return rawValue
        }
    }
    var title: String {
        switch self {
        case .all: return L("Все языки", "All languages")
        case .uk: return L("Украинский (uk)", "Ukrainian (uk)")
        case .ru: return L("Русский (ru)", "Russian (ru)")
        case .en: return L("Английский (en)", "English (en)")
        case .other: return L("Другой / запасной", "Other / fallback")
        case .es: return "Español (es)"
        case .de: return "Deutsch (de)"
        case .fr: return "Français (fr)"
        case .pl: return "Polski (pl)"
        case .it: return "Italiano (it)"
        case .pt: return "Português (pt)"
        case .tr: return "Türkçe (tr)"
        case .ja: return "日本語 (ja)"
        case .ko: return "한국어 (ko)"
        case .zh: return "中文 (zh)"
        case .ar: return "العربية (ar)"
        case .he: return "עברית (he)"
        }
    }
}

enum PasscodeBoldTarget: String, CaseIterable, Identifiable {
    case both
    case boldOnly
    case regularOnly

    var id: String { rawValue }
    var code: String {
        switch self {
        case .both: return "both"
        case .boldOnly: return "bold"
        case .regularOnly: return "regular"
        }
    }
    var title: String {
        switch self {
        case .both: return L("Обычный + жирный", "Regular + bold")
        case .boldOnly: return L("Только жирный", "Bold only")
        case .regularOnly: return L("Только обычный", "Regular only")
        }
    }
}

struct PasscodeEditorKey: Identifiable {
    let digit: String
    let letters: String
    let row: Int
    let col: Int
    var id: String { digit }
}

enum PasscodeEditorLayout {
    static let buttonDiameter: CGFloat = 75.0
    static let gridWidth: CGFloat = 305.0
    static let gridHeight: CGFloat = 1148.0 / 3.0
    static let colWidth: CGFloat = 305.0 / 3.0
    static let rowHeight: CGFloat = 1148.0 / 12.0

    static let buttons: [PasscodeEditorKey] = [
        PasscodeEditorKey(digit: "1", letters: "", row: 0, col: 0),
        PasscodeEditorKey(digit: "2", letters: "A B C", row: 0, col: 1),
        PasscodeEditorKey(digit: "3", letters: "D E F", row: 0, col: 2),
        PasscodeEditorKey(digit: "4", letters: "G H I", row: 1, col: 0),
        PasscodeEditorKey(digit: "5", letters: "J K L", row: 1, col: 1),
        PasscodeEditorKey(digit: "6", letters: "M N O", row: 1, col: 2),
        PasscodeEditorKey(digit: "7", letters: "P Q R S", row: 2, col: 0),
        PasscodeEditorKey(digit: "8", letters: "T U V", row: 2, col: 1),
        PasscodeEditorKey(digit: "9", letters: "W X Y Z", row: 2, col: 2),
        PasscodeEditorKey(digit: "0", letters: "+", row: 3, col: 1)
    ]

    static let subtexts: [String: String] = [
        "0": "+", "1": "", "2": "A B C", "3": "D E F",
        "4": "G H I", "5": "J K L", "6": "M N O",
        "7": "P Q R S", "8": "T U V", "9": "W X Y Z"
    ]
}

enum PasscodeEditorLocales {
    static let all: [String] = [
        "en", "other", "ru", "uk", "es", "fr", "de", "it", "pt", "tr", "pl", "nl", "ja", "ko", "zh", "ar", "he"
    ]
    static let cyrillicRU: [String: String] = [
        "2": "А Б В Г", "3": "Д Е Ж З", "4": "И Й К Л", "5": "М Н О П",
        "6": "Р С Т У", "7": "Ф Х Ц Ч", "8": "Ш Щ Ъ Ы", "9": "Ь Э Ю Я"
    ]
    static let cyrillicUK: [String: String] = [
        "2": "А Б В Г", "3": "Д Е Ж З", "4": "І Ї Й К", "5": "Л М Н О",
        "6": "П Р С Т", "7": "У Ф Х Ц", "8": "Ч Ш Щ Ь", "9": "Ю Я"
    ]
}

enum PasscodeEditorImageEngine {
    static func safeImageFromData(_ data: Data, maxDimension: CGFloat = 2048) -> UIImage? {
        let options = [kCGImageSourceShouldCache: false] as CFDictionary
        guard let source = CGImageSourceCreateWithData(data as CFData, options) else {
            return UIImage(data: data).map { normalizeAndDownsample($0, maxDimension: maxDimension) }
        }
        let downsampleOptions = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: maxDimension
        ] as CFDictionary
        if let cgImage = CGImageSourceCreateThumbnailAtIndex(source, 0, downsampleOptions) {
            return UIImage(cgImage: cgImage)
        }
        return UIImage(data: data).map { normalizeAndDownsample($0, maxDimension: maxDimension) }
    }

    static func normalizeAndDownsample(_ image: UIImage, maxDimension: CGFloat = 2048) -> UIImage {
        let size = image.size
        guard size.width > 0, size.height > 0 else { return image }
        let scale = min(1.0, maxDimension / max(size.width, size.height))
        let targetSize = CGSize(width: max(1, floor(size.width * scale)), height: max(1, floor(size.height * scale)))
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1.0
        format.opaque = false
        let renderer = UIGraphicsImageRenderer(size: targetSize, format: format)
        return renderer.image { _ in image.draw(in: CGRect(origin: .zero, size: targetSize)) }
    }

    static func slicePoster(image: UIImage, zoom: CGFloat = 1.0, offset: CGPoint = .zero, maskToCircles: Bool = false) -> [String: UIImage] {
        let normalized = normalizeAndDownsample(image, maxDimension: 2048)
        let imgW = normalized.size.width
        let imgH = normalized.size.height
        guard imgW > 0, imgH > 0 else { return [:] }

        let gridW: CGFloat = 915.0
        let gridH: CGFloat = 1148.0
        let colW: CGFloat = 305.0
        let rowH: CGFloat = 287.0
        let imgAspect = imgW / imgH
        let gridAspect = gridW / gridH
        let safeZoom = max(0.2, min(5.0, zoom))
        let scaledW: CGFloat
        let scaledH: CGFloat
        if imgAspect > gridAspect {
            scaledH = gridH * safeZoom
            scaledW = scaledH * imgAspect
        } else {
            scaledW = gridW * safeZoom
            scaledH = scaledW / imgAspect
        }
        let imageX = (gridW - scaledW) / 2.0 + offset.x * 3.0
        let imageY = (gridH - scaledH) / 2.0 + offset.y * 3.0

        var results: [String: UIImage] = [:]
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1.0
        format.opaque = false

        for btn in PasscodeEditorLayout.buttons {
            if maskToCircles {
                let cellX = CGFloat(btn.col) * colW
                let cellY = CGFloat(btn.row) * rowH
                let btnCenterX = cellX + colW / 2.0
                let btnCenterY = cellY + rowH / 2.0
                let d: CGFloat = 225.0
                let circleOriginX = btnCenterX - d / 2.0
                let circleOriginY = btnCenterY - d / 2.0
                let tileSize = CGSize(width: d, height: d)
                let destX = imageX - circleOriginX
                let destY = imageY - circleOriginY
                let renderer = UIGraphicsImageRenderer(size: tileSize, format: format)
                let tile = autoreleasepool {
                    renderer.image { _ in
                        let circlePath = UIBezierPath(ovalIn: CGRect(x: 0, y: 0, width: d, height: d))
                        circlePath.addClip()
                        normalized.draw(in: CGRect(x: destX, y: destY, width: scaledW, height: scaledH))
                    }
                }
                results[btn.digit] = tile
            } else {
                let isZeroSeamless = (btn.digit == "0")
                let tileW: CGFloat = isZeroSeamless ? gridW : colW
                let tileH: CGFloat = rowH
                let tileSize = CGSize(width: tileW, height: tileH)
                let cellX: CGFloat = isZeroSeamless ? 0.0 : CGFloat(btn.col) * colW
                let cellY = CGFloat(btn.row) * rowH
                let destX = imageX - cellX
                let destY = imageY - cellY
                let renderer = UIGraphicsImageRenderer(size: tileSize, format: format)
                let tile = autoreleasepool {
                    renderer.image { _ in
                        normalized.draw(in: CGRect(x: destX, y: destY, width: scaledW, height: scaledH))
                    }
                }
                results[btn.digit] = tile
            }
        }
        return results
    }

    static func scaled(_ image: UIImage, scaleX: CGFloat, scaleY: CGFloat) -> UIImage {
        let safeX = max(0.1, scaleX)
        let safeY = max(0.1, scaleY)
        if abs(safeX - 1.0) < 0.001 && abs(safeY - 1.0) < 0.001 { return image }
        let targetSize = CGSize(
            width: max(1, floor(image.size.width * safeX)),
            height: max(1, floor(image.size.height * safeY))
        )
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1.0
        format.opaque = false
        return UIGraphicsImageRenderer(size: targetSize, format: format).image { _ in
            image.draw(in: CGRect(origin: .zero, size: targetSize))
        }
    }

    static func cropToCircle(image: UIImage, targetSize: CGSize = CGSize(width: 225, height: 225), circleDiameter: CGFloat = 222.0, zoom: CGFloat = 1.0, offset: CGPoint = .zero) -> UIImage? {
        let normalized = normalizeAndDownsample(image, maxDimension: 1024)
        let imgW = normalized.size.width
        let imgH = normalized.size.height
        guard imgW > 0, imgH > 0 else { return nil }

        let safeZoom = max(0.2, min(5.0, zoom))
        let baseScale = max(circleDiameter / imgW, circleDiameter / imgH) * safeZoom
        let scaledW = imgW * baseScale
        let scaledH = imgH * baseScale
        let circleX = (targetSize.width - circleDiameter) / 2.0
        let circleY = (targetSize.height - circleDiameter) / 2.0
        let destX = circleX + (circleDiameter - scaledW) / 2.0 + offset.x * 3.0
        let destY = circleY + (circleDiameter - scaledH) / 2.0 + offset.y * 3.0

        let format = UIGraphicsImageRendererFormat()
        format.scale = 1.0
        format.opaque = false
        let renderer = UIGraphicsImageRenderer(size: targetSize, format: format)
        return renderer.image { _ in
            let circlePath = UIBezierPath(ovalIn: CGRect(x: circleX, y: circleY, width: circleDiameter, height: circleDiameter))
            circlePath.addClip()
            normalized.draw(in: CGRect(x: destX, y: destY, width: scaledW, height: scaledH))
        }
    }
}

struct PasscodeThemeEditorError: LocalizedError {
    let message: String
    var errorDescription: String? { message }
}

enum PasscodeThemePackager {
    static func buildPayload(keys: [String: UIImage], telephonyVersion: String = "all", language: PasscodeLanguageTarget = .all, bold: PasscodeBoldTarget = .both) throws -> PasscodeThemeInstaller.ThemePayload {
        guard !keys.isEmpty else { throw PasscodeThemeEditorError(message: L("Добавь хотя бы одну клавишу перед установкой.", "Add at least one key before applying.")) }
        let version = (telephonyVersion == "all" || telephonyVersion.isEmpty) ? "10" : telephonyVersion
        let entries = try imageEntries(keys: keys, language: language, bold: bold)
        var files: [String: Data] = [:]
        for entry in entries { files[entry.name] = entry.data }
        guard !files.isEmpty else { throw PasscodeThemeEditorError(message: L("Не удалось подготовить изображения темы.", "Could not prepare theme images.")) }
        return PasscodeThemeInstaller.ThemePayload(version: version, files: files)
    }

    static func buildPassthm(keys: [String: UIImage], telephonyVersion: String = "all", language: PasscodeLanguageTarget = .all, bold: PasscodeBoldTarget = .both) throws -> Data {
        guard !keys.isEmpty else { throw PasscodeThemeEditorError(message: L("Добавь хотя бы одну клавишу перед экспортом.", "Add at least one key before export.")) }
        let versions: [String]
        if telephonyVersion == "all" || telephonyVersion.isEmpty {
            versions = ["10", "9", "8"]
        } else {
            versions = [telephonyVersion]
        }
        let entries = try imageEntries(keys: keys, language: language, bold: bold)
        guard !entries.isEmpty else { throw PasscodeThemeEditorError(message: L("Не удалось подготовить изображения темы.", "Could not prepare theme images.")) }

        var zipData = Data()
        var centralDirectory = Data()
        var centralDirCount: UInt16 = 0
        func addEntry(name: String, content: Data) {
            guard let nameData = name.data(using: .utf8) else { return }
            let crc = crc32(content)
            let localHeader = makeLocalFileHeader(name: nameData, content: content, crc: crc)
            let offset = UInt32(zipData.count)
            zipData.append(localHeader)
            zipData.append(content)
            centralDirectory.append(makeCentralDirEntry(name: nameData, content: content, crc: crc, offset: offset))
            centralDirCount += 1
        }

        for version in versions {
            let directory = "TelephonyUI-\(version)"
            addEntry(name: "\(directory)/_big", content: Data())
            for entry in entries { addEntry(name: "\(directory)/\(entry.name)", content: entry.data) }
        }
        let cdOffset = UInt32(zipData.count)
        let cdSize = UInt32(centralDirectory.count)
        zipData.append(centralDirectory)
        zipData.append(makeEndRecord(count: centralDirCount, size: cdSize, offset: cdOffset))
        return zipData
    }

    private struct Entry {
        let name: String
        let data: Data
    }

    private static func imageEntries(keys: [String: UIImage], language: PasscodeLanguageTarget, bold: PasscodeBoldTarget) throws -> [Entry] {
        let langs: [String]
        if language == .all {
            langs = PasscodeEditorLocales.all
        } else {
            langs = language.code == "other" ? ["other"] : [language.code, "other"]
        }
        let boldSuffixes: [String]
        switch bold {
        case .both: boldSuffixes = ["", "-bold"]
        case .boldOnly: boldSuffixes = ["-bold"]
        case .regularOnly: boldSuffixes = [""]
        }

        var entries: [Entry] = []
        var seen = Set<String>()
        func add(_ name: String, _ data: Data) {
            guard !seen.contains(name) else { return }
            seen.insert(name)
            entries.append(Entry(name: name, data: data))
        }

        for (digit, image) in keys.sorted(by: { $0.key < $1.key }) {
            guard let pngData = image.pngData() else {
                throw PasscodeThemeEditorError(message: L("Клавиша \(digit) не смогла сохраниться в PNG.", "Key \(digit) could not be encoded as PNG."))
            }
            let stdSubtext = PasscodeEditorLayout.subtexts[digit] ?? ""
            for lang in langs {
                for bld in boldSuffixes {
                    add("\(lang)-\(digit)---white\(bld).png", pngData)
                    if !stdSubtext.isEmpty {
                        add("\(lang)-\(digit)-\(stdSubtext)--white\(bld).png", pngData)
                        let noSpace = stdSubtext.replacingOccurrences(of: " ", with: "")
                        if noSpace != stdSubtext {
                            add("\(lang)-\(digit)-\(noSpace)--white\(bld).png", pngData)
                        }
                    }
                    if (lang == "ru" || language == .all), let ruSub = PasscodeEditorLocales.cyrillicRU[digit] {
                        add("\(lang)-\(digit)-\(ruSub)--white\(bld).png", pngData)
                    }
                    if (lang == "uk" || language == .all), let ukSub = PasscodeEditorLocales.cyrillicUK[digit] {
                        add("\(lang)-\(digit)-\(ukSub)--white\(bld).png", pngData)
                    }
                }
            }
        }
        return entries
    }

    private static func makeLocalFileHeader(name: Data, content: Data, crc: UInt32) -> Data {
        var d = Data()
        d.appendLE32(0x04034b50)
        d.appendLE16(20)
        d.appendLE16(0x0800)
        d.appendLE16(0)
        d.appendLE16(0)
        d.appendLE16(0)
        d.appendLE32(crc)
        d.appendLE32(UInt32(content.count))
        d.appendLE32(UInt32(content.count))
        d.appendLE16(UInt16(name.count))
        d.appendLE16(0)
        d.append(name)
        return d
    }

    private static func makeCentralDirEntry(name: Data, content: Data, crc: UInt32, offset: UInt32) -> Data {
        var d = Data()
        d.appendLE32(0x02014b50)
        d.appendLE16(20)
        d.appendLE16(20)
        d.appendLE16(0x0800)
        d.appendLE16(0)
        d.appendLE16(0)
        d.appendLE16(0)
        d.appendLE32(crc)
        d.appendLE32(UInt32(content.count))
        d.appendLE32(UInt32(content.count))
        d.appendLE16(UInt16(name.count))
        d.appendLE16(0)
        d.appendLE16(0)
        d.appendLE16(0)
        d.appendLE16(0)
        d.appendLE32(0)
        d.appendLE32(offset)
        d.append(name)
        return d
    }

    private static func makeEndRecord(count: UInt16, size: UInt32, offset: UInt32) -> Data {
        var d = Data()
        d.appendLE32(0x06054b50)
        d.appendLE16(0)
        d.appendLE16(0)
        d.appendLE16(count)
        d.appendLE16(count)
        d.appendLE32(size)
        d.appendLE32(offset)
        d.appendLE16(0)
        return d
    }

    private static func crc32(_ data: Data) -> UInt32 {
        var crc: UInt32 = 0xFFFF_FFFF
        for byte in data {
            var b = UInt32(byte)
            for _ in 0..<8 {
                let mixed = (crc ^ b) & 1
                crc >>= 1
                if mixed != 0 { crc ^= 0xEDB8_8320 }
                b >>= 1
            }
        }
        return ~crc
    }
}

private extension Data {
    mutating func appendLE16(_ v: UInt16) {
        var x = v.littleEndian
        Swift.withUnsafeBytes(of: &x) { append(contentsOf: $0) }
    }
    mutating func appendLE32(_ v: UInt32) {
        var x = v.littleEndian
        Swift.withUnsafeBytes(of: &x) { append(contentsOf: $0) }
    }
}

struct PasscodeExportItem: Identifiable {
    let id = UUID()
    let url: URL
}

final class PasscodeThemeEditorModel: ObservableObject {
    static let baseResolutionWidth = 1170
    static let baseResolutionHeight = 2532

    @Published var sliceMode: PasscodeSliceMode = .posterSlice
    @Published var posterImage: UIImage?
    @Published var posterZoom: CGFloat = 1.0
    @Published var posterOffset: CGPoint = .zero
    @Published var maskToCircles: Bool = false
    @Published var slicedKeys: [String: UIImage] = [:]
    @Published var customKeys: [String: UIImage] = [:]
    @Published var rawIndividualImages: [String: UIImage] = [:]
    @Published var individualOffsets: [String: CGPoint] = [:]
    @Published var individualZooms: [String: CGFloat] = [:]
    @Published var targetVersion: PasscodeTelephonyTarget = .all
    @Published var useCustomResolution: Bool = false
    @Published var customWidthOffset: Int = 0
    @Published var customHeightOffset: Int = 0
    @Published var exportItem: PasscodeExportItem?
    @Published var errorMessage: String?

    var effectiveKeys: [String: UIImage] {
        sliceMode == .posterSlice ? slicedKeys : customKeys
    }

    var targetResolutionWidth: Int {
        max(585, Self.baseResolutionWidth + customWidthOffset)
    }

    var targetResolutionHeight: Int {
        max(1266, Self.baseResolutionHeight + customHeightOffset)
    }

    var resolutionScaleX: CGFloat {
        CGFloat(targetResolutionWidth) / CGFloat(Self.baseResolutionWidth)
    }

    var resolutionScaleY: CGFloat {
        CGFloat(targetResolutionHeight) / CGFloat(Self.baseResolutionHeight)
    }

    var bothOffsetLabel: String {
        customWidthOffset == customHeightOffset
            ? "\(customWidthOffset)"
            : "\(customWidthOffset)/\(customHeightOffset)"
    }

    private func scaleForResolution(_ image: UIImage) -> UIImage {
        guard useCustomResolution else { return image }
        return PasscodeEditorImageEngine.scaled(image, scaleX: resolutionScaleX, scaleY: resolutionScaleY)
    }

    private func scaleKeys(_ keys: [String: UIImage]) -> [String: UIImage] {
        guard useCustomResolution else { return keys }
        return keys.mapValues { scaleForResolution($0) }
    }

    func setPosterImage(_ image: UIImage) {
        posterImage = PasscodeEditorImageEngine.normalizeAndDownsample(image, maxDimension: 2048)
        posterZoom = 1.0
        posterOffset = .zero
        updatePosterSlicing()
    }

    func updatePosterSlicing() {
        guard let image = posterImage else {
            slicedKeys = [:]
            return
        }
        let raw = PasscodeEditorImageEngine.slicePoster(
            image: image,
            zoom: posterZoom,
            offset: posterOffset,
            maskToCircles: maskToCircles
        )
        slicedKeys = scaleKeys(raw)
    }

    func resetPosterPosition() {
        posterZoom = 1.0
        posterOffset = .zero
        updatePosterSlicing()
    }

    func setIndividualKey(digit: String, image: UIImage) {
        let normalized = PasscodeEditorImageEngine.normalizeAndDownsample(image, maxDimension: 1024)
        rawIndividualImages[digit] = normalized
        individualOffsets[digit] = .zero
        individualZooms[digit] = 1.0
        if let cropped = PasscodeEditorImageEngine.cropToCircle(
            image: normalized,
            targetSize: CGSize(width: 225, height: 225),
            circleDiameter: 222.0,
            zoom: 1.0,
            offset: .zero
        ) {
            customKeys[digit] = scaleForResolution(cropped)
        }
        errorMessage = nil
    }

    func clearIndividualKey(digit: String) {
        customKeys.removeValue(forKey: digit)
        rawIndividualImages.removeValue(forKey: digit)
        individualOffsets.removeValue(forKey: digit)
        individualZooms.removeValue(forKey: digit)
    }

    func fillTenCirclesFromPoster() {
        guard posterImage != nil else { return }
        maskToCircles = true
        updatePosterSlicing()
        let keys = slicedKeys
        guard !keys.isEmpty else { return }
        for (digit, image) in keys {
            rawIndividualImages[digit] = image
            individualOffsets[digit] = .zero
            individualZooms[digit] = 1.0
            customKeys[digit] = image
        }
        sliceMode = .individualKeys
        slicedKeys = [:]
        errorMessage = nil
    }

    func adopt(keys: [String: UIImage]) {
        clearAll()
        for (digit, image) in keys {
            rawIndividualImages[digit] = image
            individualOffsets[digit] = .zero
            individualZooms[digit] = 1.0
            let cropped = PasscodeEditorImageEngine.cropToCircle(
                image: image,
                targetSize: CGSize(width: 225, height: 225),
                circleDiameter: 222.0,
                zoom: 1.0,
                offset: .zero
            ) ?? image
            customKeys[digit] = scaleForResolution(cropped)
        }
        sliceMode = .individualKeys
        errorMessage = nil
    }

    func refreshForResolutionSettings() {
        if sliceMode == .posterSlice {
            updatePosterSlicing()
        }
        if sliceMode == .individualKeys {
            for (digit, normalized) in rawIndividualImages {
                if let cropped = PasscodeEditorImageEngine.cropToCircle(
                    image: normalized,
                    targetSize: CGSize(width: 225, height: 225),
                    circleDiameter: 222.0,
                    zoom: 1.0,
                    offset: .zero
                ) {
                    customKeys[digit] = scaleForResolution(cropped)
                }
            }
        }
    }

    func setCustomResolutionEnabled(_ enabled: Bool) {
        useCustomResolution = enabled
        refreshForResolutionSettings()
    }

    func adjustWidthOffset(by delta: Int) {
        customWidthOffset = max(-200, min(200, customWidthOffset + delta))
        refreshForResolutionSettings()
    }

    func adjustHeightOffset(by delta: Int) {
        customHeightOffset = max(-400, min(400, customHeightOffset + delta))
        refreshForResolutionSettings()
    }

    func adjustBothOffsets(by delta: Int) {
        customWidthOffset = max(-200, min(200, customWidthOffset + delta))
        customHeightOffset = max(-400, min(400, customHeightOffset + delta))
        refreshForResolutionSettings()
    }

    func clearAll() {
        posterImage = nil
        posterZoom = 1.0
        posterOffset = .zero
        maskToCircles = false
        slicedKeys = [:]
        customKeys = [:]
        rawIndividualImages = [:]
        individualOffsets = [:]
        individualZooms = [:]
        useCustomResolution = false
        customWidthOffset = 0
        customHeightOffset = 0
        errorMessage = nil
    }

    func exportPassthm() -> URL? {
        let keys = effectiveKeys
        guard !keys.isEmpty else {
            errorMessage = L("Добавь хотя бы одну клавишу перед экспортом.", "Add at least one key before export.")
            return nil
        }
        do {
            let data = try PasscodeThemePackager.buildPassthm(
                keys: keys,
                telephonyVersion: targetVersion.code,
                language: .all,
                bold: .both
            )
            let url = FileManager.default.temporaryDirectory
                .appendingPathComponent("Nime-Custom-\(Int(Date().timeIntervalSince1970)).passthm")
            try data.write(to: url, options: .atomic)
            errorMessage = nil
            exportItem = PasscodeExportItem(url: url)
            return url
        } catch {
            errorMessage = error.localizedDescription
            return nil
        }
    }
}

struct PasscodeShareSheet: UIViewControllerRepresentable {
    let items: [Any]

    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: items, applicationActivities: nil)
    }

    func updateUIViewController(_ controller: UIActivityViewController, context: Context) {}
}

struct PasscodeEditorPreviewView: View {
    @ObservedObject var editor: PasscodeThemeEditorModel
    @State private var dragStartOffset: CGPoint = .zero
    @State private var isDragging = false

    var body: some View {
        let scale: CGFloat = 0.72
        let btnD = PasscodeEditorLayout.buttonDiameter * scale
        let colW = PasscodeEditorLayout.colWidth * scale
        let rowH = PasscodeEditorLayout.rowHeight * scale
        let gridW = PasscodeEditorLayout.gridWidth * scale
        let gridH = PasscodeEditorLayout.gridHeight * scale
        let isPoster = editor.sliceMode == .posterSlice && editor.posterImage != nil
        let isSeamless = isPoster && !editor.maskToCircles

        ZStack {
            RoundedRectangle(cornerRadius: 24, style: .continuous)
                .fill(Color(red: 0.07, green: 0.07, blue: 0.09))
            LinearGradient(
                colors: [Color.white.opacity(0.06), Color.clear, Color.black.opacity(0.35)],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
            .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))

            VStack(spacing: 10) {
                ZStack {
                    if isSeamless, let poster = editor.posterImage {
                        posterLayer(poster: poster, gridW: gridW, gridH: gridH, scale: scale)
                    }

                    ForEach(PasscodeEditorLayout.buttons, id: \.digit) { btn in
                        let cx = CGFloat(btn.col) * colW + colW / 2.0
                        let cy = CGFloat(btn.row) * rowH + rowH / 2.0
                        keypadButton(btn: btn, btnD: btnD, scale: scale, isSeamless: isSeamless)
                            .position(x: cx, y: cy)
                    }
                }
                .frame(width: gridW, height: gridH)
                .clipped()
                .contentShape(Rectangle())
                .gesture(
                    DragGesture(minimumDistance: 1)
                        .onChanged { value in
                            guard isPoster else { return }
                            if !isDragging {
                                isDragging = true
                                dragStartOffset = editor.posterOffset
                            }
                            editor.posterOffset = CGPoint(
                                x: dragStartOffset.x + value.translation.width / scale,
                                y: dragStartOffset.y + value.translation.height / scale
                            )
                            editor.updatePosterSlicing()
                        }
                        .onEnded { _ in
                            isDragging = false
                            dragStartOffset = editor.posterOffset
                        }
                )

                if isPoster {
                    HStack(spacing: 5) {
                        Image(systemName: "hand.draw.fill")
                            .font(.system(size: 10))
                        Text(L("Перетащи превью, чтобы подвинуть постер", "Drag preview to reposition"))
                            .font(.system(size: 11, weight: .medium))
                    }
                    .foregroundStyle(.white.opacity(0.65))
                    .padding(.horizontal, 10)
                    .padding(.vertical, 4)
                    .background(Capsule().fill(Color.white.opacity(0.08)))
                }
            }
            .padding(.vertical, 14)
        }
        .frame(maxWidth: .infinity)
        .frame(height: 306)
        .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 24, style: .continuous)
                .stroke(Color.white.opacity(0.12), lineWidth: 1)
        )
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(L("Предпросмотр клавиатуры код-пароля", "Passcode keypad preview"))
        .accessibilityIdentifier("passcode-editor-preview")
    }

    @ViewBuilder
    private func posterLayer(poster: UIImage, gridW: CGFloat, gridH: CGFloat, scale: CGFloat) -> some View {
        let imgW = poster.size.width
        let imgH = poster.size.height
        let imgAspect = imgW > 0 && imgH > 0 ? imgW / imgH : 1
        let gridAspect = gridW / gridH
        let dims: CGSize = imgAspect > gridAspect
            ? CGSize(width: gridH * editor.posterZoom * imgAspect, height: gridH * editor.posterZoom)
            : CGSize(width: gridW * editor.posterZoom, height: gridW * editor.posterZoom / imgAspect)
        Image(uiImage: poster)
            .resizable()
            .frame(width: dims.width, height: dims.height)
            .position(
                x: gridW / 2.0 + editor.posterOffset.x * scale,
                y: gridH / 2.0 + editor.posterOffset.y * scale
            )
    }

    @ViewBuilder
    private func keypadButton(btn: PasscodeEditorKey, btnD: CGFloat, scale: CGFloat, isSeamless: Bool) -> some View {
        ZStack {
            if isSeamless {
                Circle()
                    .fill(Color.white.opacity(0.12))
                    .frame(width: btnD, height: btnD)
                Circle()
                    .stroke(Color.white.opacity(0.35), lineWidth: 1.0)
                    .frame(width: btnD, height: btnD)
                VStack(spacing: 0) {
                    Text(btn.digit)
                        .font(.system(size: 26 * scale, weight: .light))
                        .foregroundStyle(.white.opacity(0.95))
                    if !btn.letters.isEmpty {
                        Text(btn.letters)
                            .font(.system(size: 8.5 * scale, weight: .semibold))
                            .kerning(0.8 * scale)
                            .foregroundStyle(.white.opacity(0.85))
                    }
                }
            } else if let image = editor.effectiveKeys[btn.digit] {
                Circle()
                    .fill(Color.white.opacity(0.08))
                    .frame(width: btnD, height: btnD)
                Image(uiImage: image)
                    .resizable()
                    .aspectRatio(contentMode: .fill)
                    .frame(width: btnD, height: btnD)
                    .clipShape(Circle())
                Circle()
                    .stroke(Color.white.opacity(0.25), lineWidth: 0.8)
                    .frame(width: btnD, height: btnD)
            } else {
                Circle()
                    .fill(Color.white.opacity(0.14))
                    .frame(width: btnD, height: btnD)
                Circle()
                    .stroke(Color.white.opacity(0.25), lineWidth: 0.8)
                    .frame(width: btnD, height: btnD)
                VStack(spacing: 0) {
                    Text(btn.digit)
                        .font(.system(size: 26 * scale, weight: .light))
                        .foregroundStyle(.white)
                    if !btn.letters.isEmpty {
                        Text(btn.letters)
                            .font(.system(size: 8.5 * scale, weight: .semibold))
                            .kerning(0.8 * scale)
                            .foregroundStyle(.white.opacity(0.85))
                    }
                }
            }
        }
        .frame(width: btnD, height: btnD)
    }
}
