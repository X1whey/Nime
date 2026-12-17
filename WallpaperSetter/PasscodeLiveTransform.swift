import SwiftUI
import CoreGraphics

/// Lightweight transform state shared only by the joystick and the preview.
/// The large editor screen does not observe it, so dragging never rebuilds cards and lists.
final class PasscodeLiveTransformState: ObservableObject {
    @Published var isActive = false
    @Published var layerID: UUID?
    @Published var offset: CGPoint = .zero
    @Published var scale: CGFloat = 1.0
    @Published var rotation: CGFloat = 0.0

    func begin(layer: PasscodeEditorLayer) {
        layerID = layer.id
        offset = layer.offset
        scale = layer.scale
        rotation = layer.rotation
        isActive = true
    }

    func update(offset: CGPoint? = nil, scale: CGFloat? = nil, rotation: CGFloat? = nil) {
        if let offset { self.offset = offset }
        if let scale { self.scale = max(0.2, min(8.0, scale)) }
        if let rotation { self.rotation = rotation }
    }

    func end() {
        isActive = false
        layerID = nil
    }

    func values(for layer: PasscodeEditorLayer) -> (offset: CGPoint, scale: CGFloat, rotation: CGFloat) {
        guard isActive, layerID == layer.id else {
            return (layer.offset, layer.scale, layer.rotation)
        }
        return (offset, scale, rotation)
    }
}
