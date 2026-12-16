import Foundation
import UIKit
import Darwin
import CoreGraphics

/// Apple Wallet card artwork replacement.
///
/// Technique reference (own implementation): Facet (GPL-3.0, huami1314), HotSkins
/// (Dbxnzx) and HotCards (NaiveTomcat). Pass folders live in
/// /private/var/mobile/Library/Passes/Cards/<id>.pkpass, and the render cache lives
/// beside them in <id>.cache / <id>.pkcache. Replaced files keep the pass's original
/// artwork names and sizes. Cache leaves are overwritten with junk so Wallet redraws
/// the card from the .pkpass folder on the next open.
enum WalletError: LocalizedError {
    case accessDenied(String)
    case cardsNotFound(String)
    case noCards
    case invalidCardID
    case noArtworkFiles
    case imageInvalid
    case notRegularFile(String)
    case backupFailed(String)
    case writeFailed(String)
    case restoreFailed(String)
    case noBackup

    var errorDescription: String? {
        switch self {
        case .accessDenied(let detail):
            return L("Нет доступа к хранилищу карт Wallet: \(detail)", "No access to Wallet card storage: \(detail)")
        case .cardsNotFound(let detail):
            return L("Папка карт Wallet не найдена на устройстве: \(detail)", "Wallet cards folder not found on this device: \(detail)")
        case .noCards:
            return L("В Apple Wallet не найдено ни одной карты. Добавь карту в Wallet и повтори поиск.", "No cards found in Apple Wallet. Add a card to Wallet and search again.")
        case .invalidCardID:
            return L("Некорректный идентификатор карты Wallet; операция остановлена.", "Invalid Wallet card identifier; operation stopped.")
        case .noArtworkFiles:
            return L("У этой карты нет файлов обложки для замены. У Apple Card и Apple Cash нет статичной обложки — их оформить нельзя.", "This card has no cover files to replace. Apple Card and Apple Cash have no static cover, so they cannot be customized.")
        case .imageInvalid:
            return L("Не удалось подготовить выбранное изображение. Выбери другое фото.", "Could not prepare the selected image. Choose another photo.")
        case .notRegularFile(let path):
            return L("Путь не является обычным файлом, запись остановлена: \(path)", "Path is not a regular file, write stopped: \(path)")
        case .backupFailed(let detail):
            return L("Не удалось сохранить оригиналы перед изменением: \(detail)", "Could not save originals before changing: \(detail)")
        case .writeFailed(let detail):
            return L("Не удалось записать обложку карты: \(detail)", "Could not write the card cover: \(detail)")
        case .restoreFailed(let detail):
            return L("Не удалось вернуть оригиналы карты: \(detail)", "Could not restore card originals: \(detail)")
        case .noBackup:
            return L("В NIME нет сохранённой копии оригиналов этой карты.", "NIME has no saved original copy for this card.")
        }
    }
}

struct WalletCard: Identifiable, Equatable {
    let id: String
    let directory: String
    let title: String
    let organization: String
    let network: String
    let passType: String
    let thumbnailPNG: Data?
    var isCustomized: Bool

    var displayName: String {
        if !title.isEmpty { return title }
        if !organization.isEmpty { return organization }
        return id
    }

    var subtitle: String {
        var parts: [String] = []
        if !organization.isEmpty { parts.append(organization) }
        if !network.isEmpty { parts.append(network) }
        if parts.isEmpty { parts.append(passType.isEmpty ? id : passType) }
        return parts.joined(separator: " · ")
    }
}

/// Artwork file detection and rendering for Wallet cards.
enum WalletArtwork {
    enum Format: Equatable {
        case png
        case pdf
    }

    struct Kind: Equatable {
        let format: Format
        let size: CGSize
    }

    struct CropParameters: Equatable {
        var zoom: CGFloat = 1
        var offset: CGSize = .zero
    }

    static let cardSize = CGSize(width: 1536, height: 969)
    static let size3x = CGSize(width: 1536, height: 969)
    static let size2x = CGSize(width: 1024, height: 646)
    static let size1x = CGSize(width: 512, height: 323)
    static let rasterBases = ["cardbackgroundcombined", "background", "diffuse", "strip"]
    static let vectorBases = ["cardbackgroundcombined", "background", "strip"]

