import SwiftUI
import UIKit

/// Trackpad-like control surface for the selected layer. All transform work stays local here,
/// so the rest of the editor does not re-render a heavy composite on every finger move.
struct PasscodeLayerJoystickPad: View {
    @ObservedObject var editor: PasscodeThemeEditorModel
    @ObservedObject var liveTransform: PasscodeLiveTransformState
    let accentColor: Color
    var haptic: () -> Void

    @State private var gestureActive = false
    @State private var startOffset = CGPoint.zero
    @State private var startScale: CGFloat = 1.0
    @State private var startRotation: CGFloat = 0.0
    @State private var finishWork: DispatchWorkItem?
    @State private var isTouching = false
    @State private var multiTouchActive = false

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
            if let layer = editor.selectedLayer {
                liveTransform.begin(layer: layer)
            }
        }
        scheduleFinish()
    }

    private func finishGesture() {
        guard gestureActive else { return }
        gestureActive = false
        multiTouchActive = false
        let finalOffset = liveTransform.offset
        let finalScale = liveTransform.scale
        let finalRotation = liveTransform.rotation
        editor.setSelectedOffset(finalOffset, snap: true)
        editor.setSelectedScale(finalScale)
        editor.setSelectedRotation(finalRotation)
        editor.endTransformGesture()
        liveTransform.end()
    }

    private func scheduleFinish() {
        finishWork?.cancel()
        let work = DispatchWorkItem {
            if gestureActive {
                finishGesture()
            }
        }
        finishWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.18, execute: work)
    }

    private var moveGesture: some Gesture {
        DragGesture(minimumDistance: 1)
            .onChanged { value in
                beginIfNeeded()
                guard !multiTouchActive else { return }
                // Map the pad travel to the layer at a comfortable speed.
                let speed: CGFloat = 1.15
                liveTransform.update(offset: CGPoint(
                    x: startOffset.x + value.translation.width * speed,
                    y: startOffset.y + value.translation.height * speed
                ))
            }
            .onEnded { _ in scheduleFinish() }
    }

    private var magnificationGesture: some Gesture {
        MagnificationGesture()
            .onChanged { value in
                beginIfNeeded()
                multiTouchActive = true
                liveTransform.update(scale: startScale * value)
            }
            .onEnded { _ in scheduleFinish() }
    }

    private var rotationGesture: some Gesture {
        RotationGesture()
            .onChanged { value in
                beginIfNeeded()
                multiTouchActive = true
                liveTransform.update(rotation: startRotation + value.degrees)
            }
            .onEnded { _ in scheduleFinish() }
    }

    private var resetGesture: some Gesture {
        TapGesture(count: 2)
            .onEnded {
                haptic()
                editor.resetSelectedCrop()
            }
    }

    private var pressGesture: some Gesture {
        DragGesture(minimumDistance: 0)
            .onChanged { _ in
                if !isTouching {
                    isTouching = true
                    haptic()
                }
            }
            .onEnded { _ in isTouching = false }
    }

    var body: some View {
        GeometryReader { geo in
            let width = max(1, geo.size.width)
            let height = max(1, geo.size.height)
            ZStack {
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .fill(Color(red: 0.055, green: 0.06, blue: 0.08))

                if let layer = editor.selectedLayer {
                    let live = liveTransform.values(for: layer)
                    Image(uiImage: layer.image)
                        .resizable()
                        .scaledToFill()
                        .frame(width: width, height: height)
                        .scaleEffect(1.0 + (live.scale - 1.0) * 0.09)
                        .rotationEffect(.degrees(live.rotation * 0.14))
                        .offset(x: live.offset.x * 0.075, y: live.offset.y * 0.075)
                        .opacity(0.42)
                        .clipped()
                }

                LinearGradient(
                    colors: [Color.black.opacity(0.55), Color.black.opacity(0.12), Color.black.opacity(0.62)],
                    startPoint: .top,
                    endPoint: .bottom
                )

                // Subtle control grid and centre crosshair.
                Path { path in
                    let midX = width / 2.0
                    let midY = height / 2.0
                    path.move(to: CGPoint(x: 0, y: midY))
                    path.addLine(to: CGPoint(x: width, y: midY))
                    path.move(to: CGPoint(x: midX, y: 0))
                    path.addLine(to: CGPoint(x: midX, y: height))
                }
                .stroke(Color.white.opacity(0.16), style: StrokeStyle(lineWidth: 0.7, dash: [4, 5]))

                Circle()
                    .strokeBorder(Color.white.opacity(isTouching ? 0.55 : 0.30), lineWidth: 1.2)
                    .frame(width: 26, height: 26)

                VStack(spacing: 0) {
                    HStack(alignment: .top, spacing: 8) {
                        Text(L("ДЖОЙСТИК", "JOYSTICK"))
                            .nimeFont(size: 9, weight: .heavy, design: .rounded)
                            .foregroundStyle(Color.white.opacity(0.72))
                            .padding(.horizontal, 8)
                            .padding(.vertical, 5)
                            .adaptiveInteractiveGlass(in: Capsule())
                        Spacer(minLength: 4)
                        if let layer = editor.selectedLayer {
                            let live = liveTransform.values(for: layer)
                            Text("X: \(Int(live.offset.x.rounded()))  Y: \(Int(live.offset.y.rounded()))")
                                .nimeFont(size: 10, weight: .bold, design: .monospaced)
                                .foregroundStyle(.white)
                                .padding(.horizontal, 9)
                                .padding(.vertical, 5)
                                .background(Color.black.opacity(0.38), in: Capsule())
                            Text("\(String(format: "%.2fx", live.scale))  \(Int(live.rotation.rounded()))°")
                                .nimeFont(size: 10, weight: .bold, design: .monospaced)
                                .foregroundStyle(.white)
                                .padding(.horizontal, 9)
                                .padding(.vertical, 5)
                                .background(Color.black.opacity(0.38), in: Capsule())
                        }
                    }
                    Spacer()
                    HStack(spacing: 6) {
                        Image(systemName: "hand.draw.fill")
                            .font(.system(size: 10, weight: .semibold))
                        Text(L("тяни · щипок · поворот · 2× сброс", "drag · pinch · rotate · 2× reset"))
                            .nimeFont(size: 10, weight: .semibold, design: .rounded)
                        Spacer(minLength: 0)
                    }
                    .foregroundStyle(Color.white.opacity(0.85))
                    .padding(.horizontal, 10)
                    .padding(.vertical, 7)
                    .background(Color.black.opacity(0.36), in: Capsule())
                    .padding(.horizontal, 8)
                    .padding(.bottom, 8)
                }
                .padding(.top, 8)
            }
            .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .strokeBorder(accentColor.opacity(gestureActive ? 0.95 : 0.55), lineWidth: gestureActive ? 1.8 : 1.2)
            }
            .contentShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
            .simultaneousGesture(moveGesture)
            .simultaneousGesture(magnificationGesture)
            .simultaneousGesture(rotationGesture)
            .simultaneousGesture(resetGesture)
            .simultaneousGesture(pressGesture)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(L("Джойстик выбранного слоя", "Selected layer joystick"))
            .accessibilityHint(L("Тяните, чтобы двигать. Щипок для масштаба. Два пальца для поворота. Двойной тап для сброса.", "Drag to move. Pinch to zoom. Two fingers to rotate. Double tap to reset."))
        }
        .frame(height: 178)
    }
}
