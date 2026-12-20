import SwiftUI
import UIKit
import Foundation

/// Changes the lock screen background color via LockScreenColorConfigurations.plist.
/// Only the plist is touched. A byte backup is kept for rollback.
struct LockScreenColorStore {
    static let defaultPath = "/var/mobile/Library/Preferences/com.apple.lockscreen.LockScreenColorConfigurations.plist"
    static let tweakID = "lockscreen-color"
    static let itemID = "color"

    let plistPath: String
    let backupStore: TweakBackupStore

    init(plistPath: String = LockScreenColorStore.defaultPath, backupStore: TweakBackupStore = TweakBackupStore()) {
        self.plistPath = plistPath
        self.backupStore = backupStore
    }

    func currentColor() -> (red: Double, green: Double, blue: Double)? {
        guard let data = try? Data(contentsOf: URL(fileURLWithPath: plistPath)),
              let dict = try? PropertyListSerialization.propertyList(from: data, options: [], format: nil) as? [String: Any] else { return nil }
        if let color = dict["BackgroundColor"] as? [String: Any] {
            let r = color["Red"] as? Double ?? 0
            let g = color["Green"] as? Double ?? 0
            let b = color["Blue"] as? Double ?? 0
            return (r, g, b)
        }
        return nil
    }

    func apply(red: Double, green: Double, blue: Double) throws {
        let url = URL(fileURLWithPath: plistPath)
        let previous = try? Data(contentsOf: url)
        do {
            try backupStore.captureIfNeeded(tweakID: Self.tweakID, itemID: Self.itemID, targetPath: plistPath, original: previous)
        } catch {
            throw LockScreenColorError.backupFailed(error.localizedDescription)
        }
        var dict: [String: Any] = [:]
        if let previous {
            if let parsed = try? PropertyListSerialization.propertyList(from: previous, options: [], format: nil) as? [String: Any] {
                dict = parsed
            }
        }
        dict["BackgroundColor"] = ["Red": red, "Green": green, "Blue": blue]
        let data: Data
        do {
            data = try PropertyListSerialization.data(fromPropertyList: dict, format: .binary, options: 0)
        } catch {
            throw LockScreenColorError.writeFailed(error.localizedDescription)
        }
        do {
            try data.write(to: url, options: .atomic)
        } catch {
            if let previous { try? previous.write(to: url, options: .atomic) }
            throw LockScreenColorError.writeFailed(error.localizedDescription)
        }
    }

    func reset() throws {
        if backupStore.hasBackup(tweakID: Self.tweakID, itemID: Self.itemID) {
            do {
                _ = try backupStore.restore(tweakID: Self.tweakID, itemID: Self.itemID)
            } catch {
                throw LockScreenColorError.restoreFailed(error.localizedDescription)
            }
        } else {
            let url = URL(fileURLWithPath: plistPath)
            if let data = try? Data(contentsOf: url),
               var dict = try? PropertyListSerialization.propertyList(from: data, options: [], format: nil) as? [String: Any] {
                dict.removeValue(forKey: "BackgroundColor")
                if let payload = try? PropertyListSerialization.data(fromPropertyList: dict, format: .binary, options: 0) {
                    try? payload.write(to: url, options: .atomic)
                }
            }
        }
    }
}

enum LockScreenColorError: LocalizedError {
    case backupFailed(String)
    case writeFailed(String)
    case restoreFailed(String)

    var errorDescription: String? {
        switch self {
        case .backupFailed(let detail):
            return L("Не удалось сохранить оригинал: \(detail)", "Could not save the original: \(detail)")
        case .writeFailed(let detail):
            return L("Не удалось записать цвет локскрина: \(detail)", "Could not write the lock screen color: \(detail)")
        case .restoreFailed(let detail):
            return L("Не удалось вернуть цвет локскрина: \(detail)", "Could not restore the lock screen color: \(detail)")
        }
    }
}

final class LockScreenColorViewModel: ObservableObject {
    @Published var red: Double = 0.2
    @Published var green: Double = 0.2
    @Published var blue: Double = 0.3
    @Published var busy = false
    @Published var message: String?
    @Published var messageIsError = false

    private let store = LockScreenColorStore()

    init() {
        if let c = store.currentColor() {
            red = c.red
            green = c.green
            blue = c.blue
        }
    }

    var previewColor: Color { Color(red: red, green: green, blue: blue) }

