import UIKit
import CoreGraphics

enum PasscodeDetectedFormat: String {
    case posterGrid
    case compositeFrame
    case individualKeys
}

struct PasscodeNormalizedTheme {
    let format: PasscodeDetectedFormat
    let sliceMode: PasscodeSliceMode
    let maskToCircles: Bool
    /// Full 915x1148 unified poster when format is posterGrid or compositeFrame.
    let poster: UIImage?
    /// Normalized per-digit TelephonyUI key PNG images ("0"..."9").
    /// For posterGrid / compositeFrame: 1..9 are 305x287, 0 is 915x287.
    /// For individualKeys: original or 225x225 circular keys.
    let keys: [String: UIImage]
}

private struct PasscodeKeyPixelBuffer {
    let digit: String
    let image: UIImage
    let width: Int
    let height: Int
    /// Non-premultiplied RGBA bytes (width * height * 4)
    let rgba: [UInt8]
    let minX: Int
    let minY: Int
    let maxX: Int
    let maxY: Int
    let isEmpty: Bool
    let leftExt: CGFloat
    let rightExt: CGFloat
    let topExt: CGFloat
    let bottomExt: CGFloat
    let cornersOpaque: Int
    let edgeLeftFrac: CGFloat
    let edgeRightFrac: CGFloat
    let edgeTopFrac: CGFloat
    let edgeBottomFrac: CGFloat
    let isAsymmetric: Bool
}

enum PasscodeThemeNormalizer {
    static let gridSize = CGSize(width: 915, height: 1148)
    static let colWidth: CGFloat = 305.0
    static let rowHeight: CGFloat = 287.0
    static let circleDiameter: CGFloat = 225.0

    private static let horizontalPairs: [(String, String)] = [
        ("1", "2"), ("2", "3"),
        ("4", "5"), ("5", "6"),
        ("7", "8"), ("8", "9")
    ]

    private static let verticalPairs: [(String, String)] = [
        ("1", "4"), ("4", "7"),
        ("2", "5"), ("5", "8"),
        ("3", "6"), ("6", "9")
    ]

    static func normalize(keys rawKeys: [String: UIImage], hasBigMarker: Bool = false) -> PasscodeNormalizedTheme {
        var buffers: [String: PasscodeKeyPixelBuffer] = [:]
        for (digit, img) in rawKeys {
            if let buf = extractPixelBuffer(digit: digit, image: img) {
                buffers[digit] = buf
            }
        }
        guard !buffers.isEmpty else {
            return PasscodeNormalizedTheme(
                format: .individualKeys,
                sliceMode: .individualKeys,
                maskToCircles: true,
                poster: nil,
                keys: rawKeys
            )
        }

        let format = classify(buffers: buffers, hasBigMarker: hasBigMarker)
        switch format {
        case .posterGrid:
            if let poster = assemblePosterGrid(buffers: buffers) {
                let sliced = PasscodeLayerRenderer.slicePoster(poster, maskToCircles: false)
                return PasscodeNormalizedTheme(
                    format: .posterGrid,
                    sliceMode: .posterSlice,
                    maskToCircles: false,
                    poster: poster,
                    keys: sliced
                )
            }
        case .compositeFrame:
            if let poster = assembleCompositeFrame(buffers: buffers) {
                let sliced = PasscodeLayerRenderer.slicePoster(poster, maskToCircles: false)
                return PasscodeNormalizedTheme(
                    format: .compositeFrame,
                    sliceMode: .posterSlice,
                    maskToCircles: false,
                    poster: poster,
                    keys: sliced
                )
            }
        case .individualKeys:
            break
        }

        // Ordinary circular key themes keep their standard behavior;
        // oversized (>305px) single icons are scaled cleanly to 225x225 for TelephonyUI @3x.
        var normalizedKeys: [String: UIImage] = [:]
        for (digit, img) in rawKeys {
            let maxSide = max(img.size.width * img.scale, img.size.height * img.scale)
            if maxSide > 305 {
                if let fitted = PasscodeEditorImageEngine.cropToCircle(
                    image: img,
                    targetSize: CGSize(width: circleDiameter, height: circleDiameter),
                    circleDiameter: circleDiameter
                ) {
                    normalizedKeys[digit] = fitted
                    continue
                }
            }
            normalizedKeys[digit] = img
        }
        return PasscodeNormalizedTheme(
            format: .individualKeys,
            sliceMode: .individualKeys,
            maskToCircles: true,
            poster: nil,
            keys: normalizedKeys
        )
    }

