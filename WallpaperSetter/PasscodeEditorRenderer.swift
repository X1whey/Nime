import UIKit
import CoreImage
import CoreImage.CIFilterBuiltins
import Vision

/// Подпись параметров фильтров и версии исходника: по ней понимаем,
/// нужно ли пересчитывать обработанную картинку слоя.
struct FilterSignature: Equatable {
    let revision: Int
    let brightness: Double
    let contrast: Double
    let saturation: Double
    let blur: Double
}

struct PasscodeEditorLayer: Identifiable {
    let id: UUID
    var name: String
    var image: UIImage
    var originalImage: UIImage
    /// Версия исходника: инкрементируется при замене originalImage.
    var sourceRevision: Int = 0
    /// Результат обработки исходника текущими параметрами (кэш для фонового рендера).
    var processedImage: UIImage?
    var processedSignature: FilterSignature?
    var offset: CGPoint = .zero
    var scale: CGFloat = 1.0
    var rotation: CGFloat = 0.0
    var opacity: Double = 1.0
    var brightness: Double = 0.0
    var contrast: Double = 1.0
    var saturation: Double = 1.0
    var blur: Double = 0.0

    init(id: UUID = UUID(), name: String, image: UIImage) {
        self.id = id
        self.name = name
        self.image = image
        self.originalImage = image
    }
}

enum PasscodeLayerRenderer {
    private static let ciContext = CIContext(options: [.useSoftwareRenderer: false])
    static let keyTileSize = CGSize(width: 225, height: 225)
    static let gridSize = CGSize(width: 915, height: 1148)

    static func refreshProcessedImage(_ layer: inout PasscodeEditorLayer) {
        layer.image = processedImage(original: layer.originalImage, layer: layer)
    }

    static func processedImage(original: UIImage, layer: PasscodeEditorLayer) -> UIImage {
        let hasColor = abs(layer.brightness) > 0.001 || abs(layer.contrast - 1.0) > 0.001 || abs(layer.saturation - 1.0) > 0.001
        let hasBlur = layer.blur > 0.01
        guard hasColor || hasBlur else { return original }
        guard let source = CIImage(image: original) else { return original }
        var output = source
        if hasColor {
            let controls = CIFilter.colorControls()
            controls.inputImage = output
            controls.brightness = Float(layer.brightness)
            controls.contrast = Float(layer.contrast)
            controls.saturation = Float(layer.saturation)
            if let result = controls.outputImage { output = result }
        }
        if hasBlur {
            let blur = CIFilter.gaussianBlur()
            blur.inputImage = output.clampedToExtent()
            blur.radius = Float(layer.blur)
            if let result = blur.outputImage {
                output = result.cropped(to: source.extent)
            }
        }
        guard let cg = ciContext.createCGImage(output, from: source.extent) else { return original }
        return UIImage(cgImage: cg, scale: original.scale, orientation: original.imageOrientation)
    }

    static func baseSize(for image: UIImage, in container: CGSize, stretch: Bool) -> CGSize {
        if stretch { return container }
        guard image.size.width > 0, image.size.height > 0 else { return container }
        let factor = max(container.width / image.size.width, container.height / image.size.height)
        return CGSize(width: image.size.width * factor, height: image.size.height * factor)
    }