    /// Returns the output kind for a pass artwork file name, or nil for unrelated files.
    static func kind(forFileName name: String) -> Kind? {
        guard !name.isEmpty, !name.contains("/"), !name.contains("\\"), !name.contains("..") else { return nil }
        let lower = name.lowercased()
        let isPNG = lower.hasSuffix(".png")
        let isPDF = lower.hasSuffix(".pdf")
        guard isPNG || isPDF else { return nil }
        guard rasterBases.contains(where: { lower.hasPrefix($0) }) else { return nil }
        if isPDF {
            guard vectorBases.contains(where: { lower.hasPrefix($0) }) else { return nil }
            return Kind(format: .pdf, size: size3x)
        }
        if lower.contains("@3x") { return Kind(format: .png, size: size3x) }
        if lower.contains("@2x") { return Kind(format: .png, size: size2x) }
        return Kind(format: .png, size: size1x)
    }

    /// Only replaces artwork files that already exist in the pass folder.
    static func plannedFiles(existingFileNames: [String]) -> [String] {
        existingFileNames
            .filter { kind(forFileName: $0) != nil }
            .sorted()
    }

    static func normalizedImage(_ image: UIImage, maxDimension: CGFloat = 2560) -> UIImage {
        let size = image.size
        guard size.width > 0, size.height > 0 else { return image }
        let needsOrientation = image.imageOrientation != .up
        let longest = max(size.width, size.height)
        if !needsOrientation && longest <= maxDimension { return image }
        let scale = min(1, maxDimension / longest)
        let target = CGSize(width: max(1, floor(size.width * scale)), height: max(1, floor(size.height * scale)))
        return pngImage(from: image, size: target)
    }

    static func pngImage(from image: UIImage, size: CGSize) -> UIImage {
        guard image.size.width > 0, image.size.height > 0, size.width > 0, size.height > 0 else { return image }
        let scale = max(size.width / image.size.width, size.height / image.size.height)
        let scaled = CGSize(width: image.size.width * scale, height: image.size.height * scale)
        let origin = CGPoint(x: (size.width - scaled.width) / 2, y: (size.height - scaled.height) / 2)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        return UIGraphicsImageRenderer(size: size, format: format).image { _ in
            image.draw(in: CGRect(origin: origin, size: scaled))
        }
    }

    static func png(from image: UIImage, size: CGSize) -> Data? {
        pngImage(from: image, size: size).pngData()
    }

    /// Keeps the dragged image inside the viewport so no empty background is shown.
    static func clampedOffset(_ offset: CGSize, imageSize: CGSize, viewportSize: CGSize, zoom: CGFloat) -> CGSize {
        guard imageSize.width > 0, imageSize.height > 0, viewportSize.width > 0, viewportSize.height > 0 else { return .zero }
        let baseScale = max(viewportSize.width / imageSize.width, viewportSize.height / imageSize.height)
        let displayed = CGSize(width: imageSize.width * baseScale * zoom, height: imageSize.height * baseScale * zoom)
        let maxX = max(0, (displayed.width - viewportSize.width) / 2)
        let maxY = max(0, (displayed.height - viewportSize.height) / 2)
        return CGSize(width: min(maxX, max(-maxX, offset.width)),
                      height: min(maxY, max(-maxY, offset.height)))
    }

    private static func drawGeometry(imageSize: CGSize, viewportSize: CGSize, outputSize: CGSize,
                                     zoom: CGFloat, offset: CGSize) -> (origin: CGPoint, size: CGSize)? {
        guard imageSize.width > 0, imageSize.height > 0,
              viewportSize.width > 0, viewportSize.height > 0,
              outputSize.width > 0, outputSize.height > 0 else { return nil }
        let baseScale = max(viewportSize.width / imageSize.width, viewportSize.height / imageSize.height)
        let displayed = CGSize(width: imageSize.width * baseScale * zoom, height: imageSize.height * baseScale * zoom)
        let ratioX = outputSize.width / viewportSize.width
        let ratioY = outputSize.height / viewportSize.height
        let drawSize = CGSize(width: displayed.width * ratioX, height: displayed.height * ratioY)
        let drawOrigin = CGPoint(
            x: ((viewportSize.width - displayed.width) / 2 + offset.width) * ratioX,
            y: ((viewportSize.height - displayed.height) / 2 + offset.height) * ratioY
        )
        return (drawOrigin, drawSize)
    }

