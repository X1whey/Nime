import SwiftUI
import UIKit
import Combine

struct PasscodeExportItem: Identifiable {
    let id = UUID()
    let urls: [URL]
}

struct PasscodeFlatLayer: Identifiable {
    let id: UUID
    let digit: String?
    let layer: PasscodeEditorLayer
}

final class PasscodeThemeEditorModel: ObservableObject {
    static let baseResolutionWidth = 1170
    static let baseResolutionHeight = 2532

    @Published var sliceMode: PasscodeSliceMode = .posterSlice
    @Published var imageLayers: [PasscodeEditorLayer] = []
    @Published var circleLayers: [String: [PasscodeEditorLayer]] = [:]
    @Published var selectedLayerID: UUID?
    @Published var selectedDigit: String?
    @Published var maskToCircles: Bool = true
    @Published var stretchImage: Bool = false
    @Published var targetVersion: PasscodeTelephonyTarget = .all
    @Published var languageTarget: PasscodeLanguageTarget = .all
    @Published var boldTarget: PasscodeBoldTarget = .both
    @Published var useCustomResolution: Bool = false
    @Published var customWidthOffset: Int = 0
    @Published var customHeightOffset: Int = 0
    @Published var exportItem: PasscodeExportItem?
    @Published var errorMessage: String?
    @Published var slicedKeys: [String: UIImage] = [:]
    @Published var customKeys: [String: UIImage] = [:]
    @Published var posterPreview: UIImage?
    @Published var canUndo = false
    @Published var canRedo = false
    @Published var busyRemovingBackground = false
    @Published var snapGuideX: CGFloat?
    @Published var snapGuideY: CGFloat?
    @Published var trayPhotos: [PasscodeTrayPhoto] = []
    @Published var staticPreview: UIImage? = nil

    private struct Snapshot {
        var imageLayers: [PasscodeEditorLayer]
        var circleLayers: [String: [PasscodeEditorLayer]]
        var selectedLayerID: UUID?
        var selectedDigit: String?
        var sliceMode: PasscodeSliceMode
        var maskToCircles: Bool
        var stretchImage: Bool
    }

    private var undoStack: [Snapshot] = []
    private var redoStack: [Snapshot] = []
    private var transformSessionActive = false
    private var pendingRenderWork: DispatchWorkItem?

    var effectiveKeys: [String: UIImage] {
        sliceMode == .posterSlice ? slicedKeys : customKeys
    }

    var flatLayers: [PasscodeFlatLayer] {
        if sliceMode == .posterSlice {
            return imageLayers.map { PasscodeFlatLayer(id: $0.id, digit: nil, layer: $0) }
        }
        var result: [PasscodeFlatLayer] = []
        for button in PasscodeEditorLayout.buttons {
            guard let layers = circleLayers[button.digit] else { continue }
            for layer in layers {
                result.append(PasscodeFlatLayer(id: layer.id, digit: button.digit, layer: layer))
            }
        }
        return result
    }

    var layerCount: Int { flatLayers.count }

    var filledKeyCount: Int {
        PasscodeEditorLayout.buttons.filter { !(circleLayers[$0.digit] ?? []).isEmpty }.count
    }

    var progressCount: Int {
        if sliceMode == .individualKeys { return filledKeyCount }
        return imageLayers.isEmpty ? 0 : 10
    }

    var progressLabel: String { "\(progressCount)/10" }

    var selectedLayer: PasscodeEditorLayer? {
        guard let selectedLayerID else { return nil }
        for layers in circleLayers.values {
            if let layer = layers.first(where: { $0.id == selectedLayerID }) { return layer }
        }
        return imageLayers.first(where: { $0.id == selectedLayerID })
    }

    var selectedLayerDigit: String? {
        guard let selectedLayerID else { return nil }
        for (digit, layers) in circleLayers where layers.contains(where: { $0.id == selectedLayerID }) {
            return digit
        }
        return nil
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

    private var currentSnapshot: Snapshot {
        Snapshot(imageLayers: imageLayers,
                 circleLayers: circleLayers,
                 selectedLayerID: selectedLayerID,
                 selectedDigit: selectedDigit,
                 sliceMode: sliceMode,
                 maskToCircles: maskToCircles,
                 stretchImage: stretchImage)
    }

    private func syncUndoFlags() {
        canUndo = !undoStack.isEmpty
        canRedo = !redoStack.isEmpty
    }

    private func apply(_ snapshot: Snapshot) {
        transformSessionActive = false
        snapGuideX = nil
        snapGuideY = nil
        imageLayers = snapshot.imageLayers
        circleLayers = snapshot.circleLayers
        selectedLayerID = snapshot.selectedLayerID
        selectedDigit = snapshot.selectedDigit
        sliceMode = snapshot.sliceMode
        maskToCircles = snapshot.maskToCircles
        stretchImage = snapshot.stretchImage
        refreshRendering()
    }

    func recordUndo() {
        undoStack.append(currentSnapshot)
        if undoStack.count > 40 { undoStack.removeFirst(undoStack.count - 40) }
        redoStack.removeAll()
        syncUndoFlags()
    }

    func undo() {
        guard let snapshot = undoStack.popLast() else { return }
        redoStack.append(currentSnapshot)
        apply(snapshot)
        syncUndoFlags()
    }

    func redo() {
        guard let snapshot = redoStack.popLast() else { return }
        undoStack.append(currentSnapshot)
        apply(snapshot)
        syncUndoFlags()
    }

    private func scaleForResolution(_ image: UIImage) -> UIImage {
        guard useCustomResolution else { return image }
        return PasscodeEditorImageEngine.scaled(image, scaleX: resolutionScaleX, scaleY: resolutionScaleY)
    }



    /// Снимок состояния рендера, собирается только на главном потоке.
    private struct RenderInput {
        var mode: PasscodeSliceMode
        var stretch: Bool
        var mask: Bool
        var useResolution: Bool
        var scaleX: CGFloat
        var scaleY: CGFloat
        var includeKeys: Bool
        var imageLayers: [PasscodeEditorLayer]
        var circleLayers: [String: [PasscodeEditorLayer]]
    }

    private var renderGeneration = 0
    private var draftSaveDebounce: DispatchWorkItem?

    /// Превью-режим: пересчитывается только постер, нарезка клавиш откладывается
    /// до конца жеста/слайдера и до экспорта — так движения не ждут нарезки.
    private var previewOnly = false
    private var fastPreviewSource: UIImage?

    func beginFastPreview() {
        previewOnly = true
        fastPreviewSource = selectedOriginal(forPreview: 512)
    }

    func endFastPreview() {
        refreshRendering()
    }

    private func selectedOriginal(forPreview maxDimension: CGFloat) -> UIImage? {
        if let layer = selectedLayer, let digit = selectedLayerDigit,
           let layers = circleLayers[digit],
           let layer = layers.first(where: { $0.id == layer.id }) {
            return PasscodeEditorImageEngine.normalizeAndDownsample(layer.originalImage, maxDimension: maxDimension)
        }
        if let layer = selectedLayer, let index = imageLayers.firstIndex(where: { $0.id == layer.id }) {
            return PasscodeEditorImageEngine.normalizeAndDownsample(imageLayers[index].originalImage, maxDimension: maxDimension)
        }
        return nil
    }

    private func updateFastPreview(_ layer: inout PasscodeEditorLayer) {
        guard previewOnly, let source = fastPreviewSource else { return }
        layer.image = PasscodeLayerRenderer.processedImage(original: source, layer: layer)
        layer.processedSignature = nil
    }

    private func schedulePreviewRendering() {
        previewOnly = true
        pendingRenderWork?.cancel()
        let work = DispatchWorkItem { [weak self] in
            self?.pendingRenderWork = nil
            self?.renderRendering()
        }
        pendingRenderWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.08, execute: work)
    }

