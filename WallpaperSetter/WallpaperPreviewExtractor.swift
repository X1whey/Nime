import UIKit

/// Extracts the best available preview image from a `.tendies` archive for the NIME wallpaper card.
enum WallpaperPreviewExtractor {
    static func previewImage(archive: URL) -> UIImage? {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent("nime-preview-\(UUID().uuidString)", isDirectory: true)
        defer { try? fm.removeItem(at: root) }
        do {
            try fm.createDirectory(at: root, withIntermediateDirectories: true)
            _ = try ZipExtractor.extract(archive: archive, to: root)
        } catch {
            Engine.diagnostic("wallpaper preview: extract failed archive=\(archive.lastPathComponent) error=\(error.localizedDescription)")
            return nil
        }
        guard let enumerator = fm.enumerator(at: root,
                                             includingPropertiesForKeys: [.isDirectoryKey, .fileSizeKey],
                                             options: [.skipsHiddenFiles]) else { return nil }
        var candidates: [(url: URL, score: Int)] = []
        for case let item as URL in enumerator {
            let pathLower = item.path.lowercased()
            let nameLower = item.lastPathComponent.lowercased()
            if pathLower.contains("__macosx") || nameLower == ".ds_store" { continue }
            let ext = item.pathExtension.lowercased()
            guard ["png", "jpg", "jpeg", "heic"].contains(ext) else { continue }
            var score = 10
            if pathLower.contains("proxy") || pathLower.contains("adjusted") {
                score += 90
            } else if pathLower.contains("background") || pathLower.contains("settling") {
                score += 70
            } else if pathLower.contains("preview") || pathLower.contains("thumb") {
                score += 50
            } else if pathLower.contains("asset.resource") {
                score += 40
            }
            if let size = (try? item.resourceValues(forKeys: [.fileSizeKey]).fileSize), size < 256 {
                score -= 100
            }
            candidates.append((item, score))
        }
        candidates.sort { $0.score > $1.score }
        for (url, _) in candidates {
            guard let image = UIImage(contentsOfFile: url.path) else { continue }
            let thumb = downsample(image, maxDimension: 900)
            Engine.diagnostic("wallpaper preview: selected image=\(url.lastPathComponent) size=\(Int(thumb.size.width))x\(Int(thumb.size.height))")
            return thumb
        }
        return nil
    }

    private static func downsample(_ image: UIImage, maxDimension: CGFloat) -> UIImage {
        let maxSide = max(image.size.width, image.size.height)
        guard maxSide > maxDimension, maxSide > 0 else { return image }
        let scale = maxDimension / maxSide
        let newSize = CGSize(width: max(1, image.size.width * scale), height: max(1, image.size.height * scale))
        let format = UIGraphicsImageRendererFormat.default()
        format.scale = 1
        return UIGraphicsImageRenderer(size: newSize, format: format).image { _ in
            image.draw(in: CGRect(origin: .zero, size: newSize))
        }
    }
}