    /// Renders exactly what the crop viewport shows, at the requested output size.
    static func renderCroppedPNG(image: UIImage, crop: CropParameters, viewportSize: CGSize, outputSize: CGSize) -> Data? {
        let normalized = normalizedImage(image)
        guard let geometry = drawGeometry(imageSize: normalized.size, viewportSize: viewportSize,
                                          outputSize: outputSize, zoom: crop.zoom, offset: crop.offset) else { return nil }
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        return UIGraphicsImageRenderer(size: outputSize, format: format).image { _ in
            normalized.draw(in: CGRect(origin: geometry.origin, size: geometry.size))
        }.pngData()
    }

    static func renderCroppedPDF(image: UIImage, crop: CropParameters, viewportSize: CGSize, outputSize: CGSize) -> Data? {
        let normalized = normalizedImage(image)
        guard let geometry = drawGeometry(imageSize: normalized.size, viewportSize: viewportSize,
                                          outputSize: outputSize, zoom: crop.zoom, offset: crop.offset) else { return nil }
        let format = UIGraphicsPDFRendererFormat()
        let renderer = UIGraphicsPDFRenderer(bounds: CGRect(origin: .zero, size: outputSize), format: format)
        return renderer.pdfData { context in
            context.beginPage()
            normalized.draw(in: CGRect(origin: geometry.origin, size: geometry.size))
        }
    }

    static func image(fromArt data: Data) -> UIImage? {
        if let image = UIImage(data: data) { return image }
        guard let provider = CGDataProvider(data: data as CFData),
              let document = CGPDFDocument(provider),
              let page = document.page(at: 1) else { return nil }
        let rect = page.getBoxRect(.mediaBox)
        guard rect.width > 0, rect.height > 0 else { return nil }
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        return UIGraphicsImageRenderer(size: rect.size, format: format).image { context in
            let cg = context.cgContext
            cg.translateBy(x: 0, y: rect.height)
            cg.scaleBy(x: 1, y: -1)
            cg.drawPDFPage(page)
        }
    }

    static func thumbnail(fromArt data: Data, maxDimension: CGFloat = 480) -> Data? {
        guard let image = image(fromArt: data) else { return nil }
        let size = image.size
        guard size.width > 0, size.height > 0 else { return nil }
        let scale = min(1, maxDimension / max(size.width, size.height))
        let target = CGSize(width: max(1, floor(size.width * scale)), height: max(1, floor(size.height * scale)))
        return png(from: image, size: target)
    }
}

/// Reads and writes Wallet card files through Hotd0g.
final class WalletCardStore {
    static let tweakID = "wallet"
    static let cardsRoot = "/private/var/mobile/Library/Passes/Cards"
    static let passesRoot = "/private/var/mobile/Library/Passes"
    static let cacheExtensions = [".cache", ".pkcache"]
    static let cacheLeaves = ["FrontFace", "Preview", "PlaceHolder"]
    static let preferredArtNames = [
        "cardBackgroundCombined@3x.png",
        "cardBackgroundCombined@2x.png",
        "cardBackgroundCombined.png",
        "cardBackgroundCombined.pdf",
        "background@3x.png",
        "background@2x.png",
        "background.png",
        "strip@3x.png",
        "strip@2x.png",
        "strip.png",
        "diffuse@3x.png",
        "diffuse@2x.png",
        "diffuse.png",
    ]

    struct ApplyReport {
        let cardID: String
        let writtenFiles: Int
        let cacheFilesInvalidated: Int
        let backupCreated: Bool
    }

    private struct PreOperationState {
        let data: Data?
    }

    private let fileManager = FileManager.default
    let backupStore: TweakBackupStore

    init(backupStore: TweakBackupStore = TweakBackupStore()) {
        self.backupStore = backupStore
    }

    // MARK: - Path validation (pure, testable)

    static func normalize(_ path: String) -> String {
        path.hasPrefix("/var/") ? "/private" + path : path
    }

    static func isSafeCardID(_ id: String) -> Bool {
        guard !id.isEmpty, id.count <= 200,
              id != ".", id != "..",
              !id.contains("/"), !id.contains("\\"), !id.contains(".."),
              !id.unicodeScalars.contains(where: { $0.value < 0x20 || $0.value == 0x7f }) else { return false }
        return true
    }

    static func isAllowedCardsRoot(_ path: String) -> Bool {
        let normalized = normalize(path)
        return normalized == cardsRoot || normalized == passesRoot || normalized.hasPrefix(cardsRoot + "/")
    }