    // MARK: - Classification (format & geometry based, zero hardcoded theme names)

    private static func classify(buffers: [String: PasscodeKeyPixelBuffer], hasBigMarker: Bool) -> PasscodeDetectedFormat {
        let g19 = (1...9).compactMap { buffers[String($0)] }
        guard !g19.isEmpty else { return .individualKeys }

        let medW = median(g19.map { CGFloat($0.width) })
        let medH = median(g19.map { CGFloat($0.height) })

        let consistentGridSize = g19.allSatisfy {
            abs(CGFloat($0.width) - medW) <= max(4, medW * 0.10) &&
            abs(CGFloat($0.height) - medH) <= max(4, medH * 0.10)
        }

        let wideZero: Bool = {
            guard let m0 = buffers["0"] else { return false }
            return CGFloat(m0.width) >= medW * 2.2 &&
                   abs(CGFloat(m0.height) - medH) <= max(4, medH * 0.15)
        }()

        let nonSquareGrid = consistentGridSize &&
            abs(medW - medH) > 4 &&
            (!hasBigMarker || g19.contains { $0.edgeRightFrac > 0.35 || $0.edgeLeftFrac > 0.35 })

        let seamlessSquare = consistentGridSize &&
            !hasBigMarker &&
            hasContinuousNonUniformSquareSeams(buffers: buffers)

        if wideZero || nonSquareGrid || seamlessSquare {
            return .posterGrid
        }

        let maxDim = buffers.values.map { max($0.width, $0.height) }.max() ?? 0
        let asymCount = g19.filter { $0.isAsymmetric }.count

        if (maxDim > 305 && asymCount >= 3) || (asymCount >= 4 && !hasBigMarker) {
            return .compositeFrame
        }

        return .individualKeys
    }

    private static func hasContinuousNonUniformSquareSeams(buffers: [String: PasscodeKeyPixelBuffer]) -> Bool {
        let opaqueCornerKeys = buffers.values.filter { !$0.isEmpty && $0.cornersOpaque >= 2 }
        guard opaqueCornerKeys.count >= 3 else { return false }

        var matchingSeams = 0
        for (lKey, rKey) in horizontalPairs {
            guard let l = buffers[lKey], let r = buffers[rKey], !l.isEmpty, !r.isEmpty else { continue }
            guard l.edgeRightFrac >= 0.70, r.edgeLeftFrac >= 0.70 else { continue }
            let h = min(l.height, r.height)
            guard h > 4 else { continue }

            var diffSum = 0
            var samples = 0
            var lums: [Double] = []
            for y in stride(from: 0, to: h, by: 2) {
                let oL = (y * l.width + (l.width - 1)) * 4
                let oR = (y * r.width) * 4
                diffSum += abs(Int(l.rgba[oL]) - Int(r.rgba[oR]))
                         + abs(Int(l.rgba[oL + 1]) - Int(r.rgba[oR + 1]))
                         + abs(Int(l.rgba[oL + 2]) - Int(r.rgba[oR + 2]))
                let lum = Double(Int(l.rgba[oL]) + Int(l.rgba[oL + 1]) + Int(l.rgba[oL + 2])) / 3.0
                lums.append(lum)
                samples += 1
            }
            guard samples > 0 else { continue }
            let meanDiff = Double(diffSum) / Double(samples * 3)
            let meanLum = lums.reduce(0, +) / Double(lums.count)
            let variance = lums.reduce(0) { $0 + ($1 - meanLum) * ($1 - meanLum) } / Double(lums.count)
            if meanDiff < 18.0 && variance > 35.0 {
                matchingSeams += 1
            }
        }
        return matchingSeams >= 2
    }

    // MARK: - Assembly: Poster Grid

