import SwiftUI
import UIKit
import Foundation

/// Lock screen clock: only the color is changed safely via LockScreenColorConfigurations.plist.
/// The full clock format (style, font, size) is not confirmed, so only color is touched.
/// A byte backup is kept for rollback.
struct LockScreenClockStore {
    static let defaultPath = "/var/mobile/Library/Preferences/com.apple.lockscreen.LockScreenColorConfigurations.plist"
    static let tweakID = "lockscreen-clock"
    static let itemID = "clock-color"

    let plistPath: String
    let backupStore: TweakBackupStore

    init(plistPath: String = LockScreenClockStore.defaultPath, backupStore: TweakBackupStore = TweakBackupStore()) {
        self.plistPath = plistPath
        self.backupStore = backupStore
    }

    func currentClockColor() -> (red: Double, green: Double, blue: Double)? {
        guard let data = try? Data(contentsOf: URL(fileURLWithPath: plistPath)),
              let dict = try? PropertyListSerialization.propertyList(from: data, options: [], format: nil) as? [String: Any] else { return nil }
        if let color = dict["ClockColor"] as? [String: Any] {
            let r = color["Red"] as? Double ?? 1
            let g = color["Green"] as? Double ?? 1
            let b = color["Blue"] as? Double ?? 1
            return (r, g, b)
        }
        return nil
    }

    func applyClockColor(red: Double, green: Double, blue: Double) throws {
        let url = URL(fileURLWithPath: plistPath)
        let previous = try? Data(contentsOf: url)
        do {
            try backupStore.captureIfNeeded(tweakID: Self.tweakID, itemID: Self.itemID, targetPath: plistPath, original: previous)
        } catch {
            throw LockScreenClockError.backupFailed(error.localizedDescription)
        }
        var dict: [String: Any] = [:]
        if let previous {
            if let parsed = try? PropertyListSerialization.propertyList(from: previous, options: [], format: nil) as? [String: Any] {
                dict = parsed
            }
        }
        dict["ClockColor"] = ["Red": red, "Green": green, "Blue": blue]
        let data: Data
        do {
            data = try PropertyListSerialization.data(fromPropertyList: dict, format: .binary, options: 0)
        } catch {
            throw LockScreenClockError.writeFailed(error.localizedDescription)
        }
        do {
            try data.write(to: url, options: .atomic)
        } catch {
            if let previous { try? previous.write(to: url, options: .atomic) }
            throw LockScreenClockError.writeFailed(error.localizedDescription)
        }
    }

    func reset() throws {
        if backupStore.hasBackup(tweakID: Self.tweakID, itemID: Self.itemID) {
            do {
                _ = try backupStore.restore(tweakID: Self.tweakID, itemID: Self.itemID)
            } catch {
                throw LockScreenClockError.restoreFailed(error.localizedDescription)
            }
        } else {
            let url = URL(fileURLWithPath: plistPath)
            if let data = try? Data(contentsOf: url),
               var dict = try? PropertyListSerialization.propertyList(from: data, options: [], format: nil) as? [String: Any] {
                dict.removeValue(forKey: "ClockColor")
                if let payload = try? PropertyListSerialization.data(fromPropertyList: dict, format: .binary, options: 0) {
                    try? payload.write(to: url, options: .atomic)
                }
            }
        }
    }
}

enum LockScreenClockError: LocalizedError {
    case backupFailed(String)
    case writeFailed(String)
    case restoreFailed(String)

    var errorDescription: String? {
        switch self {
        case .backupFailed(let detail):
            return L("Не удалось сохранить оригинал: \(detail)", "Could not save the original: \(detail)")
        case .writeFailed(let detail):
            return L("Не удалось записать цвет часов локскрина: \(detail)", "Could not write the lock screen clock color: \(detail)")
        case .restoreFailed(let detail):
            return L("Не удалось вернуть цвет часов локскрина: \(detail)", "Could not restore the lock screen clock color: \(detail)")
        }
    }
}

final class LockScreenClockViewModel: ObservableObject {
    @Published var red: Double = 1.0
    @Published var green: Double = 1.0
    @Published var blue: Double = 1.0
    @Published var busy = false
    @Published var message: String?
    @Published var messageIsError = false

    private let store = LockScreenClockStore()

    init() {
        if let c = store.currentClockColor() {
            red = c.red
            green = c.green
            blue = c.blue
        }
    }

