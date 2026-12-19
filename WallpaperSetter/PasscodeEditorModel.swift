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
    static let magnetThreshold: CGFloat = 2
    let previewLive = PasscodePreviewLiveState()

    static func snapNearZero(_ point: CGPoint) -> CGPoint {
        var result = point
        if abs(result.x) <= magnetThreshold { result.x = 0 }
        if abs(result.y) <= magnetThreshold { result.y = 0 }
        return result
    }

    @Published var sliceMode: PasscodeSliceMode = .posterSlice
    @Published var keypadLayout: PasscodeKeypadLayout = .ten
    @Published var imageLayers: [PasscodeEditorLayer] = []
    @Published var circleLayers: [String: [PasscodeEditorLayer]] = [:]
    @Published var circleCanvasSizes: [String: CGSize] = [:]
    @Published var showCropPrompt = false
    @Published var selectedLayerID: UUID?
    @Published var selectedDigit: String?
    @Published var maskToCircles: Bool = true
    @Published var stretchImage: Bool = false
    @Published var targetVersion: PasscodeTelephonyTarget = .all
    @Published var languageTarget: PasscodeLanguageTarget = .all
    @Published var boldTarget: PasscodeBoldTarget = .both
    @Published var useCustomResolution: Bool = false
    @Published var verticalBlockSpacing: Int = 0
    @Published var horizontalBlockSpacing: Int = 0
    @Published var combinedBlockSpacing: Int = 0
    @Published var customResolutionWidth: Int = 1170
    @Published var customResolutionHeight: Int = 2532
    @Published var savedCustomResolutionWidth: Int = 0
    @Published var savedCustomResolutionHeight: Int = 0
    @Published var exportItem: PasscodeExportItem?
    @Published var errorMessage: String?
    @Published var slicedKeys: [String: UIImage] = [:]
    @Published var customKeys: [String: UIImage] = [:]
    @Published var posterPreview: UIImage?
    @Published var canUndo = false
    @Published var canRedo = false
    @Published var busyRemovingBackground = false
    @Published var editAllLayers = false
    @Published var makeCirclesEnabled = true

    private struct Snapshot {
        var imageLayers: [PasscodeEditorLayer]
        var circleLayers: [String: [PasscodeEditorLayer]]
        var circleCanvasSizes: [String: CGSize]
        var selectedLayerID: UUID?
        var selectedDigit: String?
        var sliceMode: PasscodeSliceMode
        var keypadLayout: PasscodeKeypadLayout
        var maskToCircles: Bool
        var stretchImage: Bool
        var useCustomResolution: Bool
        var verticalBlockSpacing: Int
        var horizontalBlockSpacing: Int
        var customResolutionWidth: Int
        var customResolutionHeight: Int
        var makeCirclesEnabled: Bool
    }

    private var undoStack: [Snapshot] = []
    private var redoStack: [Snapshot] = []
    private var isTransformInProgress = false

    var activeButtons: [PasscodeEditorKey] {
        PasscodeEditorLayout.buttons(for: keypadLayout)
    }

    var keyCount: Int { activeButtons.count }

    var effectiveKeys: [String: UIImage] {
        let source = sliceMode == .posterSlice ? slicedKeys : customKeys
        let allowed = Set(activeButtons.map(\.digit))
        return source.filter { allowed.contains($0.key) }
    }

    var flatLayers: [PasscodeFlatLayer] {
        if sliceMode == .posterSlice {
            return imageLayers.map { PasscodeFlatLayer(id: $0.id, digit: nil, layer: $0) }
        }
        var result: [PasscodeFlatLayer] = []
        for button in activeButtons {
            guard let layers = circleLayers[button.digit] else { continue }
            for layer in layers {
                result.append(PasscodeFlatLayer(id: layer.id, digit: button.digit, layer: layer))
            }
        }
        return result
    }

    var layerCount: Int { flatLayers.count }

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
        guard useCustomResolution else { return Self.baseResolutionWidth }
        return max(240, min(6000, customResolutionWidth))
    }

    var targetResolutionHeight: Int {
        guard useCustomResolution else { return Self.baseResolutionHeight }
        return max(480, min(8000, customResolutionHeight))
    }

    var customResolutionWidthClamped: Int {
        max(240, min(6000, customResolutionWidth))
    }

    var customResolutionHeightClamped: Int {
        max(480, min(8000, customResolutionHeight))
    }

    var isCustomResolutionAtBase: Bool {
        customResolutionWidth == Self.baseResolutionWidth && customResolutionHeight == Self.baseResolutionHeight
    }

    var isCustomResolutionSaved: Bool {
        savedCustomResolutionWidth == customResolutionWidth && savedCustomResolutionHeight == customResolutionHeight
    }

    var hasSavedCustomResolution: Bool {
        savedCustomResolutionWidth > 0 && savedCustomResolutionHeight > 0
    }

    var resolutionScaleX: CGFloat {
        CGFloat(targetResolutionWidth) / CGFloat(Self.baseResolutionWidth)
    }

    var resolutionScaleY: CGFloat {
        CGFloat(targetResolutionHeight) / CGFloat(Self.baseResolutionHeight)
    }

    var bothOffsetLabel: String {
        let combined = (verticalBlockSpacing + horizontalBlockSpacing) / 2
        return verticalBlockSpacing == horizontalBlockSpacing
            ? "\(verticalBlockSpacing)"
            : "\(verticalBlockSpacing)/\(horizontalBlockSpacing)"
    }

    private var currentSnapshot: Snapshot {
        Snapshot(imageLayers: imageLayers,
                 circleLayers: circleLayers,
                 circleCanvasSizes: circleCanvasSizes,
                 selectedLayerID: selectedLayerID,
                 selectedDigit: selectedDigit,
                 sliceMode: sliceMode,
                 keypadLayout: keypadLayout,
                 maskToCircles: maskToCircles,
                 stretchImage: stretchImage,
                 useCustomResolution: useCustomResolution,
                 verticalBlockSpacing: verticalBlockSpacing,
                 horizontalBlockSpacing: horizontalBlockSpacing,
                 customResolutionWidth: customResolutionWidth,
                 customResolutionHeight: customResolutionHeight,
                 makeCirclesEnabled: makeCirclesEnabled)
    }

    private func syncUndoFlags() {
        canUndo = !undoStack.isEmpty
        canRedo = !redoStack.isEmpty
    }

    private func apply(_ snapshot: Snapshot) {
        imageLayers = snapshot.imageLayers
        circleLayers = snapshot.circleLayers
        circleCanvasSizes = snapshot.circleCanvasSizes
        selectedLayerID = snapshot.selectedLayerID
        selectedDigit = snapshot.selectedDigit
        sliceMode = snapshot.sliceMode
        keypadLayout = snapshot.keypadLayout
        maskToCircles = snapshot.maskToCircles
        stretchImage = snapshot.stretchImage
        useCustomResolution = snapshot.useCustomResolution
        verticalBlockSpacing = snapshot.verticalBlockSpacing
        horizontalBlockSpacing = snapshot.horizontalBlockSpacing
        customResolutionWidth = snapshot.customResolutionWidth
        customResolutionHeight = snapshot.customResolutionHeight
        makeCirclesEnabled = snapshot.makeCirclesEnabled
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

    private func scaleKeys(_ keys: [String: UIImage]) -> [String: UIImage] {
        guard useCustomResolution else { return keys }
        return keys.mapValues { scaleForResolution($0) }
    }

    func refreshRendering() {
        if sliceMode == .posterSlice {
            guard !imageLayers.isEmpty,
                  let poster = PasscodeLayerRenderer.renderPoster(layers: imageLayers, stretch: stretchImage) else {
                posterPreview = nil
                slicedKeys = [:]
                customKeys = [:]
                return
            }
            posterPreview = poster
            let raw = PasscodeLayerRenderer.slicePoster(poster, maskToCircles: maskToCircles, layout: keypadLayout)
            var rendered = scaleKeys(raw)
            slicedKeys = rendered
            customKeys = [:]
        } else {
            posterPreview = nil
            slicedKeys = [:]
            var rendered: [String: UIImage] = [:]
            for digit in circleLayers.keys.sorted() {
                let canvas = circleCanvasSizes[digit] ?? PasscodeLayerRenderer.keyTileSize
                guard let layers = circleLayers[digit], !layers.isEmpty,
                      let key = PasscodeLayerRenderer.renderKey(layers: layers, stretch: stretchImage, maskCircle: maskToCircles, canvasSize: canvas) else { continue }
                rendered[digit] = scaleForResolution(key)
            }
            customKeys = rendered
        }
    }

    func selectLayer(id: UUID, digit: String?) {
        selectedLayerID = id
        selectedDigit = digit
    }

    func addLayer(image: UIImage, digit: String?) {
        recordUndo()
        let normalized = PasscodeEditorImageEngine.normalizeAndDownsample(image, maxDimension: 2048)
        var layer = PasscodeEditorLayer(name: "", image: normalized)
        if let digit {
            if circleCanvasSizes[digit] == nil {
                circleCanvasSizes[digit] = PasscodeLayerRenderer.keyTileSize
            }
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
        circleCanvasSizes[digit] = normalized.size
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
        circleCanvasSizes.removeValue(forKey: digit)
        if selectedLayerDigit == digit || selectedLayerID == nil {
            selectedLayerID = nil
            selectedDigit = nil
        }
        refreshRendering()
    }

    func setKeypadLayout(_ layout: PasscodeKeypadLayout) {
        guard keypadLayout != layout else { return }
        recordUndo()
        keypadLayout = layout
        let allowed = Set(activeButtons.map(\.digit))
        if let digit = selectedDigit, !allowed.contains(digit) {
            selectedDigit = nil
            selectedLayerID = nil
        }
        errorMessage = nil
        refreshRendering()
    }

    func fillTenCirclesFromPoster() {
        guard !imageLayers.isEmpty else {
            errorMessage = L("Сначала добавь изображение.", "Add an image first.")
            return
        }
        guard let poster = PasscodeLayerRenderer.renderPoster(layers: imageLayers, stretch: stretchImage) else { return }
        let tiles = PasscodeLayerRenderer.slicePoster(poster, maskToCircles: true, layout: keypadLayout)
        guard !tiles.isEmpty else { return }
        recordUndo()
        var newLayers: [String: [PasscodeEditorLayer]] = [:]
        var newCanvases: [String: CGSize] = [:]
        var firstID: UUID?
        var firstDigit: String?
        for button in activeButtons {
            guard let tile = tiles[button.digit] else { continue }
            let layer = PasscodeEditorLayer(name: "\(L("Кружок", "Circle")) \(button.digit)", image: tile)
            newLayers[button.digit] = [layer]
            newCanvases[button.digit] = tile.size
            if firstID == nil { firstID = layer.id; firstDigit = button.digit }
        }
        circleLayers = newLayers
        circleCanvasSizes = newCanvases
        showCropPrompt = false
        sliceMode = .individualKeys
        selectedLayerID = firstID
        selectedDigit = firstDigit
        errorMessage = nil
        refreshRendering()
    }

    func convertToImage() {
        if sliceMode == .individualKeys {
            let keys = customKeys
            recordUndo()
            if let poster = PasscodeLayerRenderer.composePosterFromKeys(keys, layout: keypadLayout) {
                let layer = PasscodeEditorLayer(name: L("Изображение", "Image"), image: poster)
                imageLayers = [layer]
                selectedLayerID = layer.id
            } else {
                selectedLayerID = imageLayers.first?.id
            }
            selectedDigit = nil
            circleCanvasSizes = [:]
            showCropPrompt = false
            sliceMode = .posterSlice
            errorMessage = nil
            refreshRendering()
        } else {
            guard !imageLayers.isEmpty,
                  let poster = PasscodeLayerRenderer.renderPoster(layers: imageLayers, stretch: stretchImage) else { return }
            recordUndo()
            let layer = PasscodeEditorLayer(name: L("Изображение", "Image"), image: poster)
            imageLayers = [layer]
            selectedLayerID = layer.id
            selectedDigit = nil
            errorMessage = nil
            refreshRendering()
        }
    }

    func switchMode(to mode: PasscodeSliceMode) {
        if mode == sliceMode { return }
        if mode == .individualKeys, circleLayers.isEmpty, !imageLayers.isEmpty {
            sliceMode = .individualKeys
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
        refreshRendering()
    }

    private func mutateSelected(_ body: (inout PasscodeEditorLayer) -> Void) {
        guard let selectedLayerID else { return }
        if editAllLayers {
            for digit in Array(circleLayers.keys) {
                guard var layers = circleLayers[digit],
                      let index = layers.firstIndex(where: { $0.id == selectedLayerID }) else { continue }
                // apply to the selected layer and all other layers in this digit group
                for i in layers.indices { body(&layers[i]) }
                circleLayers[digit] = layers
            }
            for i in imageLayers.indices { body(&imageLayers[i]) }
            if !isTransformInProgress { refreshRendering() }
            return
        }
        for digit in Array(circleLayers.keys) {
            guard var layers = circleLayers[digit], let index = layers.firstIndex(where: { $0.id == selectedLayerID }) else { continue }
            body(&layers[index])
            circleLayers[digit] = layers
            if !isTransformInProgress { refreshRendering() }
            return
        }
        if let index = imageLayers.firstIndex(where: { $0.id == selectedLayerID }) {
            body(&imageLayers[index])
            if !isTransformInProgress { refreshRendering() }
        }
    }

    func beginTransformGesture() {
        recordUndo()
        isTransformInProgress = true
    }

    func endTransformGesture() {
        guard isTransformInProgress else { return }
        isTransformInProgress = false
        refreshRendering()
    }

    func commitSelectedTransform(offset: CGPoint, scale: CGFloat, rotation: CGFloat) {
        let clamped = max(0.2, min(8.0, scale))
        if isTransformInProgress {
            mutateSelected { layer in
                layer.offset = offset
                layer.scale = clamped
                layer.rotation = rotation
            }
            isTransformInProgress = false
            refreshRendering()
        } else {
            mutateSelected { layer in
                layer.offset = offset
                layer.scale = clamped
                layer.rotation = rotation
            }
        }
    }

    func setSelectedOffset(_ offset: CGPoint) {
        mutateSelected { $0.offset = offset }
    }

    func setSelectedScale(_ scale: CGFloat) {
        let clamped = max(0.2, min(8.0, scale))
        mutateSelected { $0.scale = clamped }
    }

    func setSelectedRotation(_ rotation: CGFloat) {
        mutateSelected { $0.rotation = rotation }
    }

    func setSelectedStretchX(_ value: CGFloat) {
        mutateSelected { $0.stretchX = max(0.5, min(3.0, value)) }
    }

    func setSelectedStretchY(_ value: CGFloat) {
        mutateSelected { $0.stretchY = max(0.5, min(3.0, value)) }
    }

    func setSelectedOpacity(_ opacity: Double) {
        let clamped = max(0.0, min(1.0, opacity))
        mutateSelected { $0.opacity = clamped }
    }

    func setSelectedBrightness(_ value: Double) {
        mutateSelected { layer in
            layer.brightness = value
            PasscodeLayerRenderer.refreshProcessedImage(&layer)
        }
    }

    func setSelectedContrast(_ value: Double) {
        mutateSelected { layer in
            layer.contrast = value
            PasscodeLayerRenderer.refreshProcessedImage(&layer)
        }
    }

    func setSelectedSaturation(_ value: Double) {
        mutateSelected { layer in
            layer.saturation = value
            PasscodeLayerRenderer.refreshProcessedImage(&layer)
        }
    }

    func setSelectedBlur(_ value: Double) {
        mutateSelected { layer in
            layer.blur = value
            PasscodeLayerRenderer.refreshProcessedImage(&layer)
        }
    }

    func resetSelectedTransform() {
        guard selectedLayerID != nil else { return }
        recordUndo()
        if editAllLayers {
            for digit in Array(circleLayers.keys) {
                guard var layers = circleLayers[digit] else { continue }
                for i in layers.indices {
                    layers[i].offset = .zero
                    layers[i].scale = 1.0
                    layers[i].rotation = 0.0
                }
                circleLayers[digit] = layers
            }
            for i in imageLayers.indices {
                imageLayers[i].offset = .zero
                imageLayers[i].scale = 1.0
                imageLayers[i].rotation = 0.0
            }
            refreshRendering()
            return
        }
        mutateSelected { layer in
            layer.offset = .zero
            layer.scale = 1.0
            layer.rotation = 0.0
        }
    }

    func resetSelectedCalibration() {
        recordUndo()
        if editAllLayers {
            for digit in Array(circleLayers.keys) {
                guard var layers = circleLayers[digit] else { continue }
                for i in layers.indices {
                    layers[i].offset = .zero
                    layers[i].scale = 1.0
                    layers[i].rotation = 0.0
                    layers[i].opacity = 1.0
                    layers[i].brightness = 0.0
                    layers[i].contrast = 1.0
                    layers[i].saturation = 1.0
                    layers[i].blur = 0.0
                    PasscodeLayerRenderer.refreshProcessedImage(&layers[i])
                }
                circleLayers[digit] = layers
            }
            for i in imageLayers.indices {
                imageLayers[i].offset = .zero
                imageLayers[i].scale = 1.0
                imageLayers[i].rotation = 0.0
                imageLayers[i].opacity = 1.0
                imageLayers[i].brightness = 0.0
                imageLayers[i].contrast = 1.0
                imageLayers[i].saturation = 1.0
                imageLayers[i].blur = 0.0
                PasscodeLayerRenderer.refreshProcessedImage(&imageLayers[i])
            }
            refreshRendering()
            return
        }
        mutateSelected { layer in
            layer.offset = .zero
            layer.scale = 1.0
            layer.rotation = 0.0
            layer.opacity = 1.0
            layer.brightness = 0.0
            layer.contrast = 1.0
            layer.saturation = 1.0
            layer.blur = 0.0
            PasscodeLayerRenderer.refreshProcessedImage(&layer)
        }
    }

    func deleteLayer(id: UUID, digit: String?) {
        recordUndo()
        if let digit, var layers = circleLayers[digit] {
            layers.removeAll { $0.id == id }
            if layers.isEmpty {
                circleLayers.removeValue(forKey: digit)
                circleCanvasSizes.removeValue(forKey: digit)
            } else { circleLayers[digit] = layers }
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
                            PasscodeLayerRenderer.refreshProcessedImage(&layer)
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
        if enabled {
            loadSavedCustomResolutionOrDefault()
        }
        refreshRendering()
    }

    func adjustVerticalSpacing(by delta: Int) {
        verticalBlockSpacing = max(-120, min(120, verticalBlockSpacing + delta))
        syncCombinedFromComponents()
        customResolutionHeight = max(480, min(8000, Self.baseResolutionHeight + verticalBlockSpacing * 3))
        refreshRendering()
    }

    func adjustHorizontalSpacing(by delta: Int) {
        horizontalBlockSpacing = max(-120, min(120, horizontalBlockSpacing + delta))
        syncCombinedFromComponents()
        customResolutionWidth = max(240, min(6000, Self.baseResolutionWidth + horizontalBlockSpacing * 2))
        refreshRendering()
    }

    func adjustCombinedSpacing(by delta: Int) {
        let clamped = max(-120, min(120, combinedBlockSpacing + delta))
        let deltaV = clamped - combinedBlockSpacing
        verticalBlockSpacing = max(-120, min(120, (verticalBlockSpacing + deltaV)))
        horizontalBlockSpacing = max(-120, min(120, (horizontalBlockSpacing + deltaV)))
        combinedBlockSpacing = clamped
        customResolutionHeight = max(480, min(8000, Self.baseResolutionHeight + verticalBlockSpacing * 3))
        customResolutionWidth = max(240, min(6000, Self.baseResolutionWidth + horizontalBlockSpacing * 2))
        refreshRendering()
    }

    func syncCombinedFromComponents() {
        let avg = ((verticalBlockSpacing + horizontalBlockSpacing) / 2)
        combinedBlockSpacing = max(-120, min(120, avg))
    }

    func restoreOffsetsFromStoredResolution() {
        verticalBlockSpacing = Int(max(-120, min(120, ((Double(customResolutionHeight) - Double(Self.baseResolutionHeight)) / 3.0).rounded())))
        horizontalBlockSpacing = Int(max(-120, min(120, ((Double(customResolutionWidth) - Double(Self.baseResolutionWidth)) / 2.0).rounded())))
        syncCombinedFromComponents()
    }

    func loadSavedCustomResolutionOrDefault() {
        if hasSavedCustomResolution {
            customResolutionWidth = max(240, min(6000, savedCustomResolutionWidth))
            customResolutionHeight = max(480, min(8000, savedCustomResolutionHeight))
        } else {
            customResolutionWidth = Self.baseResolutionWidth
            customResolutionHeight = Self.baseResolutionHeight
        }
        restoreOffsetsFromStoredResolution()
    }

    func saveCustomResolution() {
        ensureCustomResolutionInRange()
        savedCustomResolutionWidth = customResolutionWidth
        savedCustomResolutionHeight = customResolutionHeight
    }

    func ensureCustomResolutionInRange() {
        if customResolutionWidth != customResolutionWidthClamped { customResolutionWidth = customResolutionWidthClamped }
        if customResolutionHeight != customResolutionHeightClamped { customResolutionHeight = customResolutionHeightClamped }
    }

    func resetCustomResolutionToBase() {
        customResolutionWidth = Self.baseResolutionWidth
        customResolutionHeight = Self.baseResolutionHeight
        restoreOffsetsFromStoredResolution()
    }

    func setCustomResolutionSize(width: Int, height: Int) {
        customResolutionWidth = max(240, min(6000, width))
        customResolutionHeight = max(480, min(8000, height))
        restoreOffsetsFromStoredResolution()
        refreshRendering()
    }

    func setMaskToCircles(_ value: Bool) {
        maskToCircles = value
        if !value { makeCirclesEnabled = false }
        refreshRendering()
    }

    func setStretchImage(_ value: Bool) {
        stretchImage = value
        refreshRendering()
    }

    func resolveCropPrompt(disableCrop: Bool) {
        showCropPrompt = false
        setMaskToCircles(!disableCrop)
    }

    func adopt(normalized: PasscodeNormalizedTheme) {
        recordUndo()
        imageLayers = []
        circleLayers = [:]
        circleCanvasSizes = [:]
        selectedLayerID = nil
        selectedDigit = nil
        keypadLayout = (normalized.keys["*"] != nil || normalized.keys["#"] != nil) ? .twelve : .ten

        if normalized.sliceMode == .posterSlice, let poster = normalized.poster {
            let layer = PasscodeEditorLayer(name: L("Постер 915×1148", "Poster 915×1148"), image: poster)
            imageLayers = [layer]
            sliceMode = .posterSlice
            maskToCircles = false
            makeCirclesEnabled = false
            showCropPrompt = false
            selectedLayerID = layer.id
            selectedDigit = nil
        } else {
            for button in activeButtons {
                guard let image = normalized.keys[button.digit] else { continue }
                let norm = PasscodeEditorImageEngine.normalizeAndDownsample(image, maxDimension: 1024)
                let layer = PasscodeEditorLayer(name: "\(L("Кружок", "Circle")) \(button.digit)", image: norm)
                circleLayers[button.digit] = [layer]
                circleCanvasSizes[button.digit] = norm.size
                if selectedLayerID == nil {
                    selectedLayerID = layer.id
                    selectedDigit = button.digit
                }
            }
            sliceMode = .individualKeys
            maskToCircles = true
            makeCirclesEnabled = true
            showCropPrompt = !circleLayers.isEmpty
        }

        errorMessage = nil
        refreshRendering()
    }

    func adopt(keys: [String: UIImage], hasBigMarker: Bool = false) {
        let normalized = PasscodeThemeNormalizer.normalize(keys: keys, hasBigMarker: hasBigMarker)
        adopt(normalized: normalized)
    }

    func clearAll() {
        recordUndo()
        imageLayers = []
        circleLayers = [:]
        circleCanvasSizes = [:]
        showCropPrompt = false
        selectedLayerID = nil
        selectedDigit = nil
        stretchImage = false
        maskToCircles = true
        slicedKeys = [:]
        customKeys = [:]
        posterPreview = nil
        useCustomResolution = false
        maskToCircles = true
        makeCirclesEnabled = true
        verticalBlockSpacing = 0
        horizontalBlockSpacing = 0
        combinedBlockSpacing = 0
        customResolutionWidth = Self.baseResolutionWidth
        customResolutionHeight = Self.baseResolutionHeight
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
