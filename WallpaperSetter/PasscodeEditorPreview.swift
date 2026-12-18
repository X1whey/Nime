import SwiftUI
import UIKit

struct PasscodeEditorPreviewView: View {
    @ObservedObject var editor: PasscodeThemeEditorModel
    var onAddImage: (String) -> Void = { _ in }

    private let gridW: CGFloat = 915
    private let gridH: CGFloat = 1148
    private let colW: CGFloat = 305
    private let rowH: CGFloat = 287

    @State private var pressedDigit: String? = nil
    @State private var recoilDipDigit: String? = nil
    @State private var recoilDipTask: Task<Void, Never>? = nil
    @State private var makeCirclesEnabled: Bool = true

    private func keyPressPhysics(digit: String) -> (scaleX: CGFloat, scaleY: CGFloat, opacity: CGFloat, isPressed: Bool) {
        guard makeCirclesEnabled else { return (1.0, 1.0, 1.0, false) }
        guard pressedDigit == digit else {
            return (1.0, 1.0, (recoilDipDigit == digit) ? 0.70 : 1.0, false)
        }
        let t = recoilDipDigit == digit ? 0.70 : 1.0
        return (0.94, 0.94, t, true)
    }

    var body: some View {
        GeometryReader { proxy in
            let scale = min(proxy.size.width / gridW, proxy.size.height / gridH)
            let contentW = gridW * scale
            let contentH = gridH * scale
            ZStack {
                RoundedRectangle(cornerRadius: 24, style: .continuous)
                    .fill(Color(red: 0.06, green: 0.07, blue: 0.10))
                LinearGradient(colors: [Color.white.opacity(0.06), Color.clear, Color.black.opacity(0.35)],
                               startPoint: .topLeading, endPoint: .bottomTrailing)
                    .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))

                ZStack {
                    if editor.sliceMode == .posterSlice, let poster = editor.posterPreview {
                        Image(uiImage: poster)
                            .resizable()
                            .frame(width: gridW * scale, height: gridH * scale)
                            .position(x: gridW * scale / 2.0, y: gridH * scale / 2.0)
                    }

                    ForEach(PasscodeEditorLayout.buttons, id: \.digit) { button in
                        keyView(button: button, scale: scale)
                    }

                    if let layer = editor.selectedLayer {
                        let geometry = overlayGeometry(for: layer, scale: scale)
                        LayerTransformOverlay(editor: editor,
                                              center: geometry.center,
                                              size: geometry.size,
                                              previewScale: scale)
                    }
                }
                .frame(width: contentW, height: contentH)
                .coordinateSpace(name: "passcodePreviewCanvas")
                .clipped()
            }
            .frame(width: contentW, height: contentH)
            .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 24, style: .continuous).stroke(Color.white.opacity(0.12), lineWidth: 1))
            .position(x: proxy.size.width / 2.0, y: proxy.size.height / 2.0)
        }
        .aspectRatio(gridW / gridH, contentMode: .fit)
        .frame(maxWidth: 300)
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(L("Предпросмотр клавиатуры код-пароля", "Passcode keypad preview"))
        .accessibilityIdentifier("passcode-editor-preview")
    }

    @ViewBuilder
    private func keyView(button: PasscodeEditorKey, scale: CGFloat) -> some View {
        // When makeCirclesEnabled is false, show square keys
        let isCircles = editor.sliceMode == .individualKeys && makeCirclesEnabled
        let physics = keyPressPhysics(digit: button.digit)
        let center = CGPoint(x: (CGFloat(button.col) * colW + colW / 2.0) * scale,
                             y: (CGFloat(button.row) * rowH + rowH / 2.0) * scale)
        let diameter = isCircles ? (222.0 * scale) : (colW * scale + rowH * scale)
        let isCircles = editor.sliceMode == .individualKeys
        let keyImage: UIImage? = {
            if isCircles { return editor.customKeys[button.digit] }
            if editor.posterPreview == nil { return editor.slicedKeys[button.digit] }
            return nil
        }()
        ZStack {
            if makeCirclesEnabled && (editor.maskToCircles || isCircles) {
                Circle()
                    .fill(Color.white.opacity(isCircles ? 0.10 : 0.18))
                    .frame(width: diameter, height: diameter)
                Circle()
                    .stroke(Color.white.opacity(0.28), lineWidth: 1)
                    .frame(width: diameter, height: diameter)
            } else {
                Rectangle()
                    .fill(Color.clear)
            }

            if let keyImage {
                if editor.maskToCircles || isCircles {
                    Image(uiImage: keyImage)
                        .resizable()
                        .aspectRatio(contentMode: .fill)
                        .frame(width: diameter, height: diameter)
                        .clipShape(Circle())
                } else {
                    Image(uiImage: keyImage)
                        .resizable()
                        .frame(width: isCircles ? diameter : colW * scale, height: isCircles ? diameter : rowH * scale)
                }
                Circle()
                    .stroke(Color.white.opacity(0.24), lineWidth: 0.8)
                    .frame(width: diameter, height: diameter)
            } else if isCircles {
                Button {
                    editorHaptic()
                    onAddImage(button.digit)
                } label: {
                    Image(systemName: "plus")
                        .font(.system(size: 24 * scale, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.75))
                        .frame(width: diameter, height: diameter)
                        .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(L("Добавить картинку на кружок \(button.digit)", "Add image to circle \(button.digit)"))
            } else if editor.posterPreview == nil {
                VStack(spacing: 0) {
                    Text(button.digit)
                        .font(.system(size: 24 * scale, weight: .light))
                        .foregroundStyle(.white.opacity(0.92))
                    if !button.letters.isEmpty {
                        Text(button.letters)
                            .font(.system(size: 8 * scale, weight: .semibold))
                            .kerning(0.8 * scale)
                            .foregroundStyle(.white.opacity(0.8))
                    }
                }
            }
        }
        .scaleEffect(x: physics.scaleX, y: physics.scaleY)
        .opacity(physics.opacity)
        .frame(width: colW * scale, height: rowH * scale)
        .contentShape(Rectangle())
        .onTapGesture {
            guard isCircles else {
                if editor.sliceMode == .posterSlice, let last = editor.imageLayers.last {
                    editorHaptic()
                    editor.selectLayer(id: last.id, digit: nil)
                }
                return
            }
            pressedDigit = button.digit
            recoilDipTask?.cancel()
            recoilDipTask = Task { @MainActor in
                try? await Task.sleep(nanoseconds: 130_000_000)
                if !Task.isCancelled && recoilDipDigit == button.digit {
                    recoilDipDigit = nil
                    pressedDigit = nil
                }
            }
            if let layers = editor.circleLayers[button.digit], let top = layers.last {
                editorHaptic()
                editor.selectLayer(id: top.id, digit: button.digit)
            }
        }
        .position(center)
    }

    private func overlayGeometry(for layer: PasscodeEditorLayer, scale: CGFloat) -> (center: CGPoint, size: CGSize) {
        let imageSize = layer.image.size
        if editor.sliceMode == .individualKeys, let digit = editor.selectedLayerDigit,
           let button = PasscodeEditorLayout.buttons.first(where: { $0.digit == digit }) {
            let keyCenter = CGPoint(x: (CGFloat(button.col) * colW + colW / 2.0) * scale,
                                    y: (CGFloat(button.row) * rowH + rowH / 2.0) * scale)
            let tile = PasscodeLayerRenderer.keyTileSize
            let base: CGSize
            if editor.stretchImage {
                base = tile
            } else if imageSize.width > 0, imageSize.height > 0 {
                let factor = max(tile.width / imageSize.width, tile.height / imageSize.height)
                base = CGSize(width: imageSize.width * factor, height: imageSize.height * factor)
            } else {
                base = tile
            }
            let center = CGPoint(x: keyCenter.x + layer.offset.x * scale, y: keyCenter.y + layer.offset.y * scale)
            let size = CGSize(width: max(20, base.width * layer.scale * scale),
                              height: max(20, base.height * layer.scale * scale))
            return (center, size)
        }
        let canvas = PasscodeLayerRenderer.gridSize
        let base: CGSize
        if editor.stretchImage {
            base = canvas
        } else if imageSize.width > 0, imageSize.height > 0 {
            let factor = max(canvas.width / imageSize.width, canvas.height / imageSize.height)
            base = CGSize(width: imageSize.width * factor, height: imageSize.height * factor)
        } else {
            base = canvas
        }
        let center = CGPoint(x: (canvas.width / 2.0 + layer.offset.x) * scale,
                             y: (canvas.height / 2.0 + layer.offset.y) * scale)
        let size = CGSize(width: max(20, base.width * layer.scale * scale),
                          height: max(20, base.height * layer.scale * scale))
        return (center, size)
    }
}