    /// Полный рендер: постер + нарезка клавиш (перед экспортом, конвертацией, установкой).
    func refreshRendering() {
        previewOnly = false
        fastPreviewSource = nil
        pendingRenderWork?.cancel()
        pendingRenderWork = nil
        renderRendering()
    }

    private func renderRendering() {
        renderGeneration += 1
        let generation = renderGeneration
        let input = currentRenderInput()
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let result = Self.computeRender(input)
            DispatchQueue.main.async { [weak self] in
                guard let self, generation == self.renderGeneration else { return }
                self.apply(result)
            }
        }
        scheduleDraftSave()
    }

    private func apply(_ result: RenderResult) {
        posterPreview = result.poster
        if result.keysComputed {
            slicedKeys = result.sliced
            customKeys = result.custom
            generateStaticPreview(from: effectiveKeys)
        }
        imageLayers = result.imageLayers
        circleLayers = result.circleLayers
    }

    private func generateStaticPreview(from keys: [String: UIImage]) {
        guard !keys.isEmpty else {
            staticPreview = nil
            return
        }
        DispatchQueue.global(qos: .utility).async { [weak self] in
            let renderer = UIGraphicsImageRenderer(size: CGSize(width: 360, height: 460), format: {
                let f = UIGraphicsImageRendererFormat()
                f.scale = 1.0
                f.opaque = false
                return f
            }())
            let image = renderer.image { ctx in
                let cg = ctx.cgContext
                let colors = [UIColor(red: 0.05, green: 0.06, blue: 0.10, alpha: 1).cgColor,
                              UIColor(red: 0.12, green: 0.16, blue: 0.28, alpha: 1).cgColor] as CFArray
                if let gradient = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: colors, locations: [0, 1]) {
                    cg.drawLinearGradient(gradient, start: .zero, end: CGPoint(x: 360, y: 460), options: [])
                }
                let colW: CGFloat = 305.0 * (360.0 / 915.0)
                let rowH: CGFloat = 287.0 * (460.0 / 1148.0)
                let diameter: CGFloat = 222.0 * (360.0 / 915.0)
                for btn in PasscodeEditorLayout.buttons {
                    guard let keyImage = keys[btn.digit] else { continue }
                    let centerX = (CGFloat(btn.col) * colW + colW / 2.0)
                    let centerY = (CGFloat(btn.row) * rowH + rowH / 2.0)
                    keyImage.draw(in: CGRect(x: centerX - diameter / 2.0,
                                             y: centerY - diameter / 2.0,
                                             width: diameter, height: diameter))
                }
            }
            DispatchQueue.main.async { [weak self] in
                self?.staticPreview = image
            }
        }
    }

    /// Немедленный синхронный рендер: перед экспортом, конвертацией и установкой темы,
    /// чтобы фоновой очереди не достался устаревший кадр.
    func flushRendering() {
        previewOnly = false
        fastPreviewSource = nil
        pendingRenderWork?.cancel()
        pendingRenderWork = nil
        renderGeneration += 1
        let result = Self.computeRender(currentRenderInput(includeKeys: true))
        apply(result)
    }

    private func currentRenderInput(includeKeys: Bool? = nil) -> RenderInput {
        RenderInput(mode: sliceMode, stretch: stretchImage, mask: maskToCircles,
                    useResolution: useCustomResolution,
                    scaleX: resolutionScaleX, scaleY: resolutionScaleY,
                    includeKeys: includeKeys ?? (sliceMode == .individualKeys ? true : !previewOnly),
                    imageLayers: imageLayers, circleLayers: circleLayers)
    }

    /// Кэш обработки слоя: пересчитывает фильтры, только если изменились
    /// исходник (revision) или параметры. Безопасно вызывать и в фоне, и в главном потоке.
    private static func resolvedLayer(_ layer: PasscodeEditorLayer) -> PasscodeEditorLayer {
        let signature = FilterSignature(revision: layer.sourceRevision,
                                       brightness: layer.brightness,
                                       contrast: layer.contrast,
                                       saturation: layer.saturation,
                                       blur: layer.blur)
        if layer.processedImage != nil, layer.processedSignature == signature {
            return layer
        }
        var copy = layer
        copy.image = PasscodeLayerRenderer.processedImage(original: layer.originalImage, layer: layer)
        copy.processedSignature = signature
        return copy
    }

    private static func resolvedLayers(_ layers: [PasscodeEditorLayer]) -> [PasscodeEditorLayer] {
        layers.map { resolvedLayer($0) }
    }

    private struct RenderResult {
        var poster: UIImage?
        var sliced: [String: UIImage]
        var custom: [String: UIImage]
        var keysComputed: Bool
        var imageLayers: [PasscodeEditorLayer]
        var circleLayers: [String: [PasscodeEditorLayer]]
    }

    private static func computeRender(_ input: RenderInput) -> RenderResult {
        let imageLayers = resolvedLayers(input.imageLayers)
        let circleLayers = input.circleLayers.mapValues { resolvedLayers($0) }
        if input.mode == .posterSlice {
            guard !imageLayers.isEmpty,
                  let poster = PasscodeLayerRenderer.renderPoster(layers: imageLayers, stretch: input.stretch) else {
                return RenderResult(poster: nil, sliced: [:], custom: [:], keysComputed: false,
                                    imageLayers: imageLayers, circleLayers: circleLayers)
            }
            guard input.includeKeys else {
                // Превью-режим: нарезка клавиш не нужна, она появится по завершении жеста/слайдера.
                return RenderResult(poster: poster, sliced: [:], custom: [:], keysComputed: false,
                                    imageLayers: imageLayers, circleLayers: circleLayers)
            }
            let raw = PasscodeLayerRenderer.slicePoster(poster, maskToCircles: input.mask)
            let sliced = input.useResolution
                ? raw.mapValues { PasscodeEditorImageEngine.scaled($0, scaleX: input.scaleX, scaleY: input.scaleY) }
                : raw
            return RenderResult(poster: poster, sliced: sliced, custom: [:], keysComputed: true,
                                imageLayers: imageLayers, circleLayers: circleLayers)
        }
        var rendered: [String: UIImage] = [:]
        for digit in circleLayers.keys.sorted() {
            guard let layers = circleLayers[digit], !layers.isEmpty, input.includeKeys else { continue }
            guard let key = PasscodeLayerRenderer.renderKey(layers: layers, stretch: input.stretch, maskCircle: input.mask) else { continue }
            rendered[digit] = input.useResolution
                ? PasscodeEditorImageEngine.scaled(key, scaleX: input.scaleX, scaleY: input.scaleY)
                : key
        }
        return RenderResult(poster: nil, sliced: [:], custom: rendered, keysComputed: input.includeKeys,
                            imageLayers: imageLayers, circleLayers: circleLayers)
    }

    // MARK: - черновик

    private struct DraftLayer: Codable {
        var name: String
        var digit: String?
        var file: String
        var offsetX: CGFloat
        var offsetY: CGFloat
        var scale: CGFloat
        var rotation: CGFloat
        var opacity: Double
        var brightness: Double
        var contrast: Double
        var saturation: Double
        var blur: Double
    }

    private struct Draft: Codable {
        var savedAt: Date
        var sliceMode: String
        var maskToCircles: Bool
        var stretchImage: Bool
        var useCustomResolution: Bool
        var customWidthOffset: Int
        var customHeightOffset: Int
        var layers: [DraftLayer]
    }

    /// Каталог черновика в Documents: draft.json + PNG-файлы слоёв.
    static var draftDirectory: URL {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("EditorDraft", isDirectory: true)
    }

    static func draftExists() -> Bool {
        FileManager.default.fileExists(atPath: draftDirectory.appendingPathComponent("draft.json").path)
    }

    /// Один показ диалога восстановления черновика за запуск приложения.
    static var draftRestoreOfferedThisLaunch = false

    /// Автосохранение черновика: не чаще чем через 2.5 с после последнего изменения.
    private func scheduleDraftSave() {
        draftSaveDebounce?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.saveDraft() }
        draftSaveDebounce = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.5, execute: work)
    }

    /// Сохраняет состояние редактора в Documents. Пустой редактор удаляет черновик.
    /// Черновик тяжелее 40 МБ не сохраняется, ошибки записи молча игнорируются:
    /// вспомогательная функция не должна ломать редактор.
    func saveDraft() {
        let flat = flatLayers
        guard !flat.isEmpty else { clearDraft(); return }
        do {
            try FileManager.default.createDirectory(at: Self.draftDirectory, withIntermediateDirectories: true)
            let existing = (try? FileManager.default.contentsOfDirectory(atPath: Self.draftDirectory.path)) ?? []
            for name in existing where name.hasSuffix(".png") {
                try? FileManager.default.removeItem(at: Self.draftDirectory.appendingPathComponent(name))
            }
            var draftLayers: [DraftLayer] = []
            var totalBytes = 0
            for (index, flatLayer) in flat.enumerated() {
                let light = PasscodeEditorImageEngine.normalizeAndDownsample(flatLayer.layer.originalImage, maxDimension: 1600)
                guard let data = light.pngData() else { continue }
                totalBytes += data.count
                if totalBytes > 40 * 1024 * 1024 { return }
                let file = "layer-\(index).png"
                try data.write(to: Self.draftDirectory.appendingPathComponent(file), options: .atomic)
                draftLayers.append(DraftLayer(name: flatLayer.layer.name,
                                               digit: flatLayer.digit,
                                               file: file,
                                               offsetX: flatLayer.layer.offset.x,
                                               offsetY: flatLayer.layer.offset.y,
                                               scale: flatLayer.layer.scale,
                                               rotation: flatLayer.layer.rotation,
                                               opacity: flatLayer.layer.opacity,
                                               brightness: flatLayer.layer.brightness,
                                               contrast: flatLayer.layer.contrast,
                                               saturation: flatLayer.layer.saturation,
                                               blur: flatLayer.layer.blur))
            }
            let draft = Draft(savedAt: Date(),
                              sliceMode: sliceMode.rawValue,
                              maskToCircles: maskToCircles,
                              stretchImage: stretchImage,
                              useCustomResolution: useCustomResolution,
                              customWidthOffset: customWidthOffset,
                              customHeightOffset: customHeightOffset,
                              layers: draftLayers)
            let data = try JSONEncoder().encode(draft)
            try data.write(to: Self.draftDirectory.appendingPathComponent("draft.json"), options: .atomic)
        } catch {
            // Черновик — вспомогательная функция; ошибки записи не всплывают в UI.
        }
    }

    func clearDraft() {
        try? FileManager.default.removeItem(at: Self.draftDirectory)
    }

    /// Загружает сохранённый черновик в редактор (поверх текущего состояния, с записью в undo).
    @discardableResult
    func restoreDraft() -> Bool {
        guard let data = try? Data(contentsOf: Self.draftDirectory.appendingPathComponent("draft.json")),
              let draft = try? JSONDecoder().decode(Draft.self, from: data) else { return false }
        var newImages: [PasscodeEditorLayer] = []
        var newCircles: [String: [PasscodeEditorLayer]] = [:]
        for draftLayer in draft.layers {
            guard let imgData = try? Data(contentsOf: Self.draftDirectory.appendingPathComponent(draftLayer.file)),
                  let image = UIImage(data: imgData) else { continue }
            var layer = PasscodeEditorLayer(name: draftLayer.name, image: image)
            layer.offset = CGPoint(x: draftLayer.offsetX, y: draftLayer.offsetY)
            layer.scale = draftLayer.scale
            layer.rotation = draftLayer.rotation
            layer.opacity = draftLayer.opacity
            layer.brightness = draftLayer.brightness
            layer.contrast = draftLayer.contrast
            layer.saturation = draftLayer.saturation
            layer.blur = draftLayer.blur
            if let digit = draftLayer.digit {
                newCircles[digit, default: []].append(layer)
            } else {
                newImages.append(layer)
            }
        }
        guard !newImages.isEmpty || !newCircles.isEmpty else { return false }
        recordUndo()
        imageLayers = newImages
        circleLayers = newCircles
        sliceMode = PasscodeSliceMode(rawValue: draft.sliceMode) ?? .posterSlice
        maskToCircles = draft.maskToCircles
        stretchImage = draft.stretchImage
        useCustomResolution = draft.useCustomResolution
        customWidthOffset = draft.customWidthOffset
        customHeightOffset = draft.customHeightOffset
        selectedLayerID = nil
        selectedDigit = nil
        errorMessage = nil
        refreshRendering()
        return true
    }

    func selectLayer(id: UUID, digit: String?) {
        selectedLayerID = id
        selectedDigit = digit
    }

    func selectTopLayer(atGridPoint point: CGPoint) {
        guard sliceMode == .posterSlice else { return }
        let canvas = PasscodeLayerRenderer.gridSize
        for layer in imageLayers.reversed() {
            let base = PasscodeLayerRenderer.baseSize(for: layer.image, in: canvas, stretch: stretchImage)
            let width = max(1, base.width * layer.scale)
            let height = max(1, base.height * layer.scale)
            let center = CGPoint(x: canvas.width / 2.0 + layer.offset.x,
                                 y: canvas.height / 2.0 + layer.offset.y)
            let radians = -layer.rotation * .pi / 180.0
            let dx = point.x - center.x
            let dy = point.y - center.y
            let localX = dx * cos(radians) - dy * sin(radians)
            let localY = dx * sin(radians) + dy * cos(radians)
            if abs(localX) <= width / 2.0 && abs(localY) <= height / 2.0 {
                selectLayer(id: layer.id, digit: nil)
                return
            }
        }
    }

    @discardableResult
    func selectTopLayer(inCircle digit: String, atTilePoint point: CGPoint) -> Bool {
        guard let layers = circleLayers[digit], !layers.isEmpty else { return false }
        let tile = PasscodeLayerRenderer.keyTileSize
        for layer in layers.reversed() {
            let base = PasscodeLayerRenderer.baseSize(for: layer.image, in: tile, stretch: stretchImage)
            let width = max(1, base.width * layer.scale)
            let height = max(1, base.height * layer.scale)
            let center = CGPoint(x: tile.width / 2.0 + layer.offset.x,
                                 y: tile.height / 2.0 + layer.offset.y)
            let radians = -layer.rotation * .pi / 180.0
            let dx = point.x - center.x
            let dy = point.y - center.y
            let localX = dx * cos(radians) - dy * sin(radians)
            let localY = dx * sin(radians) + dy * cos(radians)
            if abs(localX) <= width / 2.0 && abs(localY) <= height / 2.0 {
                selectLayer(id: layer.id, digit: digit)
                return true
            }
        }
        return false
    }

    func addLayer(image: UIImage, digit: String?) {
        recordUndo()
        let normalized = PasscodeEditorImageEngine.normalizeAndDownsample(image, maxDimension: 2048)
        var layer = PasscodeEditorLayer(name: "", image: normalized)
        if let digit {
            let next = (circleLayers[digit]?.count ?? 0) + 1
            layer.name = "\(L("Кружок", "Circle")) \(digit)\(next > 1 ? " · \(next)" : "")"
            circleLayers[digit, default: []].append(layer)
            sliceMode = .individualKeys
            selectedDigit = digit
        } else {
            let next = imageLayers.count + 1
            layer.name = "\(L("Слой", "Layer")) \(next)"
            imageLayers.append(layer)
            sliceMode = .posterSlice
            selectedDigit = nil
        }
        selectedLayerID = layer.id
        errorMessage = nil
        refreshRendering()
    }

    func setPosterImage(_ image: UIImage) {
        addLayer(image: image, digit: nil)
    }

    func setIndividualKey(digit: String, image: UIImage) {
        recordUndo()
        let normalized = PasscodeEditorImageEngine.normalizeAndDownsample(image, maxDimension: 1024)
        let layer = PasscodeEditorLayer(name: "\(L("Кружок", "Circle")) \(digit)", image: normalized)
        circleLayers[digit] = [layer]
        sliceMode = .individualKeys
        selectedDigit = digit
        selectedLayerID = layer.id
        errorMessage = nil
        refreshRendering()
    }

    func clearIndividualKey(digit: String) {
        recordUndo()
        circleLayers.removeValue(forKey: digit)
        if selectedLayerDigit == digit || selectedLayerID == nil {
            selectedLayerID = nil
            selectedDigit = nil
        }
        refreshRendering()
    }

    func fillTenCirclesFromPoster() {
        guard !imageLayers.isEmpty else {
            errorMessage = L("Сначала добавь изображение.", "Add an image first.")
            return
        }
        guard let poster = PasscodeLayerRenderer.renderPoster(layers: Self.resolvedLayers(imageLayers), stretch: stretchImage) else { return }
        let tiles = PasscodeLayerRenderer.slicePoster(poster, maskToCircles: true)
        guard !tiles.isEmpty else { return }
        recordUndo()
        var newLayers: [String: [PasscodeEditorLayer]] = [:]
        var firstID: UUID?
        var firstDigit: String?
        for button in PasscodeEditorLayout.buttons {
            guard let tile = tiles[button.digit] else { continue }
            let layer = PasscodeEditorLayer(name: "\(L("Кружок", "Circle")) \(button.digit)", image: tile)
            newLayers[button.digit] = [layer]
            if firstID == nil { firstID = layer.id; firstDigit = button.digit }
        }
        circleLayers = newLayers
        sliceMode = .individualKeys
        selectedLayerID = firstID
        selectedDigit = firstDigit
        errorMessage = nil
        refreshRendering()
    }

    func convertToImage() {
        if sliceMode == .individualKeys {
            var keys: [String: UIImage] = [:]
            for digit in circleLayers.keys.sorted() {
                guard let layers = circleLayers[digit], !layers.isEmpty else { continue }
                let resolved = Self.resolvedLayers(layers)
                guard let key = PasscodeLayerRenderer.renderKey(layers: resolved, stretch: stretchImage, maskCircle: maskToCircles) else { continue }
                keys[digit] = scaleForResolution(key)
            }
            customKeys = keys
            guard !keys.isEmpty else {
                recordUndo()
                sliceMode = .posterSlice
                selectedLayerID = imageLayers.last?.id
                selectedDigit = nil
                errorMessage = nil
                refreshRendering()
                return
            }
            guard let poster = PasscodeLayerRenderer.composePosterFromKeys(keys) else {
                errorMessage = L("Не удалось собрать изображение из кружков.", "Could not combine the circles into an image.")
                return
            }
            recordUndo()
            let layer = PasscodeEditorLayer(name: L("Изображение", "Image"), image: poster)
            imageLayers = [layer]
            circleLayers = [:]
            sliceMode = .posterSlice
            selectedLayerID = layer.id
            selectedDigit = nil
            errorMessage = nil
            refreshRendering()
        } else {
            guard !imageLayers.isEmpty,
                  let poster = PasscodeLayerRenderer.renderPoster(layers: Self.resolvedLayers(imageLayers), stretch: stretchImage) else { return }
            recordUndo()
            let layer = PasscodeEditorLayer(name: L("Изображение", "Image"), image: poster)
            imageLayers = [layer]
            circleLayers = [:]
            selectedLayerID = layer.id
            selectedDigit = nil
            errorMessage = nil
            refreshRendering()
        }
    }

    func switchMode(to mode: PasscodeSliceMode) {
        if mode == sliceMode { return }
        if mode == .individualKeys, circleLayers.isEmpty, !imageLayers.isEmpty {
            fillTenCirclesFromPoster()
            return
        }
        if mode == .posterSlice, imageLayers.isEmpty, !circleLayers.isEmpty {
            convertToImage()
            return
        }
        recordUndo()
        sliceMode = mode
        selectedLayerID = nil
        selectedDigit = nil
        errorMessage = nil
        refreshRendering()
    }

    private func mutateSelected(_ body: (inout PasscodeEditorLayer) -> Void, preview: Bool = true) {
        guard let selectedLayerID else { return }
        for digit in Array(circleLayers.keys) {
            guard var layers = circleLayers[digit], let index = layers.firstIndex(where: { $0.id == selectedLayerID }) else { continue }
            body(&layers[index])
            circleLayers[digit] = layers
            if preview { schedulePreviewRendering() } else { refreshRendering() }
            return
        }
        if let index = imageLayers.firstIndex(where: { $0.id == selectedLayerID }) {
            body(&imageLayers[index])
            if preview { schedulePreviewRendering() } else { refreshRendering() }
        }
    }

    func beginTransformGesture() {
        guard !transformSessionActive else { return }
        transformSessionActive = true
        recordUndo()
    }

    func endTransformGesture() {
        guard transformSessionActive else { return }
        transformSessionActive = false
        snapGuideX = nil
        snapGuideY = nil
        hardSnapActiveX = false
        hardSnapActiveY = false
        refreshRendering()
    }

    private func snapContainer() -> (container: CGSize, origin: CGPoint) {
        if sliceMode == .individualKeys, let digit = selectedLayerDigit,
           let button = PasscodeEditorLayout.buttons.first(where: { $0.digit == digit }) {
            let tile = PasscodeLayerRenderer.keyTileSize
            let centerX = CGFloat(button.col) * 305.0 + 305.0 / 2.0
            let centerY = CGFloat(button.row) * 287.0 + 287.0 / 2.0
            return (tile, CGPoint(x: centerX - tile.width / 2.0, y: centerY - tile.height / 2.0))
        }
        return (PasscodeLayerRenderer.gridSize, .zero)
    }

    /// Радиус мягкого подсветивания направляющей и жёсткого прилипания (в координатах сетки).
    static let snapPreviewRadius: CGFloat = 70.0
    static let snapRadius: CGFloat = 20.0

    private var hardSnapActiveX = false
    private var hardSnapActiveY = false

    /// Точки прилипания по оси X: (смещение слоя, координата направляющей).
    private func snapXCandidates(container: CGSize, layerWidth: CGFloat) -> [(offset: CGFloat, guide: CGFloat)] {
        var candidates: [(offset: CGFloat, guide: CGFloat)] = []
        let centerX = container.width / 2.0
        // центр контейнера
        candidates.append((0, centerX))
        // края контейнера: картинка впритык
        let edgeX = (layerWidth - container.width) / 2.0
        candidates.append((edgeX, 0))
        candidates.append((-edgeX, container.width))
        if sliceMode == .individualKeys {
            // кружок: центры четвертей тайла — для небольших слоёв внутри клавиши
            let quarterX = container.width / 4.0
            candidates.append((quarterX - centerX, quarterX))
            candidates.append(((container.width - quarterX) - centerX, container.width - quarterX))
        } else {
            // постер: центры всех десяти кружков — картинку можно поставить
            // точно на центр любой клавиши (по осям независимо)
            for button in PasscodeEditorLayout.buttons {
                let keyCenterX = CGFloat(button.col) * 305.0 + 305.0 / 2.0
                candidates.append((keyCenterX - centerX, keyCenterX))
            }
        }
        return candidates
    }

    private func snapYCandidates(container: CGSize, layerHeight: CGFloat) -> [(offset: CGFloat, guide: CGFloat)] {
        var candidates: [(offset: CGFloat, guide: CGFloat)] = []
        let centerY = container.height / 2.0
        candidates.append((0, centerY))
        let edgeY = (layerHeight - container.height) / 2.0
        candidates.append((edgeY, 0))
        candidates.append((-edgeY, container.height))
        if sliceMode == .individualKeys {
            let quarterY = container.height / 4.0
            candidates.append((quarterY - centerY, quarterY))
            candidates.append(((container.height - quarterY) - centerY, container.height - quarterY))
        } else {
            for button in PasscodeEditorLayout.buttons {
                let keyCenterY = CGFloat(button.row) * 287.0 + 287.0 / 2.0
                candidates.append((keyCenterY - centerY, keyCenterY))
            }
        }
        return candidates
    }

    /// Два уровня: внутри snapPreviewRadius — только направляющая, внутри snapRadius —
    /// точное прилипание и хаптика при входе в жёсткую зону.
    private func resolveSnap(candidates: [(offset: CGFloat, guide: CGFloat)],
                             value: CGFloat,
                             axis: String) -> (offset: CGFloat, guide: CGFloat?, hard: Bool) {
        var bestHard: (offset: CGFloat, guide: CGFloat, distance: CGFloat)?
        var bestPreview: (offset: CGFloat, guide: CGFloat, distance: CGFloat)?
        for candidate in candidates {
            let distance = abs(value - candidate.offset)
            if distance <= Self.snapRadius, bestHard == nil || distance < bestHard!.distance {
                bestHard = (candidate.offset, candidate.guide, distance)
            } else if distance <= Self.snapPreviewRadius, bestPreview == nil || distance < bestPreview!.distance {
                bestPreview = (candidate.offset, candidate.guide, distance)
            }
        }
        if let hard = bestHard {
            let wasHard = axis == "x" ? hardSnapActiveX : hardSnapActiveY
            if !wasHard { editorSnapHaptic() }
            if axis == "x" { hardSnapActiveX = true } else { hardSnapActiveY = true }
            return (hard.offset, hard.guide, true)
        }
        if axis == "x" { hardSnapActiveX = false } else { hardSnapActiveY = false }
        if let preview = bestPreview { return (value, preview.guide, false) }
        return (value, nil, false)
    }

    func setSelectedOffset(_ offset: CGPoint, snap: Bool = true) {
        guard let layer = selectedLayer else { return }
        var target = offset
        snapGuideX = nil
        snapGuideY = nil
        if snap {
            let layout = snapContainer()
            let container = layout.container
            let base = PasscodeLayerRenderer.baseSize(for: layer.image, in: container, stretch: stretchImage)
            let layerWidth = base.width * layer.scale
            let layerHeight = base.height * layer.scale
            let x = resolveSnap(candidates: snapXCandidates(container: container, layerWidth: layerWidth),
                                value: target.x, axis: "x")
            let y = resolveSnap(candidates: snapYCandidates(container: container, layerHeight: layerHeight),
                                value: target.y, axis: "y")
            target.x = x.offset
            target.y = y.offset
            if let guideX = x.guide { snapGuideX = layout.origin.x + guideX } else { snapGuideX = nil }
            if let guideY = y.guide { snapGuideY = layout.origin.y + guideY } else { snapGuideY = nil }
        }
        mutateSelected { $0.offset = target }
    }

    /// Пересчитывает прилипание по текущему смещению (по выходу из жеста масштаба/поворота).
    func snapCurrentOffset() {
        guard let layer = selectedLayer else { return }
        setSelectedOffset(layer.offset, snap: true)
    }

    func setSelectedScale(_ scale: CGFloat) {
        let clamped = max(0.2, min(8.0, scale))
        mutateSelected { $0.scale = clamped }
    }

    func setSelectedRotation(_ rotation: CGFloat) {
        mutateSelected { $0.rotation = rotation }
    }

    func setSelectedOpacity(_ opacity: Double) {
        let clamped = max(0.0, min(1.0, opacity))
        mutateSelected { $0.opacity = clamped }
    }

    func setSelectedBrightness(_ value: Double) {
        previewOnly = true
        mutateSelected { layer in
            layer.brightness = value
            updateFastPreview(&layer)
        }
    }

    func setSelectedContrast(_ value: Double) {
        previewOnly = true
        mutateSelected { layer in
            layer.contrast = value
            updateFastPreview(&layer)
        }
    }

    func setSelectedSaturation(_ value: Double) {
        previewOnly = true
        mutateSelected { layer in
            layer.saturation = value
            updateFastPreview(&layer)
        }
    }

    func setSelectedBlur(_ value: Double) {
        previewOnly = true
        mutateSelected { layer in
            layer.blur = value
            updateFastPreview(&layer)
        }
    }

    func resetSelectedCalibration() {
        recordUndo()
        mutateSelected { layer in
            layer.offset = .zero
            layer.scale = 1.0
            layer.rotation = 0.0
            layer.opacity = 1.0
            layer.brightness = 0.0
            layer.contrast = 1.0
            layer.saturation = 1.0
            layer.blur = 0.0
        }
    }

    func resetSelectedCrop() {
        guard selectedLayer != nil else { return }
        recordUndo()
        mutateSelected { layer in
            layer.offset = .zero
            layer.scale = 1.0
            layer.rotation = 0.0
        }
        snapGuideX = nil
        snapGuideY = nil
    }

    func duplicateSelectedLayer() {
        guard let layer = selectedLayer else { return }
        recordUndo()
        var copy = layer
        copy.id = UUID()
        copy.name = "\(layer.name) \(L("· копия", "· copy"))"
        copy.offset = CGPoint(x: layer.offset.x + 24.0, y: layer.offset.y + 24.0)
        if let digit = selectedLayerDigit,
           let layers = circleLayers[digit],
           let index = layers.firstIndex(where: { $0.id == layer.id }) {
            circleLayers[digit]?.insert(copy, at: index + 1)
        } else if let index = imageLayers.firstIndex(where: { $0.id == layer.id }) {
            imageLayers.insert(copy, at: index + 1)
        }
        selectedLayerID = copy.id
        refreshRendering()
    }

    func replaceSelectedLayer(image: UIImage) {
        guard selectedLayer != nil else { return }
        recordUndo()
        let isCircle = selectedLayerDigit != nil
        let normalized = PasscodeEditorImageEngine.normalizeAndDownsample(image, maxDimension: isCircle ? 1024 : 2048)
        mutateSelected({ layer in
            layer.originalImage = normalized
            layer.sourceRevision += 1
            layer.processedSignature = nil
            layer.offset = .zero
            layer.scale = 1.0
            layer.rotation = 0.0
            layer.brightness = 0.0
            layer.contrast = 1.0
            layer.saturation = 1.0
            layer.blur = 0.0
        }, preview: false)
        snapGuideX = nil
        snapGuideY = nil
        errorMessage = nil
    }

    func deleteLayer(id: UUID, digit: String?) {
        recordUndo()
        if let digit, var layers = circleLayers[digit] {
            layers.removeAll { $0.id == id }
            if layers.isEmpty { circleLayers.removeValue(forKey: digit) } else { circleLayers[digit] = layers }
        } else {
            imageLayers.removeAll { $0.id == id }
        }
        if selectedLayerID == id {
            if let last = flatLayers.last {
                selectedLayerID = last.id
                selectedDigit = last.digit
            } else {
                selectedLayerID = nil
                selectedDigit = nil
            }
        }
        refreshRendering()
    }

    var firstEmptyDigit: String? {
        PasscodeEditorLayout.buttons.first { (circleLayers[$0.digit] ?? []).isEmpty }?.digit
    }

    /// Добавляет цветовой слой: однотонную заливку или вертикальный градиент.
    /// Изображение генерируется заранее, поэтому для остального конвейера
    /// (рендер, экспорт, черновик) такой слой не отличается от фото.
    func addColorLayer(colorTop: UIColor, colorBottom: UIColor, digit: String?) {
        recordUndo()
        let image = PasscodeEditorImageEngine.gradientImage(size: CGSize(width: 1024, height: 1024),
                                                            top: colorTop,
                                                            bottom: colorBottom)
        var layer = PasscodeEditorLayer(name: "", image: image)
        if let digit {
            let next = (circleLayers[digit]?.count ?? 0) + 1
            layer.name = "\(L("Кружок", "Circle")) \(digit)\(next > 1 ? " · \(next)" : "")"
            circleLayers[digit, default: []].append(layer)
            sliceMode = .individualKeys
            selectedDigit = digit
        } else {
            let next = imageLayers.count + 1
            let same = colorTop.isEqual(colorBottom)
            layer.name = "\(same ? L("Цвет", "Color") : L("Градиент", "Gradient")) \(next)"
            imageLayers.append(layer)
            sliceMode = .posterSlice
            selectedDigit = nil
        }
        selectedLayerID = layer.id
        errorMessage = nil
        refreshRendering()
    }

    /// Сбрасывает только фильтры выбранного слоя (яркость/контраст/насыщенность/размытие),
    /// не трогая положение, размер и поворот.
    func resetSelectedFilters() {
        guard selectedLayer != nil else { return }
        recordUndo()
        previewOnly = false
        fastPreviewSource = nil
        mutateSelected({ layer in
            layer.brightness = 0.0
            layer.contrast = 1.0
            layer.saturation = 1.0
            layer.blur = 0.0
        }, preview: false)
    }

    func addPhotosToTray(_ images: [UIImage]) {
        guard !images.isEmpty else { return }
        for image in images {
            let normalized = PasscodeEditorImageEngine.normalizeAndDownsample(image, maxDimension: 1600)
            let thumbnail = PasscodeEditorImageEngine.normalizeAndDownsample(image, maxDimension: 240)
            trayPhotos.append(PasscodeTrayPhoto(id: UUID(), image: normalized, thumbnail: thumbnail))
        }
    }

    func assignTrayPhoto(id: UUID, toDigit digit: String?) {
        guard let photo = trayPhotos.first(where: { $0.id == id }) else { return }
        addLayer(image: photo.image, digit: digit)
    }

    func removeTrayPhoto(id: UUID) {
        trayPhotos.removeAll { $0.id == id }
    }

    func swapKeys(from source: String, to target: String) {
        guard source != target else { return }
        let sourceLayers = circleLayers[source] ?? []
        let targetLayers = circleLayers[target] ?? []
        if sourceLayers.isEmpty && targetLayers.isEmpty { return }
        recordUndo()
        circleLayers[source] = targetLayers.isEmpty ? nil : targetLayers
        circleLayers[target] = sourceLayers.isEmpty ? nil : sourceLayers
        sliceMode = .individualKeys
        if let selectedLayerID {
            if (circleLayers[source] ?? []).contains(where: { $0.id == selectedLayerID }) {
                selectedDigit = source
            } else if (circleLayers[target] ?? []).contains(where: { $0.id == selectedLayerID }) {
                selectedDigit = target
            }
        }
        errorMessage = nil
        refreshRendering()
    }

    func deleteSelectedLayer() {
        guard let id = selectedLayerID else { return }
        deleteLayer(id: id, digit: selectedLayerDigit)
    }

    func moveLayer(id: UUID, to targetID: UUID, digit: String?) {
        guard id != targetID else { return }
        recordUndo()
        if let digit, var layers = circleLayers[digit],
           let from = layers.firstIndex(where: { $0.id == id }),
           let to = layers.firstIndex(where: { $0.id == targetID }) {
            let item = layers.remove(at: from)
            layers.insert(item, at: min(to, layers.count))
            circleLayers[digit] = layers
        } else if let from = imageLayers.firstIndex(where: { $0.id == id }),
                  let to = imageLayers.firstIndex(where: { $0.id == targetID }) {
            let item = imageLayers.remove(at: from)
            imageLayers.insert(item, at: min(to, imageLayers.count))
        }
        refreshRendering()
    }

    func removeBackgroundFromSelectedLayer() {
        guard let layer = selectedLayer, !busyRemovingBackground else { return }
        if #available(iOS 17.0, *) {
            busyRemovingBackground = true
            errorMessage = nil
            let original = layer.originalImage
            DispatchQueue.global(qos: .userInitiated).async {
                let cut = PasscodeLayerRenderer.removeForeground(from: original)
                DispatchQueue.main.async {
                    self.busyRemovingBackground = false
                    if let cut {
                        self.recordUndo()
                        self.mutateSelected { layer in
                            layer.originalImage = cut
                            layer.sourceRevision += 1
                            layer.processedSignature = nil
                        }
                    } else {
                        self.errorMessage = L("Не удалось удалить фон. Попробуй другое фото.", "Could not remove the background. Try another photo.")
                    }
                }
            }
        } else {
            errorMessage = L("Удаление фона доступно на iOS 17 и новее.", "Background removal requires iOS 17 or newer.")
        }
    }

    func refreshForResolutionSettings() {
        refreshRendering()
    }

    func setCustomResolutionEnabled(_ enabled: Bool) {
        useCustomResolution = enabled
        refreshRendering()
    }

    func adjustWidthOffset(by delta: Int) {
        customWidthOffset = max(-200, min(200, customWidthOffset + delta))
        refreshRendering()
    }

    func adjustHeightOffset(by delta: Int) {
        customHeightOffset = max(-400, min(400, customHeightOffset + delta))
        refreshRendering()
    }

    func adjustBothOffsets(by delta: Int) {
        customWidthOffset = max(-200, min(200, customWidthOffset + delta))
        customHeightOffset = max(-400, min(400, customHeightOffset + delta))
        refreshRendering()
    }

    func setMaskToCircles(_ value: Bool) {
        maskToCircles = value
        refreshRendering()
    }

    func setStretchImage(_ value: Bool) {
        stretchImage = value
        refreshRendering()
    }

    func adopt(keys: [String: UIImage]) {
        recordUndo()
        imageLayers = []
        circleLayers = [:]
        selectedLayerID = nil
        selectedDigit = nil
        for button in PasscodeEditorLayout.buttons {
            guard let image = keys[button.digit] else { continue }
            let normalized = PasscodeEditorImageEngine.normalizeAndDownsample(image, maxDimension: 1024)
            let layer = PasscodeEditorLayer(name: "\(L("Кружок", "Circle")) \(button.digit)", image: normalized)
            circleLayers[button.digit] = [layer]
            if selectedLayerID == nil { selectedLayerID = layer.id; selectedDigit = button.digit }
        }
        sliceMode = .individualKeys
        maskToCircles = true
        errorMessage = nil
        refreshRendering()
    }

    func clearAll() {
        recordUndo()
        imageLayers = []
        circleLayers = [:]
        selectedLayerID = nil
        selectedDigit = nil
        transformSessionActive = false
        snapGuideX = nil
        snapGuideY = nil
        stretchImage = false
        maskToCircles = true
        slicedKeys = [:]
        customKeys = [:]
        posterPreview = nil
        useCustomResolution = false
        customWidthOffset = 0
        customHeightOffset = 0
        errorMessage = nil
        refreshRendering()
    }

    private func buildPassthmURL() -> URL? {
        let keys = effectiveKeys
        guard !keys.isEmpty else {
            errorMessage = L("Добавь хотя бы одну клавишу перед экспортом.", "Add at least one key before export.")
            return nil
        }
        do {
            let data = try PasscodeThemePackager.buildPassthm(
                keys: keys,
                telephonyVersion: targetVersion.code,
                language: languageTarget,
                bold: boldTarget
            )
            let url = FileManager.default.temporaryDirectory
                .appendingPathComponent("Nime-Custom-\(Int(Date().timeIntervalSince1970)).passthm")
            try data.write(to: url, options: .atomic)
            errorMessage = nil
            return url
        } catch {
            errorMessage = error.localizedDescription
            return nil
        }
    }

    func exportPassthm() -> [URL]? {
        flushRendering()
        guard let passthm = buildPassthmURL() else { return nil }
        let urls = [passthm]
        exportItem = PasscodeExportItem(urls: urls)
        return urls
    }
}

struct PasscodeShareSheet: UIViewControllerRepresentable {
    let items: [Any]

    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: items, applicationActivities: nil)
    }

    func updateUIViewController(_ controller: UIActivityViewController, context: Context) {}
}