    private static func assemblePosterGrid(buffers: [String: PasscodeKeyPixelBuffer]) -> UIImage? {
        let g19 = (1...9).compactMap { buffers[String($0)] }
        guard !g19.isEmpty else { return nil }
        let cellW = round(median(g19.map { CGFloat($0.width) }))
        let cellH = round(median(g19.map { CGFloat($0.height) }))
        guard cellW > 0, cellH > 0 else { return nil }

        let natSize = CGSize(width: cellW * 3.0, height: cellH * 4.0)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1.0
        format.opaque = false

        let assembled = UIGraphicsImageRenderer(size: natSize, format: format).image { _ in
            for btn in PasscodeEditorLayout.buttons {
                guard let buf = buffers[btn.digit] else { continue }
                let w = CGFloat(buf.width)
                let h = CGFloat(buf.height)
                if btn.digit == "0" && w > cellW * 1.5 {
                    let x = (natSize.width - w) / 2.0
                    let y = CGFloat(btn.row) * cellH
                    buf.image.draw(in: CGRect(x: x, y: y, width: w, height: h))
                } else {
                    let x = CGFloat(btn.col) * cellW + (cellW - w) / 2.0
                    let y = CGFloat(btn.row) * cellH + (cellH - h) / 2.0
                    buf.image.draw(in: CGRect(x: x, y: y, width: w, height: h))
                }
            }
        }
        return fitTo915x1148(assembled)
    }

    // MARK: - Assembly: Composite Multi-Cell Frame (auto seam spacing dx, dy)

    private static func assembleCompositeFrame(buffers: [String: PasscodeKeyPixelBuffer]) -> UIImage? {
        let (dx, dy) = optimizeCompositeSpacing(buffers: buffers)
        let maxW = buffers.values.map { $0.width }.max() ?? 305
        let maxH = buffers.values.map { $0.height }.max() ?? 287
        let padX = CGFloat(maxW) / 2.0 + 64.0
        let padY = CGFloat(maxH) / 2.0 + 64.0
        let scratchSize = CGSize(width: CGFloat(dx * 2) + padX * 2.0,
                                 height: CGFloat(dy * 3) + padY * 2.0)

        let format = UIGraphicsImageRendererFormat()
        format.scale = 1.0
        format.opaque = false

        let scratch = UIGraphicsImageRenderer(size: scratchSize, format: format).image { _ in
            // Draw keys 1..9 first, then key 0 on top so key 0 sits cleanly over row 2/3 backdrop.
            for btn in PasscodeEditorLayout.buttons where btn.digit != "0" {
                guard let buf = buffers[btn.digit] else { continue }
                let cx = padX + CGFloat(btn.col * dx)
                let cy = padY + CGFloat(btn.row * dy)
                let w = CGFloat(buf.width)
                let h = CGFloat(buf.height)
                buf.image.draw(in: CGRect(x: cx - w / 2.0, y: cy - h / 2.0, width: w, height: h))
            }
            if let buf0 = buffers["0"] {
                let cx0 = padX + CGFloat(dx)
                let cy0 = padY + CGFloat(3 * dy)
                let w = CGFloat(buf0.width)
                let h = CGFloat(buf0.height)
                buf0.image.draw(in: CGRect(x: cx0 - w / 2.0, y: cy0 - h / 2.0, width: w, height: h))
            }
        }

        let cropped = cropToOpaqueBounds(scratch)
        return fitTo915x1148(cropped)
    }