    var previewColor: Color { Color(red: red, green: green, blue: blue) }

    func apply() {
        guard !busy else { return }
        busy = true
        message = L("Записываю цвет часов…", "Writing clock color…")
        messageIsError = false
        DispatchQueue.global(qos: .userInitiated).async {
            do {
                try self.store.applyClockColor(red: self.red, green: self.green, blue: self.blue)
                DispatchQueue.main.async {
                    self.busy = false
                    self.message = L("Цвет часов локскрина изменён. Полный стиль/шрифт/размер не подтверждён и не меняется.", "Lock screen clock color changed. Full style/font/size is not confirmed and is not changed.")
                    self.messageIsError = false
                    TweakOperationLog.shared.append("LockScreenClock: цвет \(self.red),\(self.green),\(self.blue)")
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
                    if let c = self.store.currentClockColor() {
                        self.red = c.red
                        self.green = c.green
                        self.blue = c.blue
                    }
                    self.message = L("Цвет часов локскрина возвращён как был.", "Lock screen clock color restored.")
                    self.messageIsError = false
                    TweakOperationLog.shared.append("LockScreenClock: возврат")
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

struct LockScreenClockView: View {
    let onClose: () -> Void

    @EnvironmentObject private var themeManager: ThemeManager
    @Environment(\.colorScheme) private var colorScheme
    @StateObject private var model = LockScreenClockViewModel()

    private var accentColor: Color { themeManager.accentColor }
    private var readableAccentText: Color { NIMEReadableTextColor.foreground(for: colorScheme) }

    var body: some View {
        TweakSheetScaffold(title: L("Часы локскрина (безопасная часть)", "Lock screen clock (safe part)"),
                           subtitle: L("Только цвет. Формат стиля/шрифта/размера не подтверждён.", "Color only. Style/font/size format is not confirmed."),
                           info: TweakCatalog.lockScreenClockInfo,
                           identifier: "lockscreen-clock-editor",
                           onClose: onClose) {
            TweakWarningBlock(text: L("Меняется только цвет часов через LockScreenColorConfigurations.plist. Стиль, шрифт и размер не меняются: формат хранения в PosterBoard не подтверждён. Рабочие обои PosterBoard не затрагиваются.", "Only the clock color changes through LockScreenColorConfigurations.plist. Style, font and size are not changed: the storage format in PosterBoard is not confirmed. PosterBoard wallpapers are untouched."))

            GlassCard {
                VStack(alignment: .leading, spacing: 12) {
                    Text(L("ЦВЕТ ЧАСОВ", "CLOCK COLOR"))
                        .nimeFont(size: 9, weight: .bold, design: .rounded)
                        .foregroundStyle(readableAccentText)
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(model.previewColor)
                        .frame(height: 60)
                        .overlay {
                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .strokeBorder(.white.opacity(0.18), lineWidth: 0.8)
                        }
                        .accessibilityIdentifier("lockscreen-clock-preview")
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
                    Text(model.busy ? L("Записываю…", "Writing…") : L("Применить цвет", "Apply color"))
                        .nimeFont(size: 12, weight: .semibold, design: .rounded)
                        .frame(maxWidth: .infinity, minHeight: 46)
                }
                .disabled(model.busy)
                .accessibilityIdentifier("lockscreen-clock-apply-button")

                GlassButton {
                    model.reset()
                } label: {
                    Label(L("Вернуть", "Restore"), systemImage: "arrow.uturn.backward")
                        .nimeFont(size: 12, weight: .semibold, design: .rounded)
                        .frame(maxWidth: .infinity, minHeight: 46)
                }
                .disabled(model.busy)
                .accessibilityIdentifier("lockscreen-clock-reset-button")
            }

            if let message = model.message {
                TweakStatusText(message: message, isError: model.messageIsError, identifier: "lockscreen-clock-status-message")
            }
        }
    }

    private func colorSlider(label: String, value: Binding<Double>) -> some View {
        HStack(spacing: 8) {
            Text(label)
                .nimeFont(size: 11, weight: .bold, design: .rounded)
                .frame(width: 16)
            Slider(value: value, in: 0...1)
                .accessibilityIdentifier("lockscreen-clock-slider-\(label)")
            Text(String(format: "%.2f", value.wrappedValue))
                .font(.system(size: 11, weight: .medium, design: .monospaced))
                .frame(width: 40)
        }
    }
}