private struct LayerTransformOverlay: View {
    @ObservedObject var editor: PasscodeThemeEditorModel
    let center: CGPoint
    let size: CGSize
    let previewScale: CGFloat

    @State private var gestureActive = false
    @State private var startOffset = CGPoint.zero
    @State private var startScale: CGFloat = 1.0
    @State private var startRotation: CGFloat = 0.0
    @State private var startDistance: CGFloat = 1.0
    @State private var startAngle: CGFloat = 0.0

    private var moveGesture: some Gesture {
        DragGesture(minimumDistance: 1, coordinateSpace: .named("passcodePreviewCanvas"))
            .onChanged { value in
                if !gestureActive {
                    gestureActive = true
                    editor.beginTransformGesture()
                    captureStart()
                }
                let delta = CGPoint(x: value.translation.width / max(0.01, previewScale),
                                    y: value.translation.height / max(0.01, previewScale))
                editor.setSelectedOffset(CGPoint(x: startOffset.x + delta.x, y: startOffset.y + delta.y))
            }
            .onEnded { _ in gestureActive = false }
    }

    private var scaleGesture: some Gesture {
        DragGesture(minimumDistance: 0, coordinateSpace: .named("passcodePreviewCanvas"))
            .onChanged { value in
                if !gestureActive {
                    gestureActive = true
                    editor.beginTransformGesture()
                    captureStart()
                    startDistance = max(1.0, hypot(value.startLocation.x - center.x, value.startLocation.y - center.y))
                }
                let distance = max(1.0, hypot(value.location.x - center.x, value.location.y - center.y))
                editor.setSelectedScale(startScale * (distance / startDistance))
            }
            .onEnded { _ in gestureActive = false }
    }