    private static func optimizeCompositeSpacing(buffers: [String: PasscodeKeyPixelBuffer]) -> (Int, Int) {
        let hBounds = horizontalPairs.compactMap { (l, r) -> CGFloat? in
            guard let bL = buffers[l], let bR = buffers[r], !bL.isEmpty, !bR.isEmpty else { return nil }
            return bL.rightExt + bR.leftExt
        }
        let vBounds = verticalPairs.compactMap { (t, b) -> CGFloat? in
            guard let bT = buffers[t], let bB = buffers[b], !bT.isEmpty, !bB.isEmpty else { return nil }
            return bT.bottomExt + bB.topExt
        }

        let dxMax = max(80, Int(round(median(hBounds))))
        let dyMax = max(80, Int(round(median(vBounds))))

        struct Score { let step: Int; let gap: Double; let err: Double; let overlap: Int }

        // Horizontal spacing dx
        var hScores: [Score] = []
        for dx in max(40, Int(round(Double(dxMax) * 0.72)))...(dxMax + 3) {
            var errSum = 0
            var overlap = 0
            var gaps = 0
            var rowsChecked = 0
            for (lKey, rKey) in horizontalPairs {
                guard let l = buffers[lKey], let r = buffers[rKey], !l.isEmpty, !r.isEmpty else { continue }
                let y0 = max(l.minY, r.minY)
                let y1 = min(l.maxY, r.maxY)
                guard y0 <= y1 else { continue }
                for y in stride(from: y0, through: y1, by: 3) {
                    rowsChecked += 1
                    let midXL = Int(round(Double(l.width) / 2.0 + Double(dx) / 2.0))
                    let midXR = midXL - dx + Int(round(Double(r.width - l.width) / 2.0))
                    let aL = (midXL >= 0 && midXL < l.width) ? l.rgba[(y * l.width + midXL) * 4 + 3] : 0
                    let aR = (midXR >= 0 && midXR < r.width) ? r.rgba[(y * r.width + midXR) * 4 + 3] : 0
                    if max(aL, aR) < 128 { gaps += 1 }

                    let xStart = l.width / 2
                    let xEnd = min(l.width - 1, l.maxX)
                    if xStart <= xEnd {
                        for xL in stride(from: xStart, through: xEnd, by: 2) {
                            let xR = xL - dx + Int(round(Double(r.width - l.width) / 2.0))
                            if xR >= r.minX && xR < r.width {
                                let oL = (y * l.width + xL) * 4
                                let oR = (y * r.width + xR) * 4
                                if l.rgba[oL + 3] > 180 && r.rgba[oR + 3] > 180 {
                                    errSum += abs(Int(l.rgba[oL]) - Int(r.rgba[oR]))
                                            + abs(Int(l.rgba[oL + 1]) - Int(r.rgba[oR + 1]))
                                            + abs(Int(l.rgba[oL + 2]) - Int(r.rgba[oR + 2]))
                                    overlap += 1
                                }
                            }
                        }
                    }
                }
            }
            hScores.append(Score(
                step: dx,
                gap: Double(gaps) / Double(max(1, rowsChecked)),
                err: overlap > 0 ? Double(errSum) / Double(overlap * 3) : 999.0,
                overlap: overlap
            ))
        }

        // Vertical spacing dy
        var vScores: [Score] = []
        for dy in max(40, Int(round(Double(dyMax) * 0.72)))...(dyMax + 3) {
            var errSum = 0
            var overlap = 0
            var gaps = 0
            var colsChecked = 0
            for (tKey, bKey) in verticalPairs {
                guard let t = buffers[tKey], let b = buffers[bKey], !t.isEmpty, !b.isEmpty else { continue }
                let x0 = max(t.minX, b.minX)
                let x1 = min(t.maxX, b.maxX)
                guard x0 <= x1 else { continue }
                for x in stride(from: x0, through: x1, by: 3) {
                    colsChecked += 1
                    let midYT = Int(round(Double(t.height) / 2.0 + Double(dy) / 2.0))
                    let midYB = midYT - dy + Int(round(Double(b.height - t.height) / 2.0))
                    let aT = (midYT >= 0 && midYT < t.height) ? t.rgba[(midYT * t.width + x) * 4 + 3] : 0
                    let aB = (midYB >= 0 && midYB < b.height) ? b.rgba[(midYB * b.width + x) * 4 + 3] : 0
                    if max(aT, aB) < 128 { gaps += 1 }

                    let yStart = t.height / 2
                    let yEnd = min(t.height - 1, t.maxY)
                    if yStart <= yEnd {
                        for yT in stride(from: yStart, through: yEnd, by: 2) {
                            let yB = yT - dy + Int(round(Double(b.height - t.height) / 2.0))
                            if yB >= b.minY && yB < b.height {
                                let oT = (yT * t.width + x) * 4
                                let oB = (yB * b.width + x) * 4
                                if t.rgba[oT + 3] > 180 && b.rgba[oB + 3] > 180 {
                                    errSum += abs(Int(t.rgba[oT]) - Int(b.rgba[oB]))
                                            + abs(Int(t.rgba[oT + 1]) - Int(b.rgba[oB + 1]))
                                            + abs(Int(t.rgba[oT + 2]) - Int(b.rgba[oB + 2]))
                                    overlap += 1
                                }
                            }
                        }
                    }
                }
            }
            vScores.append(Score(
                step: dy,
                gap: Double(gaps) / Double(max(1, colsChecked)),
                err: overlap > 0 ? Double(errSum) / Double(overlap * 3) : 999.0,
                overlap: overlap
            ))
        }

        func pickBest(_ scores: [Score], fallback: Int) -> Int {
            guard !scores.isEmpty else { return fallback }
            let minGap = scores.map(\.gap).min() ?? 1.0
            let gapFree = scores.filter { $0.gap <= minGap + 0.05 }
            let overlapping = gapFree.filter { $0.overlap > 0 }
            if !overlapping.isEmpty {
                let minErr = overlapping.map(\.err).min() ?? 999.0
                let plateau = overlapping.filter { $0.err <= minErr + 1.5 }
                return plateau.last?.step ?? overlapping.last?.step ?? fallback
            }
            return gapFree.last?.step ?? fallback
        }

        return (pickBest(hScores, fallback: dxMax), pickBest(vScores, fallback: dyMax))
    }