    func apply() {
        guard !busy else { return }
        busy = true
        message = L("Записываю цвет…", "Writing color…")
        messageIsError = false
        DispatchQueue.global(qos: .userInitiated).async {
            do {
                try self.store.apply(red: self.red, green: self.green, blue: self.blue)
                DispatchQueue.main.async {
                    self.busy = false
                    self.message = L("Цвет локскрина изменён. Нужен respring.", "Lock screen color changed. Respring needed.")
                    self.messageIsError = false
                    TweakOperationLog.shared.append("LockScreenColor: \(self.red),\(self.green),\(self.blue)")
                }
            } catch {
                DispatchQueue.main.async {
                    self.busy = false
                    self.message = error.localizedDescription
                    self.messageIsError = true
                }
            }
        }
    }

    func reset() {
        guard !busy else { return }
        busy = true
        DispatchQueue.global(qos: .userInitiated).async {
            do {
                try self.store.reset()
                DispatchQueue.main.async {
                    self.busy = false
                    if let c = self.store.currentColor() {
                        self.red = c.red
                        self.green = c.green
                        self.blue = c.blue
                    }
                    self.message = L("Цвет локскрина возвращён как был.", "Lock screen color restored.")
                    self.messageIsError = false
                    TweakOperationLog.shared.append("LockScreenColor: возврат")
                }
            } catch {
                DispatchQueue.main.async {
                    self.busy = false
                    self.message = error.localizedDescription
                    self.messageIsError = true
                }
            }
        }
    }
}

struct LockScreenColorView: View {
    let onClose: () -> Void

    @EnvironmentObject private var themeManager: ThemeManager
    @Environment(\.colorScheme) private var colorScheme
    @StateObject private var model = LockScreenColorViewModel()

    private var accentColor: Color { themeManager.accentColor }
    private var readableAccentText: Color { NIMEReadableTextColor.foreground(for: colorScheme) }

    var body: some View {
        TweakSheetScaffold(title: L("Цвет локскрина", "Lock screen color"),
                           subtitle: L("LockScreenColorConfigurations.plist", "LockScreenColorConfigurations.plist"),
                           info: TweakCatalog.lockScreenColorInfo,
                           identifier: "lockscreen-color-editor",
                           onClose: onClose) {
            TweakWarningBlock(text: L("Меняется только LockScreenColorConfigurations.plist. Рабочие обои PosterBoard не затрагиваются. При ошибке записи оригинал возвращается.", "Only LockScreenColorConfigurations.plist changes. PosterBoard wallpapers are untouched. On write failure the original is restored."))

            GlassCard {
                VStack(alignment: .leading, spacing: 12) {
                    Text(L("ЦВЕТ ФОНА", "BACKGROUND COLOR"))
                        .nimeFont(size: 9, weight: .bold, design: .rounded)
                        .foregroundStyle(readableAccentText)
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(model.previewColor)
                        .frame(height: 60)
                        .overlay {
                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .strokeBorder(.white.opacity(0.18), lineWidth: 0.8)
                        }
                        .accessibilityIdentifier("lockscreen-color-preview")
                    VStack(spacing: 8) {
                        colorSlider(label: "R", value: $model.red)
                        colorSlider(label: "G", value: $model.green)
                        colorSlider(label: "B", value: $model.blue)
                    }
                }
            }

            HStack(spacing: 10) {
                GlassButton(prominent: true) {
                    model.apply()
                } label: {
                    Text(model.busy ? L("Записываю…", "Writing…") : L("Применить", "Apply"))
                        .nimeFont(size: 12, weight: .semibold, design: .rounded)
                        .frame(maxWidth: .infinity, minHeight: 46)
                }
                .disabled(model.busy)
                .accessibilityIdentifier("lockscreen-color-apply-button")

                GlassButton {
                    model.reset()
                } label: {
                    Label(L("Вернуть", "Restore"), systemImage: "arrow.uturn.backward")
                        .nimeFont(size: 12, weight: .semibold, design: .rounded)
                        .frame(maxWidth: .infinity, minHeight: 46)
                }
                .disabled(model.busy)
                .accessibilityIdentifier("lockscreen-color-reset-button")
            }

            if let message = model.message {
                TweakStatusText(message: message, isError: model.messageIsError, identifier: "lockscreen-color-status-message")
            }
        }
    }

    private func colorSlider(label: String, value: Binding<Double>) -> some View {
        HStack(spacing: 8) {
            Text(label)
                .nimeFont(size: 11, weight: .bold, design: .rounded)
                .frame(width: 16)
            Slider(value: value, in: 0...1)
                .accessibilityIdentifier("lockscreen-color-slider-\(label)")
            Text(String(format: "%.2f", value.wrappedValue))
                .font(.system(size: 11, weight: .medium, design: .monospaced))
                .frame(width: 40)
        }
    }
}
