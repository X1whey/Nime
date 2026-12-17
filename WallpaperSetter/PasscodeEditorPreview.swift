import SwiftUI
import UIKit
import UniformTypeIdentifiers

/// Перекрестие-маркер центра: короткие штрихи по горизонтали и вертикали.
struct CenterMarker: View {
    var color: Color
    var length: CGFloat
    var lineWidth: CGFloat

    var body: some View {
        ZStack {
            Rectangle().fill(color).frame(width: length, height: lineWidth)
            Rectangle().fill(color).frame(width: lineWidth, height: length)
        }
    }
}

struct PasscodeEditorPreviewView: View {
    @ObservedObject var editor: PasscodeThemeEditorModel
    @ObservedObject var liveTransform: PasscodeLiveTransformState
    /// Разметка центров сохраняется между запусками.
    @AppStorage("passcodeEditorShowCenters") private var showCenters = true
    var onAddImage: (String) -> Void = { _ in }

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var draggingDigit: String?
    @State private var dragTranslation: CGSize = .zero
    @State private var hoveredDigit: String?
    @State private var highlightedDigit: String?

    private let gridW: CGFloat = 915
    private let gridH: CGFloat = 1148
    private let colW: CGFloat = 305
    private let rowH: CGFloat = 287
    private let tile: CGFloat = 225
    private let selectionColor = Color(red: 0.20, green: 0.58, blue: 1.0)