    // MARK: - Fitting & Pixel Helpers

    static func fitTo915x1148(_ image: UIImage) -> UIImage {
        let srcW = image.size.width
        let srcH = image.size.height
        guard srcW > 0, srcH > 0 else { return image }

        let format = UIGraphicsImageRendererFormat()
        format.scale = 1.0
        format.opaque = false

        let srcAspect = srcW / srcH
        let dstAspect = gridSize.width / gridSize.height

        return UIGraphicsImageRenderer(size: gridSize, format: format).image { _ in
            if abs(srcAspect - dstAspect) < 0.03 {
                image.draw(in: CGRect(origin: .zero, size: gridSize))
            } else {
                let scale = min(gridSize.width / srcW, gridSize.height / srcH)
                let drawW = srcW * scale
                let drawH = srcH * scale
                let x = (gridSize.width - drawW) / 2.0
                let y = (gridSize.height - drawH) / 2.0
                image.draw(in: CGRect(x: x, y: y, width: drawW, height: drawH))
            }
        }
    }

    private static func cropToOpaqueBounds(_ image: UIImage) -> UIImage {
        guard let cg = image.cgImage else { return image }
        let w = cg.width
        let h = cg.height
        guard w > 0, h > 0, let rgba = renderRGBA(cgImage: cg, width: w, height: h) else { return image }

        var minX = w, minY = h, maxX = -1, maxY = -1
        for y in 0..<h {
            let rowOff = y * w * 4
            for x in 0..<w {
                if rgba[rowOff + x * 4 + 3] > 10 {
                    if x < minX { minX = x }
                    if x > maxX { maxX = x }
                    if y < minY { minY = y }
                    if y > maxY { maxY = y }
                }
            }
        }
        guard maxX >= minX, maxY >= minY else { return image }
        let rect = CGRect(x: minX, y: minY, width: maxX - minX + 1, height: maxY - minY + 1)
        guard let cropped = cg.cropping(to: rect) else { return image }
        return UIImage(cgImage: cropped, scale: 1.0, orientation: .up)
    }