    static func drawLayer(_ layer: PasscodeEditorLayer, in context: CGContext, canvas: CGSize, stretch: Bool) {
        let image = layer.image
        guard image.size.width > 0, image.size.height > 0 else { return }
        let canvasRect = CGRect(origin: .zero, size: canvas)
        if stretch {
            context.saveGState()
            context.translateBy(x: canvas.width / 2.0 + layer.offset.x, y: canvas.height / 2.0 + layer.offset.y)
            context.rotate(by: layer.rotation * .pi / 180.0)
            context.scaleBy(x: layer.scale, y: layer.scale)
            context.setAlpha(CGFloat(layer.opacity))
            image.draw(in: CGRect(x: -canvas.width / 2.0, y: -canvas.height / 2.0, width: canvas.width, height: canvas.height),
                       blendMode: .normal, alpha: 1.0)
            context.restoreGState()
            return
        }
        let factor = max(canvasRect.width / image.size.width, canvasRect.height / image.size.height)
        let width = image.size.width * factor
        let height = image.size.height * factor
        context.saveGState()
        context.translateBy(x: canvas.width / 2.0 + layer.offset.x, y: canvas.height / 2.0 + layer.offset.y)
        context.rotate(by: layer.rotation * .pi / 180.0)
        context.scaleBy(x: layer.scale, y: layer.scale)
        context.setAlpha(CGFloat(layer.opacity))
        image.draw(in: CGRect(x: -width / 2.0, y: -height / 2.0, width: width, height: height),
                   blendMode: .normal, alpha: 1.0)
        context.restoreGState()
    }

    static func renderPoster(layers: [PasscodeEditorLayer], stretch: Bool) -> UIImage? {
        guard !layers.isEmpty else { return nil }
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1.0
        format.opaque = false
        return UIGraphicsImageRenderer(size: gridSize, format: format).image { rendererContext in
            let context = rendererContext.cgContext
            for layer in layers {
                drawLayer(layer, in: context, canvas: gridSize, stretch: stretch)
            }
        }
    }

    static func renderKey(layers: [PasscodeEditorLayer], stretch: Bool, maskCircle: Bool) -> UIImage? {
        guard !layers.isEmpty else { return nil }
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1.0
        format.opaque = false
        return UIGraphicsImageRenderer(size: keyTileSize, format: format).image { rendererContext in
            let context = rendererContext.cgContext
            if maskCircle {
                let diameter = min(keyTileSize.width, keyTileSize.height) * (222.0 / 225.0)
                let rect = CGRect(x: (keyTileSize.width - diameter) / 2.0,
                                  y: (keyTileSize.height - diameter) / 2.0,
                                  width: diameter, height: diameter)
                context.saveGState()
                context.addEllipse(in: rect)
                context.clip()
                for layer in layers {
                    drawLayer(layer, in: context, canvas: keyTileSize, stretch: stretch)
                }
                context.restoreGState()
            } else {
                for layer in layers {
                    drawLayer(layer, in: context, canvas: keyTileSize, stretch: stretch)
                }
            }
        }
    }

    static func slicePoster(_ poster: UIImage, maskToCircles: Bool) -> [String: UIImage] {
        let gridW = gridSize.width
        let gridH = gridSize.height
        let colW: CGFloat = 305.0
        let rowH: CGFloat = 287.0
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1.0
        format.opaque = false
        var results: [String: UIImage] = [:]
        for btn in PasscodeEditorLayout.buttons {
            if maskToCircles {
                let d: CGFloat = 225.0
                let centerX = CGFloat(btn.col) * colW + colW / 2.0
                let centerY = CGFloat(btn.row) * rowH + rowH / 2.0
                let tile = UIGraphicsImageRenderer(size: CGSize(width: d, height: d), format: format).image { rendererContext in
                    let context = rendererContext.cgContext
                    let circle = UIBezierPath(ovalIn: CGRect(x: 0, y: 0, width: d, height: d))
                    context.addPath(circle.cgPath)
                    context.clip()
                    poster.draw(in: CGRect(x: d / 2.0 - centerX, y: d / 2.0 - centerY, width: gridW, height: gridH))
                }
                results[btn.digit] = tile
            } else {
                let isZero = btn.digit == "0"
                let tileW: CGFloat = isZero ? gridW : colW
                let tileH: CGFloat = rowH
                let cellX: CGFloat = isZero ? 0.0 : CGFloat(btn.col) * colW
                let cellY: CGFloat = CGFloat(btn.row) * rowH
                let tile = UIGraphicsImageRenderer(size: CGSize(width: tileW, height: tileH), format: format).image { _ in
                    poster.draw(in: CGRect(x: -cellX, y: -cellY, width: gridW, height: gridH))
                }
                results[btn.digit] = tile
            }
        }
        return results
    }

