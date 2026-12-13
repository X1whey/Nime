import SwiftUI

/// Metal post-effect for the active glass lens. On pre-iOS 26 systems this is a no-op;
/// the tab bar's spring-animated material indicator remains available.
struct LiquidLensShader: ViewModifier {
    let size: CGSize
    let velocity: CGFloat
    let colorScheme: ColorScheme

    @ViewBuilder
    func body(content: Content) -> some View {
        if #available(iOS 26.0, *) {
            let width = max(Float(size.width), 1)
            let height = max(Float(size.height), 1)
            let shader = ShaderLibrary.default.liquidLens(
                .float(width),
                .float(height),
                .float(width * 0.5),
                .float(height * 0.5),
                .float(max(width, height) * 0.65),
                .float(Float(velocity)),
                .float(colorScheme == .dark ? 1.0 : 0.0)
            )
            content.layerEffect(
                shader,
                maxSampleOffset: CGSize(width: 8, height: 8)
            )
        } else {
            content
        }
    }
}