    private static func extractPixelBuffer(digit: String, image: UIImage) -> PasscodeKeyPixelBuffer? {
        let normalized = PasscodeEditorImageEngine.normalizeAndDownsample(image, maxDimension: 2048)
        guard let cg = normalized.cgImage else { return nil }
        let w = cg.width
        let h = cg.height
        guard w > 0, h > 0, let rgba = renderRGBA(cgImage: cg, width: w, height: h) else { return nil }

        var minX = w, minY = h, maxX = -1, maxY = -1
        var edgeL = 0, edgeR = 0, edgeT = 0, edgeB = 0
        for y in 0..<h {
            let rowOff = y * w * 4
            for x in 0..<w {
                if rgba[rowOff + x * 4 + 3] > 24 {
                    if x < minX { minX = x }
                    if x > maxX { maxX = x }
                    if y < minY { minY = y }
                    if y > maxY { maxY = y }
                    if x == 0 { edgeL += 1 }
                    if x == w - 1 { edgeR += 1 }
                    if y == 0 { edgeT += 1 }
                    if y == h - 1 { edgeB += 1 }
                }
            }
        }

        let isEmpty = maxX < minX
        let cx = CGFloat(w) / 2.0
        let cy = CGFloat(h) / 2.0
        let leftExt = isEmpty ? 0 : cx - CGFloat(minX)
        let rightExt = isEmpty ? 0 : CGFloat(maxX + 1) - cx
        let topExt = isEmpty ? 0 : cy - CGFloat(minY)
        let bottomExt = isEmpty ? 0 : CGFloat(maxY + 1) - cy

        func alphaAt(_ x: Int, _ y: Int) -> UInt8 { rgba[(y * w + x) * 4 + 3] }
        let cornersOpaque =
            (alphaAt(0, 0) > 24 ? 1 : 0) +
            (alphaAt(w - 1, 0) > 24 ? 1 : 0) +
            (alphaAt(0, h - 1) > 24 ? 1 : 0) +
            (alphaAt(w - 1, h - 1) > 24 ? 1 : 0)

        let isAsymmetric = !isEmpty && (
            max(leftExt, rightExt) > 1.35 * max(1.0, min(leftExt, rightExt)) ||
            max(topExt, bottomExt) > 1.35 * max(1.0, min(topExt, bottomExt))
        )

        return PasscodeKeyPixelBuffer(
            digit: digit,
            image: normalized,
            width: w,
            height: h,
            rgba: rgba,
            minX: minX,
            minY: minY,
            maxX: maxX,
            maxY: maxY,
            isEmpty: isEmpty,
            leftExt: leftExt,
            rightExt: rightExt,
            topExt: topExt,
            bottomExt: bottomExt,
            cornersOpaque: cornersOpaque,
            edgeLeftFrac: CGFloat(edgeL) / CGFloat(max(1, h)),
            edgeRightFrac: CGFloat(edgeR) / CGFloat(max(1, h)),
            edgeTopFrac: CGFloat(edgeT) / CGFloat(max(1, w)),
            edgeBottomFrac: CGFloat(edgeB) / CGFloat(max(1, w)),
            isAsymmetric: isAsymmetric
        )
    }

    private static func renderRGBA(cgImage: CGImage, width: Int, height: Int) -> [UInt8]? {
        var bytes = [UInt8](repeating: 0, count: width * height * 4)
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        // Use non-premultiplied last so alpha + RGB comparisons are exact
        let bitmapInfo = CGBitmapInfo.byteOrder32Big.rawValue | CGImageAlphaInfo.premultipliedLast.rawValue
        guard let ctx = CGContext(
            data: &bytes,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: width * 4,
            space: colorSpace,
            bitmapInfo: bitmapInfo
        ) else { return nil }
        ctx.draw(cgImage, in: CGRect(x: 0, y: 0, width: width, height: height))
        // Un-premultiply RGB when alpha > 0 for accurate seam color comparison
        for i in stride(from: 0, to: bytes.count, by: 4) {
            let a = Int(bytes[i + 3])
            if a > 0 && a < 255 {
                bytes[i] = UInt8(min(255, Int(bytes[i]) * 255 / a))
                bytes[i + 1] = UInt8(min(255, Int(bytes[i + 1]) * 255 / a))
                bytes[i + 2] = UInt8(min(255, Int(bytes[i + 2]) * 255 / a))
            }
        }
        return bytes
    }

    private static func median(_ values: [CGFloat]) -> CGFloat {
        guard !values.isEmpty else { return 0 }
        let sorted = values.sorted()
        let mid = sorted.count / 2
        return sorted.count % 2 != 0 ? sorted[mid] : (sorted[mid - 1] + sorted[mid]) / 2.0
    }
}