    static func isAllowedTweakPath(_ path: String, cardID: String, root: String) -> Bool {
        guard isSafeCardID(cardID) else { return false }
        let normalized = normalize(path)
        let normalizedRoot = normalize(root)
        let passPrefix = normalizedRoot + "/" + cardID + ".pkpass/"
        if normalized.hasPrefix(passPrefix) {
            let leaf = String(normalized.dropFirst(passPrefix.count))
            return !leaf.isEmpty && !leaf.contains("/") && WalletArtwork.kind(forFileName: leaf) != nil
        }
        for ext in cacheExtensions {
            let cachePrefix = normalizedRoot + "/" + cardID + ext + "/"
            if normalized.hasPrefix(cachePrefix) {
                let leaf = String(normalized.dropFirst(cachePrefix.count))
                return cacheLeaves.contains(leaf)
            }
        }
        return false
    }

    static func passDirectory(cardID: String, root: String) -> String? {
        guard isSafeCardID(cardID), isAllowedCardsRoot(root) else { return nil }
        return normalize(root) + "/" + cardID + ".pkpass"
    }

    static func parsePassJSON(_ data: Data) -> (title: String, organization: String, network: String, passType: String) {
        guard let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return ("", "", "", "")
        }
        let organization = object["organizationName"] as? String ?? ""
        let logo = object["logoText"] as? String ?? ""
        let description = object["description"] as? String ?? ""
        let passType = object["passTypeIdentifier"] as? String ?? ""
        var network = ""
        if let payment = object["paymentInformation"] as? [String: Any] {
            network = payment["network"] as? String ?? ""
        }
        if network.isEmpty, let nfc = object["nfc"] as? [String: Any] {
            network = nfc["message"] as? String ?? ""
        }
        var title = logo
        if title.isEmpty { title = description }
        if title.isEmpty { title = organization }
        return (title, organization, network, passType)
    }

    static func isDirectory(_ path: String) -> Bool {
        var info = stat()
        guard lstat(path, &info) == 0 else { return false }
        return (info.st_mode & S_IFMT) == S_IFDIR
    }

    // MARK: - Hotd0g access

    private func acquire(path: String, handles: inout [Int64]) -> (ok: Bool, resolved: String, detail: String) {
        if !Engine.connected { _ = Engine.connect() }
        let direct = Engine.grant(path: path)
        if direct.ok {
            if direct.handle >= 0 { handles.append(direct.handle) }
            return (true, direct.resolvedPath.isEmpty ? path : direct.resolvedPath, direct.detail)
        }
        if direct.handle >= 0 { Engine.releaseGrant(handle: direct.handle) }
        let inode = Engine.grantByInode(path: path)
        if inode.ok {
            if inode.handle >= 0 { handles.append(inode.handle) }
            return (true, inode.resolvedPath.isEmpty ? path : inode.resolvedPath, inode.detail)
        }
        if inode.handle >= 0 { Engine.releaseGrant(handle: inode.handle) }
        return (false, path, "bookmark: \(direct.detail); inode: \(inode.detail)")
    }

    private func acquireCardsRoot(handles: inout [Int64]) throws -> String {
        var details: [String] = []
        for candidate in [Self.cardsRoot, Self.passesRoot] {
            let grant = acquire(path: candidate, handles: &handles)
            guard grant.ok else {
                details.append("\(candidate): \(grant.detail)")
                continue
            }
            var root = Self.normalize(grant.resolved)
            if !root.hasSuffix("/Cards") {
                let cards = root + "/Cards"
                if Self.isDirectory(cards) { root = cards }
            }
            if Self.isDirectory(root), Self.isAllowedCardsRoot(root) {
                return root
            }
            details.append("\(candidate): получен путь без папки Cards")
        }
        let library = acquire(path: "/private/var/mobile/Library", handles: &handles)
        if library.ok {
            if Self.isDirectory(Self.cardsRoot) { return Self.cardsRoot }
            if Self.isDirectory(Self.passesRoot + "/Cards") { return Self.passesRoot + "/Cards" }
            throw WalletError.cardsNotFound("Hotd0g открыл Library, но папки Passes/Cards нет. \(details.joined(separator: " | "))")
        }
        details.append("/private/var/mobile/Library: \(library.detail)")
        throw WalletError.accessDenied(details.joined(separator: " | "))
    }

    private func release(_ handles: [Int64]) {
        for handle in handles { Engine.releaseGrant(handle: handle) }
    }

    private func listNames(in directory: String) throws -> [String] {
        do {
            return try fileManager.contentsOfDirectory(atPath: directory)
        } catch {
            throw WalletError.accessDenied("не удалось прочитать \(directory): \(error.localizedDescription)")
        }
    }

    // MARK: - Scan

    func scan() throws -> [WalletCard] {
        var handles: [Int64] = []
        defer { release(handles) }
        let root = try acquireCardsRoot(handles: &handles)
        let names = try listNames(in: root)
        var cards: [WalletCard] = []
        for name in names.sorted() where name.hasSuffix(".pkpass") {
            let id = String(name.dropLast(".pkpass".count))
            guard Self.isSafeCardID(id) else { continue }
            let directory = root + "/" + name
            guard Self.isDirectory(directory), let passDir = Self.passDirectory(cardID: id, root: root) else { continue }
            _ = acquire(path: passDir, handles: &handles)
            let fileNames = (try? fileManager.contentsOfDirectory(atPath: passDir)) ?? []
            let metaData: Data? = fileNames.contains("pass.json")
                ? (try? Data(contentsOf: URL(fileURLWithPath: passDir + "/pass.json")))
                : nil
            let meta: (title: String, organization: String, network: String, passType: String) =
                metaData.map(Self.parsePassJSON) ?? (title: "", organization: "", network: "", passType: "")
            let artName = Self.preferredArtNames.first(where: { fileNames.contains($0) })
                ?? fileNames.sorted().first(where: { WalletArtwork.kind(forFileName: $0) != nil })
            let thumb = artName
                .flatMap { try? Data(contentsOf: URL(fileURLWithPath: passDir + "/" + $0)) }
                .flatMap { WalletArtwork.thumbnail(fromArt: $0) }
            cards.append(WalletCard(
                id: id,
                directory: passDir,
                title: meta.title,
                organization: meta.organization,
                network: meta.network,
                passType: meta.passType,
                thumbnailPNG: thumb,
                isCustomized: backupStore.hasBackup(tweakID: Self.tweakID, itemID: id)
            ))
        }
        guard !cards.isEmpty else { throw WalletError.noCards }
        return cards
    }

    // MARK: - Apply

    func apply(image: UIImage, crop: WalletArtwork.CropParameters, viewportSize: CGSize, to card: WalletCard) throws -> ApplyReport {
        guard Self.isSafeCardID(card.id) else { throw WalletError.invalidCardID }
        let normalized = WalletArtwork.normalizedImage(image)
        guard normalized.size.width > 0, normalized.size.height > 0 else { throw WalletError.imageInvalid }
        if viewportSize.width <= 0 || viewportSize.height <= 0 { throw WalletError.imageInvalid }

        var handles: [Int64] = []
        defer { release(handles) }
        let root = try acquireCardsRoot(handles: &handles)
        guard let passDir = Self.passDirectory(cardID: card.id, root: root), Self.isDirectory(passDir) else {
            throw WalletError.writeFailed("папка карты «\(card.id).pkpass» не найдена.")
        }
        _ = acquire(path: passDir, handles: &handles)

        let existingNames = try listNames(in: passDir)
        let planned = WalletArtwork.plannedFiles(existingFileNames: existingNames)
        guard !planned.isEmpty else { throw WalletError.noArtworkFiles }

        var outputs: [(path: String, data: Data)] = []
        for name in planned {
            guard let kind = WalletArtwork.kind(forFileName: name) else { continue }
            let data: Data?
            switch kind.format {
            case .png:
                data = WalletArtwork.renderCroppedPNG(image: normalized, crop: crop, viewportSize: viewportSize, outputSize: kind.size)
            case .pdf:
                data = WalletArtwork.renderCroppedPDF(image: normalized, crop: crop, viewportSize: viewportSize, outputSize: kind.size)
            }
            guard let data, !data.isEmpty else { throw WalletError.imageInvalid }
            outputs.append((passDir + "/" + name, data))
        }

        let poisoned = Data("corrupted".utf8)
        var cacheTargets: [(path: String, data: Data)] = []
        for ext in Self.cacheExtensions {
            let cacheDir = root + "/" + card.id + ext
            _ = acquire(path: cacheDir, handles: &handles)
            guard Self.isDirectory(cacheDir) else { continue }
            for leaf in Self.cacheLeaves {
                let path = cacheDir + "/" + leaf
                if let type = try? TweakSystemFile.fileType(atPath: path), type == S_IFREG {
                    cacheTargets.append((path, poisoned))
                }
            }
        }

        let allPaths = (outputs.map(\.path) + cacheTargets.map(\.path)).sorted()
        var preOperation: [String: PreOperationState] = [:]
        for path in allPaths {
            guard Self.isAllowedTweakPath(path, cardID: card.id, root: root) else { throw WalletError.invalidCardID }
            if let type = try TweakSystemFile.fileType(atPath: path), type != S_IFREG {
                throw WalletError.notRegularFile(path)
            }
            let data: Data?
            do {
                data = try TweakSystemFile.readOptional(atPath: path)
            } catch {
                throw WalletError.writeFailed(error.localizedDescription)
            }
            preOperation[path] = PreOperationState(data: data)
        }

        let hadBackup = backupStore.hasBackup(tweakID: Self.tweakID, itemID: card.id)
        do {
            for path in allPaths {
                try backupStore.captureIfNeeded(tweakID: Self.tweakID, itemID: card.id,
                                               targetPath: path, original: preOperation[path]?.data)
            }
        } catch {
            throw WalletError.backupFailed(error.localizedDescription)
        }
        let backupCreated = !hadBackup && backupStore.hasBackup(tweakID: Self.tweakID, itemID: card.id)

        do {
            for output in outputs {
                try TweakSystemFile.writeVerified(output.data, toPath: output.path)
            }
            for target in cacheTargets {
                try TweakSystemFile.writeVerified(target.data, toPath: target.path)
            }
        } catch {
            var rollbackFailures: [String] = []
            for path in allPaths {
                do {
                    if let previous = preOperation[path]?.data {
                        try TweakSystemFile.writeVerified(previous, toPath: path)
                    } else {
                        try TweakSystemFile.removeIfExists(atPath: path)
                    }
                } catch {
                    rollbackFailures.append(path)
                }
            }
            let rollback = rollbackFailures.isEmpty
                ? L(" Изменения откатаны.", " Changes were rolled back.")
                : L(" Откат не подтверждён для: \(rollbackFailures.joined(separator: ", ")).", " Rollback was not confirmed for: \(rollbackFailures.joined(separator: ", ")).")
            throw WalletError.writeFailed("\(error.localizedDescription).\(rollback)")
        }

        Engine.diagnostic("tweaks wallet operation=apply card=\(card.id) files=\(outputs.count) cache=\(cacheTargets.count) result=verified")
        return ApplyReport(cardID: card.id, writtenFiles: outputs.count,
                           cacheFilesInvalidated: cacheTargets.count, backupCreated: backupCreated)
    }

    // MARK: - Restore

    func hasBackup(for cardID: String) -> Bool {
        backupStore.hasBackup(tweakID: Self.tweakID, itemID: cardID)
    }

    var backedUpCardIDs: [String] {
        backupStore.backedUpItemIDs(tweakID: Self.tweakID)
    }

    func restore(cardID: String) throws -> Int {
        guard Self.isSafeCardID(cardID) else { throw WalletError.invalidCardID }
        guard backupStore.hasBackup(tweakID: Self.tweakID, itemID: cardID) else { throw WalletError.noBackup }
        let entries = try backupStore.entries(tweakID: Self.tweakID, itemID: cardID)
        guard !entries.isEmpty else { throw WalletError.noBackup }

        var handles: [Int64] = []
        defer { release(handles) }
        let root = try acquireCardsRoot(handles: &handles)
        guard let passDir = Self.passDirectory(cardID: cardID, root: root) else { throw WalletError.invalidCardID }
        _ = acquire(path: passDir, handles: &handles)
        for ext in Self.cacheExtensions {
            _ = acquire(path: root + "/" + cardID + ext, handles: &handles)
        }
        for entry in entries {
            guard Self.isAllowedTweakPath(entry.targetPath, cardID: cardID, root: root) else {
                throw WalletError.restoreFailed("запись резервной копии указывает на недопустимый путь: \(entry.targetPath)")
            }
        }

        do {
            let restored = try backupStore.restore(tweakID: Self.tweakID, itemID: cardID)
            Engine.diagnostic("tweaks wallet operation=restore card=\(cardID) files=\(restored) result=verified")
            return restored
        } catch {
            throw WalletError.restoreFailed(error.localizedDescription)
        }
    }

    func restoreAll() throws -> Int {
        let ids = backupStore.backedUpItemIDs(tweakID: Self.tweakID)
        guard !ids.isEmpty else { throw WalletError.noBackup }
        var total = 0
        var failures: [String] = []
        for id in ids {
            do {
                total += try restore(cardID: id)
            } catch {
                failures.append("\(id): \(error.localizedDescription)")
            }
        }
        if !failures.isEmpty {
            throw WalletError.restoreFailed("не все карты удалось вернуть. \(failures.joined(separator: " | "))")
        }
        return total
    }
}