    var body: some View {
        GeometryReader { proxy in
            let scale = min(proxy.size.width / gridW, proxy.size.height / gridH)
            let contentW = gridW * scale
            let contentH = gridH * scale
            ZStack {
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(Color.black)
                LinearGradient(colors: [Color.white.opacity(0.025), Color.clear, Color.black.opacity(0.18)],
                               startPoint: .topLeading, endPoint: .bottomTrailing)
                    .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))

                ZStack {
                    if editor.sliceMode == .posterSlice {
                        posterKeyHints(scale: scale)
                        ForEach(editor.imageLayers) { layer in
                            posterLayerView(layer, scale: scale)
                        }
                    } else {
                        ForEach(PasscodeEditorLayout.buttons, id: \.digit) { button in
                            circleKeyView(button: button, scale: scale)
                        }
                    }

                    guideLines(scale: scale, contentW: contentW, contentH: contentH)

                    // Разметка центров: перекрестия на центрах всех кружков и на центре
                    // холста, чтобы центр картинки было легко найти глазами.
                    if showCenters {
                        ForEach(PasscodeEditorLayout.buttons, id: \.digit) { button in
                            let center = PasscodeEditorLayout.center(of: button)
                            CenterMarker(color: Color.white.opacity(0.32), length: 12 * scale, lineWidth: 1)
                                .position(x: center.x * scale, y: center.y * scale)
                                .allowsHitTesting(false)
                        }
                        CenterMarker(color: Color.yellow.opacity(0.55), length: 16 * scale, lineWidth: 1)
                            .position(x: PasscodeLayerRenderer.gridSize.width / 2.0 * scale,
                                      y: PasscodeLayerRenderer.gridSize.height / 2.0 * scale)
                            .allowsHitTesting(false)
                    }

                    if draggingDigit == nil {
                        selectedTransformOverlay(scale: scale)
                            .zIndex(10)
                    }
                }
                .frame(width: contentW, height: contentH)
                .coordinateSpace(name: "passcodePreviewCanvas")
                .clipped()
                .contentShape(Rectangle())
                .simultaneousGesture(canvasTapGesture(scale: scale))
                .onDrop(of: [UTType.text], delegate: PasscodePhotoDropDelegate(targetDigit: nil, editor: editor))
            }
            .frame(width: contentW, height: contentH)
            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(Color(red: 0.10, green: 0.17, blue: 0.27).opacity(0.65), lineWidth: 0.8))
            .position(x: proxy.size.width / 2.0, y: proxy.size.height / 2.0)
        }
        .aspectRatio(gridW / gridH, contentMode: .fit)
        .frame(maxWidth: 220, maxHeight: .infinity)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(L("Предпросмотр клавиатуры код-пароля", "Passcode keypad preview"))
        .accessibilityIdentifier("passcode-editor-preview")
    }

    private func posterLayerView(_ layer: PasscodeEditorLayer, scale: CGFloat) -> some View {
        let canvas = PasscodeLayerRenderer.gridSize
        let base = PasscodeLayerRenderer.baseSize(for: layer.image, in: canvas, stretch: editor.stretchImage)
        let live = liveTransform.values(for: layer)
        return Image(uiImage: layer.image)
            .resizable()
            .frame(width: base.width * scale, height: base.height * scale)
            .scaleEffect(live.scale)
            .opacity(layer.opacity)
            .rotationEffect(.degrees(Double(live.rotation)))
            .position(x: (canvas.width / 2.0 + live.offset.x) * scale,
                      y: (canvas.height / 2.0 + live.offset.y) * scale)
    }

    @ViewBuilder
    private func posterKeyHints(scale: CGFloat) -> some View {
        ForEach(PasscodeEditorLayout.buttons, id: \.digit) { button in
            let center = CGPoint(x: (CGFloat(button.col) * colW + colW / 2.0) * scale,
                                 y: (CGFloat(button.row) * rowH + rowH / 2.0) * scale)
            let diameter = tile * scale
            let isHighlighted = highlightedDigit == button.digit
            ZStack {
                Circle()
                    .fill(isHighlighted
                          ? Color.white.opacity(0.16)
                          : Color.white.opacity(0.035))
            }
            .frame(width: diameter, height: diameter)
            .adaptiveInteractiveGlass(in: Circle())
            .contentShape(Circle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { _ in
                        highlightedDigit = button.digit
                    }
                    .onEnded { _ in highlightedDigit = nil }
            )
            .position(center)
            .animation(NIMEAnimation.spring(reduceMotion: reduceMotion), value: highlightedDigit)
                .accessibilityLabel(L("Клавиша \(button.digit)", "Key \(button.digit)"))
                .accessibilityHint(L("Нажатие показывает состояние нажатой клавиши", "Press previews the pressed key state"))
        }
    }

    @ViewBuilder
    private func circleKeyView(button: PasscodeEditorKey, scale: CGFloat) -> some View {
        let center = CGPoint(x: (CGFloat(button.col) * colW + colW / 2.0) * scale,
                             y: (CGFloat(button.row) * rowH + rowH / 2.0) * scale)
        let diameter = tile * scale
        let layers = editor.circleLayers[button.digit] ?? []
        let isDragging = draggingDigit == button.digit
        let isHovered = hoveredDigit == button.digit && draggingDigit != button.digit
        ZStack {
            if layers.isEmpty {
                Button {
                    editorHaptic()
                    onAddImage(button.digit)
                } label: {
                    ZStack {
                        Circle()
                            .fill(Color.white.opacity(0.035))
                        Image(systemName: "plus")
                            .font(.system(size: diameter * 0.34, weight: .semibold))
                            .foregroundStyle(Color.white.opacity(0.90))
                    }
                    .frame(width: diameter, height: diameter)
                    .adaptiveInteractiveGlass(in: Circle())
                    .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(L("Добавить картинку на кружок \(button.digit)", "Add image to circle \(button.digit)"))
            } else {
                ZStack {
                    circleTile(layers: layers, scale: scale)
                    if isHovered {
                        Circle()
                            .stroke(Color.yellow.opacity(0.96), lineWidth: 2)
                            .frame(width: diameter + 6, height: diameter + 6)
                            .allowsHitTesting(false)
                    }
                }
                .frame(width: diameter, height: diameter)
                .adaptiveInteractiveGlass(in: Circle())
                .contentShape(Circle())
                .gesture(keyDragGesture(for: button.digit, scale: scale))
                .onDrop(of: [UTType.text], delegate: PasscodePhotoDropDelegate(targetDigit: button.digit, editor: editor))
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(L("Клавиша \(button.digit)", "Key \(button.digit)"))
                .accessibilityHint(L("Тап выбирает. Долгое нажатие и перетаскивание меняет местами.", "Tap to select. Long press and drag to swap."))
            }
        }
        .frame(width: colW * scale, height: rowH * scale)
        .position(center)
        .offset(isDragging ? dragTranslation : .zero)
        .scaleEffect(isDragging ? 1.08 : 1.0)
        .zIndex(isDragging ? 20 : (isHovered ? 10 : 1))
        .animation(NIMEAnimation.spring(reduceMotion: reduceMotion), value: draggingDigit)
        .animation(NIMEAnimation.spring(reduceMotion: reduceMotion), value: hoveredDigit)
    }

    private func keyDragGesture(for digit: String, scale: CGFloat) -> some Gesture {
        LongPressGesture(minimumDuration: 0.24, maximumDistance: 14)
            .sequenced(before: DragGesture(minimumDistance: 0, coordinateSpace: .named("passcodePreviewCanvas")))
            .onChanged { value in
                switch value {
                case .first(true):
                    break
                case .second(true, let drag):
                    guard let drag else { return }
                    if draggingDigit == nil {
                        draggingDigit = digit
                        dragTranslation = .zero
                        editorHaptic()
                    }
                    dragTranslation = drag.translation
                    hoveredDigit = keyDigit(at: drag.location, scale: scale)
                default:
                    break
                }
            }
            .onEnded { value in
                if case .second(true, let drag) = value, let drag {
                    if let target = keyDigit(at: drag.location, scale: scale),
                       target != digit, let source = draggingDigit {
                        editorHaptic()
                        withAnimation(NIMEAnimation.spring(reduceMotion: reduceMotion)) {
                            editor.swapKeys(from: source, to: target)
                        }
                    }
                }
                withAnimation(NIMEAnimation.spring(reduceMotion: reduceMotion)) {
                    draggingDigit = nil
                    hoveredDigit = nil
                    dragTranslation = .zero
                }
            }
    }

    private func keyDigit(at location: CGPoint, scale: CGFloat) -> String? {
        let gridPoint = CGPoint(x: location.x / max(0.01, scale), y: location.y / max(0.01, scale))
        for button in PasscodeEditorLayout.buttons {
            let centerX = CGFloat(button.col) * colW + colW / 2.0
            let centerY = CGFloat(button.row) * rowH + rowH / 2.0
            let half = tile / 2.0 + 18
            if abs(gridPoint.x - centerX) <= half && abs(gridPoint.y - centerY) <= half {
                return button.digit
            }
        }
        return nil
    }

    @ViewBuilder
    private func circleTile(layers: [PasscodeEditorLayer], scale: CGFloat) -> some View {
        let size = tile * scale
        let content = ZStack {
            ForEach(layers) { layer in
                let base = PasscodeLayerRenderer.baseSize(for: layer.image,
                                                          in: PasscodeLayerRenderer.keyTileSize,
                                                          stretch: editor.stretchImage)
                let live = liveTransform.values(for: layer)
                Image(uiImage: layer.image)
                    .resizable()
                    .frame(width: base.width * scale, height: base.height * scale)
                    .scaleEffect(live.scale)
                    .opacity(layer.opacity)
                    .rotationEffect(.degrees(Double(live.rotation)))
                    .position(x: size / 2.0 + live.offset.x * scale,
                              y: size / 2.0 + live.offset.y * scale)
            }
        }
        .frame(width: size, height: size)
        if editor.maskToCircles {
            content.clipShape(Circle())
        } else {
            content.clipped()
        }
    }

    @ViewBuilder
    private func guideLines(scale: CGFloat, contentW: CGFloat, contentH: CGFloat) -> some View {
        if editor.sliceMode == .posterSlice && editor.stretchImage {
            ForEach(1..<3, id: \.self) { col in
                Rectangle()
                    .fill(Color.white.opacity(0.12))
                    .frame(width: 1, height: contentH)
                    .position(x: CGFloat(col) * colW * scale, y: contentH / 2.0)
                    .allowsHitTesting(false)
            }
            ForEach(1..<4, id: \.self) { row in
                Rectangle()
                    .fill(Color.white.opacity(0.12))
                    .frame(width: contentW, height: 1)
                    .position(x: contentW / 2.0, y: CGFloat(row) * rowH * scale)
                    .allowsHitTesting(false)
            }
        }
        if let guideX = editor.snapGuideX {
            Rectangle()
                .fill(Color.yellow.opacity(0.95))
                .frame(width: 1.2, height: contentH)
                .position(x: guideX * scale, y: contentH / 2.0)
                .allowsHitTesting(false)
        }
        if let guideY = editor.snapGuideY {
            Rectangle()
                .fill(Color.yellow.opacity(0.95))
                .frame(width: contentW, height: 1.2)
                .position(x: contentW / 2.0, y: guideY * scale)
                .allowsHitTesting(false)
        }
    }

    @ViewBuilder
    private func selectedTransformOverlay(scale: CGFloat) -> some View {
        if let layer = editor.selectedLayer {
            if editor.sliceMode == .posterSlice {
                let geometry = overlayGeometry(for: layer, scale: scale)
                LayerTransformOverlay(editor: editor,
                                      center: geometry.center,
                                      size: geometry.size,
                                      rotation: geometry.rotation,
                                      previewScale: scale)
            } else if let digit = editor.selectedLayerDigit,
                      let button = PasscodeEditorLayout.buttons.first(where: { $0.digit == digit }) {
                let geometry = circleOverlayGeometry(for: layer, button: button, scale: scale)
                LayerTransformOverlay(editor: editor,
                                      center: geometry.center,
                                      size: geometry.size,
                                      rotation: geometry.rotation,
                                      previewScale: scale)
            }
        }
    }

    private func circleOverlayGeometry(for layer: PasscodeEditorLayer, button: PasscodeEditorKey, scale: CGFloat) -> (center: CGPoint, size: CGSize, rotation: CGFloat) {
        let tileSize = PasscodeLayerRenderer.keyTileSize
        let live = liveTransform.values(for: layer)
        let base = PasscodeLayerRenderer.baseSize(for: layer.image, in: tileSize, stretch: editor.stretchImage)
        let tileOriginX = (CGFloat(button.col) * colW + colW / 2.0 - tileSize.width / 2.0) * scale
        let tileOriginY = (CGFloat(button.row) * rowH + rowH / 2.0 - tileSize.height / 2.0) * scale
        let center = CGPoint(x: tileOriginX + (tileSize.width / 2.0 + live.offset.x) * scale,
                             y: tileOriginY + (tileSize.height / 2.0 + live.offset.y) * scale)
        let size = CGSize(width: max(20, base.width * live.scale * scale),
                          height: max(20, base.height * live.scale * scale))
        return (center, size, live.rotation)
    }

    private func canvasTapGesture(scale: CGFloat) -> some Gesture {
        DragGesture(minimumDistance: 0, coordinateSpace: .named("passcodePreviewCanvas"))
            .onEnded { value in
                let distance = hypot(value.translation.width, value.translation.height)
                guard distance < 6 else { return }
                selectLayer(at: value.location, scale: scale)
            }
    }

    private func selectLayer(at location: CGPoint, scale: CGFloat) {
        let gridPoint = CGPoint(x: location.x / max(0.01, scale), y: location.y / max(0.01, scale))
        if editor.sliceMode == .posterSlice {
            editor.selectTopLayer(atGridPoint: gridPoint)
            return
        }
        for button in PasscodeEditorLayout.buttons {
            let centerX = CGFloat(button.col) * colW + colW / 2.0
            let centerY = CGFloat(button.row) * rowH + rowH / 2.0
            let half = tile / 2.0
            if abs(gridPoint.x - centerX) <= half && abs(gridPoint.y - centerY) <= half {
                let tilePoint = CGPoint(x: gridPoint.x - (centerX - half),
                                        y: gridPoint.y - (centerY - half))
                if editor.selectTopLayer(inCircle: button.digit, atTilePoint: tilePoint) {
                    editorHaptic()
                }
                break
            }
        }
    }

    private func overlayGeometry(for layer: PasscodeEditorLayer, scale: CGFloat) -> (center: CGPoint, size: CGSize, rotation: CGFloat) {
        let canvas = PasscodeLayerRenderer.gridSize
        let live = liveTransform.values(for: layer)
        let base = PasscodeLayerRenderer.baseSize(for: layer.image, in: canvas, stretch: editor.stretchImage)
        let center = CGPoint(x: (canvas.width / 2.0 + live.offset.x) * scale,
                             y: (canvas.height / 2.0 + live.offset.y) * scale)
        let size = CGSize(width: max(20, base.width * live.scale * scale),
                          height: max(20, base.height * live.scale * scale))
        return (center, size, live.rotation)
    }
}