    static func composePosterFromKeys(_ keys: [String: UIImage]) -> UIImage? {
        guard !keys.isEmpty else { return nil }
        let colW: CGFloat = 305.0
        let rowH: CGFloat = 287.0
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1.0
        format.opaque = false
        return UIGraphicsImageRenderer(size: gridSize, format: format).image { rendererContext in
            let context = rendererContext.cgContext
            _ = context
            for btn in PasscodeEditorLayout.buttons {
                guard let keyImage = keys[btn.digit] else { continue }
                let d: CGFloat = 225.0
                let centerX = CGFloat(btn.col) * colW + colW / 2.0
                let centerY = CGFloat(btn.row) * rowH + rowH / 2.0
                keyImage.draw(in: CGRect(x: centerX - d / 2.0, y: centerY - d / 2.0, width: d, height: d))
            }
        }
    }

    static func renderWallpaper(keys: [String: UIImage], width: Int, height: Int) -> UIImage? {
        guard !keys.isEmpty, width > 0, height > 0 else { return nil }
        let outputSize = CGSize(width: width, height: height)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1.0
        format.opaque = true
        return UIGraphicsImageRenderer(size: outputSize, format: format).image { rendererContext in
            let context = rendererContext.cgContext
            let colors = [UIColor(red: 0.05, green: 0.06, blue: 0.10, alpha: 1).cgColor,
                          UIColor(red: 0.12, green: 0.16, blue: 0.28, alpha: 1).cgColor] as CFArray
            if let gradient = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: colors, locations: [0, 1]) {
                context.drawLinearGradient(gradient, start: .zero, end: CGPoint(x: outputSize.width, y: outputSize.height), options: [])
            }
            let gridW: CGFloat = 915.0
            let gridH: CGFloat = 1148.0
            let scale = min(outputSize.width * 0.82 / gridW, outputSize.height * 0.62 / gridH)
            let drawW = gridW * scale
            let drawH = gridH * scale
            let originX = (outputSize.width - drawW) / 2.0
            let originY = (outputSize.height - drawH) / 2.0
            let colW: CGFloat = 305.0
            let rowH: CGFloat = 287.0
            for btn in PasscodeEditorLayout.buttons {
                guard let keyImage = keys[btn.digit] else { continue }
                let centerX = originX + (CGFloat(btn.col) * colW + colW / 2.0) * scale
                let centerY = originY + (CGFloat(btn.row) * rowH + rowH / 2.0) * scale
                let diameter = 222.0 * scale
                keyImage.draw(in: CGRect(x: centerX - diameter / 2.0,
                                         y: centerY - diameter / 2.0,
                                         width: diameter, height: diameter))
            }
        }
    }

    @available(iOS 17.0, *)
    static func removeForeground(from image: UIImage) -> UIImage? {
        guard let cgImage = image.cgImage else { return nil }
        let request = VNGenerateForegroundInstanceMaskRequest()
        let handler = VNImageRequestHandler(cgImage: cgImage, options: [:])
        do {
            try handler.perform([request])
        } catch {
            return nil
        }
        guard let observation = request.results?.first else { return nil }
        do {
            let maskBuffer = try observation.generateScaledMaskForImage(forInstances: observation.allInstances, from: handler)
            guard let source = CIImage(image: image) else { return nil }
            let mask = CIImage(cvPixelBuffer: maskBuffer)
            let clear = CIImage(color: CIColor(red: 0, green: 0, blue: 0, alpha: 0)).cropped(to: source.extent)
            let blend = CIFilter.blendWithMask()
            blend.inputImage = source
            blend.backgroundImage = clear
            blend.maskImage = mask
            guard let output = blend.outputImage else { return nil }
            guard let resultCG = ciContext.createCGImage(output, from: source.extent) else { return nil }
            return UIImage(cgImage: resultCG, scale: image.scale, orientation: image.imageOrientation)
        } catch {
            return nil
        }
    }
}