    private var rotateGesture: some Gesture {
        DragGesture(minimumDistance: 0, coordinateSpace: .named("passcodePreviewCanvas"))
            .onChanged { value in
                if !gestureActive {
                    gestureActive = true
                    editor.beginTransformGesture()
                    captureStart()
                    startAngle = atan2(value.startLocation.y - center.y, value.startLocation.x - center.x)
                }
                let angle = atan2(value.location.y - center.y, value.location.x - center.x)
                editor.setSelectedRotation(startRotation + (angle - startAngle) * 180.0 / .pi)
            }
            .onEnded { _ in gestureActive = false }
    }

    private func captureStart() {
        guard let layer = editor.selectedLayer else { return }
        startOffset = layer.offset
        startScale = layer.scale
        startRotation = layer.rotation
    }

    @State private var startStretchX: CGFloat = 1.0
    @State private var startStretchY: CGFloat = 1.0

    private var stretchGesture: some Gesture {
        DragGesture(minimumDistance: 0, coordinateSpace: .named("passcodePreviewCanvas"))
            .onChanged { value in
                if !gestureActive {
                    gestureActive = true
                    editor.beginTransformGesture()
                    captureStart()
                    startStretchX = editor.selectedLayer?.stretchX ?? 1.0
                    startStretchY = editor.selectedLayer?.stretchY ?? 1.0
                }
                let dx = value.translation.width / max(0.01, previewScale)
                let dy = value.translation.height / max(0.01, previewScale)
                editor.setSelectedStretchX(startStretchX * (1.0 + dx / 200.0))
                editor.setSelectedStretchY(startStretchY * (1.0 + dy / 200.0))
            }
            .onEnded { _ in gestureActive = false }
    }

    private var snapGuideColor: Color { Color(red: 1.0, green: 0.84, blue: 0.04).opacity(0.85) }

    var body: some View {
        ZStack {
            // Snap guides (center crosshair) while transforming
            if gestureActive {
                Rectangle().fill(snapGuideColor).frame(width: 1.2).ignoresSafeArea().allowsHitTesting(false)
                Rectangle().fill(snapGuideColor).frame(height: 1.2).ignoresSafeArea().allowsHitTesting(false)
            }
            RoundedRectangle(cornerRadius: 7, style: .continuous)
                .fill(Color.clear)
                .contentShape(Rectangle())
                .highPriorityGesture(moveGesture)
            RoundedRectangle(cornerRadius: 7, style: .continuous)
                .stroke(Color(red: 0.20, green: 0.58, blue: 1.0), lineWidth: 2)
                .allowsHitTesting(false)

            Circle()
                .fill(Color.white)
                .overlay(Circle().stroke(Color(red: 0.20, green: 0.58, blue: 1.0), lineWidth: 2))
                .frame(width: 18, height: 18)
                .position(x: size.width, y: size.height)
                .highPriorityGesture(scaleGesture)

            ZStack {
                Circle()
                    .fill(Color.white)
                    .overlay(Circle().stroke(Color(red: 0.20, green: 0.58, blue: 1.0), lineWidth: 2))
                Image(systemName: "arrow.triangle.2.circlepath")
                    .font(.system(size: 10, weight: .bold))
                    .foregroundStyle(Color(red: 0.20, green: 0.58, blue: 1.0))
            }
            .frame(width: 24, height: 24)
            .position(x: size.width, y: 0)
            .highPriorityGesture(rotateGesture)

            // Stretch corner handles (bottom-left / bottom-right)
            HStack(spacing: 0) {
                Spacer()
                ZStack {
                    Circle()
                        .fill(Color.white)
                        .overlay(Circle().stroke(Color(red: 0.20, green: 0.58, blue: 1.0), lineWidth: 2))
                    Image(systemName: "arrow.left.and.right")
                        .font(.system(size: 9, weight: .bold))
                        .foregroundStyle(Color(red: 0.20, green: 0.58, blue: 1.0))
                }
                .frame(width: 20, height: 20)
                .highPriorityGesture(stretchGesture)
                Spacer()
            }
            .offset(y: size.height / 2.0)
        }
        .frame(width: size.width, height: size.height)
        .rotationEffect(.degrees(Double(editor.selectedLayer?.rotation ?? 0)))
        .position(center)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(L("Рамка выбранного слоя", "Selected layer frame"))
    }
}
