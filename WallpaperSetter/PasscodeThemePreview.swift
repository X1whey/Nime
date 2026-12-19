import SwiftUI
import UIKit

struct PasscodeThemePreviewView: View {
    let keys: [String: UIImage]
    var normalized: PasscodeNormalizedTheme? = nil

    private var resolved: PasscodeNormalizedTheme {
        normalized ?? PasscodeThemeNormalizer.normalize(keys: keys)
    }

    var body: some View {
        GeometryReader { proxy in
            let gridW = PasscodeThemeNormalizer.gridSize.width
            let gridH = PasscodeThemeNormalizer.gridSize.height
            let scale = min(proxy.size.width / gridW, proxy.size.height / gridH)
            let contentW = gridW * scale
            let contentH = gridH * scale

            ZStack {
                RoundedRectangle(cornerRadius: 24, style: .continuous)
                    .fill(Color(red: 0.07, green: 0.07, blue: 0.09))

                if resolved.sliceMode == .posterSlice {
                    // Render strictly from the 10 TelephonyUI 305x287 / 915x287 tiles
                    // so preview == exact applied Lock Screen output.
                    ZStack(alignment: .topLeading) {
                        ForEach(PasscodeEditorLayout.buttons, id: \.digit) { btn in
                            if let tile = resolved.keys[btn.digit] {
                                let isZero = btn.digit == "0"
                                let tileW = (isZero ? gridW : PasscodeThemeNormalizer.colWidth) * scale
                                let tileH = PasscodeThemeNormalizer.rowHeight * scale
                                let x = (isZero ? 0 : CGFloat(btn.col) * PasscodeThemeNormalizer.colWidth) * scale
                                let y = CGFloat(btn.row) * PasscodeThemeNormalizer.rowHeight * scale
                                Image(uiImage: tile)
                                    .resizable()
                                    .frame(width: tileW, height: tileH)
                                    .offset(x: x, y: y)
                            }
                        }
                    }
                    .frame(width: contentW, height: contentH, alignment: .topLeading)
                    .clipped()
                } else {
                    ZStack(alignment: .topLeading) {
                        ForEach(PasscodeEditorLayout.buttons, id: \.digit) { btn in
                            let cx = (CGFloat(btn.col) * PasscodeThemeNormalizer.colWidth + PasscodeThemeNormalizer.colWidth / 2.0) * scale
                            let cy = (CGFloat(btn.row) * PasscodeThemeNormalizer.rowHeight + PasscodeThemeNormalizer.rowHeight / 2.0) * scale
                            let d = PasscodeThemeNormalizer.circleDiameter * scale
                            if let image = resolved.keys[btn.digit] {
                                Image(uiImage: image)
                                    .resizable()
                                    .aspectRatio(contentMode: .fill)
                                    .frame(width: d, height: d)
                                    .clipShape(Circle())
                                    .overlay(Circle().stroke(Color.white.opacity(0.25), lineWidth: 0.8))
                                    .position(x: cx, y: cy)
                            }
                        }
                    }
                    .frame(width: contentW, height: contentH, alignment: .topLeading)
                }
            }
            .frame(width: contentW, height: contentH)
            .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 24, style: .continuous).stroke(Color.white.opacity(0.12), lineWidth: 1))
            .position(x: proxy.size.width / 2.0, y: proxy.size.height / 2.0)
        }
        .aspectRatio(915.0 / 1148.0, contentMode: .fit)
        .frame(maxWidth: 300)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(L("Предпросмотр клавиатуры код-пароля", "Passcode keypad preview"))
        .accessibilityIdentifier("passcode-theme-preview")
    }
}