private struct LayerTransformOverlay: View {
    @ObservedObject var editor: PasscodeThemeEditorModel
    let center: CGPoint
    let size: CGSize
    let rotation: CGFloat
    let previewScale: CGFloat

    private let blue = Color(red: 0.16, green: 0.58, blue: 1.0)

    @State private var gestureActive = false
    @State private var startOffset = CGPoint.zero
    @State private var startScale: CGFloat = 1.0
    @State private var startRotation: CGFloat = 0.0
    @State private var startDistance: CGFloat = 1.0
    @State private var startAngle: CGFloat = 0.0
    @State private var finishWork: DispatchWorkItem?

    private func captureStart() {
        guard let layer = editor.selectedLayer else { return }
        startOffset = layer.offset
        startScale = layer.scale
        startRotation = layer.rotation
    }

    private func beginIfNeeded() {
        if !gestureActive {
            gestureActive = true
            editor.beginTransformGesture()
            captureStart()
        }
        scheduleFinish()
    }

    private func scheduleFinish() {
        finishWork?.cancel()
        let work = DispatchWorkItem {
            if gestureActive {
                gestureActive = false
                editor.endTransformGesture()
            }
        }
        finishWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.18, execute: work)
    }

    private var moveGesture: some Gesture {
        DragGesture(minimumDistance: 1, coordinateSpace: .named("passcodePreviewCanvas"))
            .onChanged { value in
                beginIfNeeded()
                let delta = CGPoint(x: value.translation.width / max(0.01, previewScale),
                                    y: value.translation.height / max(0.01, previewScale))
                editor.setSelectedOffset(CGPoint(x: startOffset.x + delta.x, y: startOffset.y + delta.y))
            }
            .onEnded { _ in scheduleFinish() }
    }

    private var magnificationGesture: some Gesture {
        MagnificationGesture()
            .onChanged { value in
                beginIfNeeded()
                editor.setSelectedScale(startScale * value)
            }
            .onEnded { _ in scheduleFinish() }
    }

    private var rotationGesture: some Gesture {
        RotationGesture()
            .onChanged { value in
                beginIfNeeded()
                editor.setSelectedRotation(startRotation + value.degrees)
            }
            .onEnded { _ in scheduleFinish() }
    }

    private var handleScaleGesture: some Gesture {
        DragGesture(minimumDistance: 0, coordinateSpace: .named("passcodePreviewCanvas"))
            .onChanged { value in
                let first = !gestureActive
                beginIfNeeded()
                if first {
                    startDistance = max(1.0, hypot(value.startLocation.x - center.x, value.startLocation.y - center.y))
                }
                let distance = max(1.0, hypot(value.location.x - center.x, value.location.y - center.y))
                editor.setSelectedScale(startScale * (distance / max(1.0, startDistance)))
            }
            .onEnded { _ in scheduleFinish() }
    }

    private var handleRotateGesture: some Gesture {
        DragGesture(minimumDistance: 0, coordinateSpace: .named("passcodePreviewCanvas"))
            .onChanged { value in
                let first = !gestureActive
                beginIfNeeded()
                if first {
                    startAngle = atan2(value.startLocation.y - center.y, value.startLocation.x - center.x)
                }
                let angle = atan2(value.location.y - center.y, value.location.x - center.x)
                editor.setSelectedRotation(startRotation + (angle - startAngle) * 180.0 / .pi)
            }
            .onEnded { _ in scheduleFinish() }
    }

    private var ruleOfThirdsGrid: some View {
        Path { path in
            for index in 1..<3 {
                let x = size.width * CGFloat(index) / 3.0
                let y = size.height * CGFloat(index) / 3.0
                path.move(to: CGPoint(x: x, y: 0))
                path.addLine(to: CGPoint(x: x, y: size.height))
                path.move(to: CGPoint(x: 0, y: y))
                path.addLine(to: CGPoint(x: size.width, y: y))
            }
        }
        .stroke(Color.white.opacity(0.24), lineWidth: 0.5)
        .allowsHitTesting(false)
    }

    private func sideHandle(horizontal: Bool) -> some View {
        let longSide = min(20.0, max(12.0, (horizontal ? size.width : size.height) * 0.24))
        return RoundedRectangle(cornerRadius: horizontal ? 2.5 : 3.0, style: .continuous)
            .fill(Color.white)
            .frame(width: horizontal ? longSide : 5.0, height: horizontal ? 5.0 : longSide)
            .overlay(
                RoundedRectangle(cornerRadius: horizontal ? 2.5 : 3.0, style: .continuous)
                    .stroke(blue.opacity(0.35), lineWidth: 0.8)
            )
            .allowsHitTesting(false)
    }

    private var rotateHandle: some View {
        ZStack {
            Circle().fill(Color.white)
            Circle().stroke(blue, lineWidth: 1.6)
            Image(systemName: "arrow.triangle.2.circlepath")
                .font(.system(size: 8.5, weight: .bold))
                .foregroundStyle(blue)
        }
        .frame(width: 20, height: 20)
    }

    private var scaleHandle: some View {
        ZStack {
            Circle().fill(blue)
            Circle().stroke(Color.white, lineWidth: 1.4)
            Image(systemName: "arrow.up.left.and.arrow.down.right")
                .font(.system(size: 8, weight: .heavy))
                .foregroundStyle(Color.white)
        }
        .frame(width: 20, height: 20)
    }

    var body: some View {
        ZStack {
            Rectangle()
                .fill(Color.clear)
                .contentShape(Rectangle())
                .highPriorityGesture(moveGesture)

            Rectangle()
                .stroke(blue, lineWidth: 2.0)
                .allowsHitTesting(false)

            ruleOfThirdsGrid

            // Перекрестие в центре самого слоя: показывает центр картинки при перетаскивании.
            CenterMarker(color: blue, length: 16, lineWidth: 1.5)
                .position(x: size.width / 2.0, y: size.height / 2.0)
                .allowsHitTesting(false)

            sideHandle(horizontal: true)
                .position(x: size.width / 2.0, y: 0)
            sideHandle(horizontal: true)
                .position(x: size.width / 2.0, y: size.height)
            sideHandle(horizontal: false)
                .position(x: 0, y: size.height / 2.0)
            sideHandle(horizontal: false)
                .position(x: size.width, y: size.height / 2.0)

            rotateHandle
                .position(x: size.width, y: 0)
                .highPriorityGesture(handleRotateGesture)
            scaleHandle
                .position(x: size.width, y: size.height)
                .highPriorityGesture(handleScaleGesture)
        }
        .frame(width: size.width, height: size.height)
        .rotationEffect(.degrees(Double(rotation)))
        .position(center)
        .simultaneousGesture(magnificationGesture)
        .simultaneousGesture(rotationGesture)
        .simultaneousGesture(TapGesture(count: 2).onEnded {
            editorHaptic()
            editor.resetSelectedCrop()
        })
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(L("Рамка выбранного слоя", "Selected layer frame"))
    }
}
