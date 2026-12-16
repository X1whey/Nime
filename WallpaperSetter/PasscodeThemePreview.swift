import SwiftUI
import UIKit

/// Lock-screen keypad preview for a loaded .passthm theme.
/// Uses the same 3x4 dialer layout as the system passcode screen.
struct PasscodeThemePreviewView: View {
    let keys: [String: UIImage]

    private let rows: [[String?]] = [
        ["1", "2", "3"],
        ["4", "5", "6"],
        ["7", "8", "9"],
        [nil, "0", nil]
    ]

    var body: some View {
        VStack(spacing: 12) {
            ForEach(rows.indices, id: \.self) { rowIndex in
                HStack(spacing: 20) {
                    ForEach(rows[rowIndex].indices, id: \.self) { columnIndex in
                        if let digit = rows[rowIndex][columnIndex] {
                            keyView(digit)
                        } else {
                            Color.clear.frame(width: 68, height: 68)
                        }
                    }
                }
            }
        }
        .padding(.vertical, 18)
        .frame(maxWidth: .infinity)
        .background(
            RoundedRectangle(cornerRadius: 24, style: .continuous)
                .fill(Color(red: 0.07, green: 0.07, blue: 0.09))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 24, style: .continuous)
                .stroke(Color.white.opacity(0.12), lineWidth: 1)
        )
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(L("Предпросмотр клавиатуры код-пароля", "Passcode keypad preview"))
        .accessibilityIdentifier("passcode-theme-preview")
    }

    @ViewBuilder
    private func keyView(_ digit: String) -> some View {
        ZStack {
            if let image = keys[digit] {
                Circle()
                    .fill(Color.white.opacity(0.08))
                Image(uiImage: image)
                    .resizable()
                    .aspectRatio(contentMode: .fill)
                    .frame(width: 68, height: 68)
                    .clipShape(Circle())
                Circle()
                    .stroke(Color.white.opacity(0.25), lineWidth: 0.8)
            } else {
                Circle()
                    .fill(Color.white.opacity(0.14))
                Circle()
                    .stroke(Color.white.opacity(0.25), lineWidth: 0.8)
                VStack(spacing: 0) {
                    Text(digit)
                        .font(.system(size: 26, weight: .light))
                        .foregroundStyle(.white)
                    if let letters = keypadLetters(for: digit) {
                        Text(letters)
                            .font(.system(size: 8.5, weight: .semibold))
                            .tracking(0.8)
                            .foregroundStyle(.white.opacity(0.85))
                    }
                }
            }
        }
        .frame(width: 68, height: 68)
    }

    private func keypadLetters(for digit: String) -> String? {
        let letters = PasscodeThemeInstaller.passcodeKeyLetters(for: Int(digit) ?? 0)
        return letters.isEmpty ? nil : letters
    }
}
