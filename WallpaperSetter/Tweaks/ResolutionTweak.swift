import SwiftUI
import UIKit

struct ResolutionPreset: Identifiable, Equatable {
    let id: String
    let title: String
    let width: Int
    let height: Int

    static let iphone13Pro = ResolutionPreset(id: "iphone13pro", title: "iPhone 13 Pro", width: 1170, height: 2532)
    static let all: [ResolutionPreset] = [.iphone13Pro]
}

struct GraphicsResolutionState: Codable, Equatable {
    var width: Int?
    var height: Int?
}

enum ResolutionError: LocalizedError {
    case invalidDimensions
    case invalidPlist
    case accessDenied(String)
    case writeFailed(String)
    case restoreFailed(String)
    case stateFailed(String)

    var errorDescription: String? {
        switch self {
        case .invalidDimensions:
            return L("Ширина должна быть 320…4096, высота 480…4096, длинная сторона не больше 4096.", "Width must be 320 to 4096, height 480 to 4096, and the long side must not exceed 4096.")
        case .invalidPlist:
            return L("Файл IOMobileGraphicsFamily.plist повреждён или не является словарём.", "The IOMobileGraphicsFamily.plist file is damaged or not a dictionary.")
        case .accessDenied(let detail):
            return L("Нет доступа Hotd0g к настройкам разрешения: \(detail)", "Hotd0g has no access to resolution settings: \(detail)")
        case .writeFailed(let detail):
            return L("Не удалось записать разрешение: \(detail)", "Could not write the resolution: \(detail)")
        case .restoreFailed(let detail):
            return L("Не удалось вернуть родное разрешение: \(detail)", "Could not restore the native resolution: \(detail)")
        case .stateFailed(let detail):
            return L("Не удалось сохранить состояние разрешения: \(detail)", "Could not save resolution state: \(detail)")
        }
    }
}

/// Writes canvas_width and canvas_height to com.apple.iokit.IOMobileGraphicsFamily.plist with a byte backup.
final class ResolutionStore {
    static let defaultPlistPath = "/private/var/mobile/Library/Preferences/com.apple.iokit.IOMobileGraphicsFamily.plist"
    static let tweakID = "resset27"
    static let itemID = "graphics"

    let plistPath: String
    let backupStore: TweakBackupStore
    let stateURL: URL
    let usesGrants: Bool

    static var defaultStateURL: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("NIMEResolutionState.json", isDirectory: false)
    }

    init(plistPath: String = ResolutionStore.defaultPlistPath,
         backupStore: TweakBackupStore = TweakBackupStore(),
         stateURL: URL? = nil,
         usesGrants: Bool = true) {
        self.plistPath = plistPath
        self.backupStore = backupStore
        self.stateURL = stateURL ?? Self.defaultStateURL
        self.usesGrants = usesGrants
    }

    static func isValid(width: Int, height: Int) -> Bool {
        (320...4096).contains(width) && (480...4096).contains(height) && max(width, height) <= 4096
    }

    static func nativeSize() -> (width: Int, height: Int) {
        let bounds = UIScreen.main.nativeBounds
        let width = Int(bounds.width.rounded())
        let height = Int(bounds.height.rounded())
        if width > 0, height > 0 {
            return (min(width, height), max(width, height))
        }
        return (ResolutionPreset.iphone13Pro.width, ResolutionPreset.iphone13Pro.height)
    }

    func loadState() -> GraphicsResolutionState {
        guard let data = try? Data(contentsOf: stateURL),
              let state = try? JSONDecoder().decode(GraphicsResolutionState.self, from: data) else {
            return GraphicsResolutionState()
        }
        return state
    }

    private func saveState(_ state: GraphicsResolutionState) throws {
        do {
            try FileManager.default.createDirectory(at: stateURL.deletingLastPathComponent(), withIntermediateDirectories: true)
            let data = try JSONEncoder().encode(state)
            try data.write(to: stateURL, options: .atomic)
        } catch {
            throw ResolutionError.stateFailed(error.localizedDescription)
        }
    }

    private func readPlist(_ data: Data) throws -> (dictionary: [String: Any], format: PropertyListSerialization.PropertyListFormat) {
        var format = PropertyListSerialization.PropertyListFormat.binary
        guard let object = try? PropertyListSerialization.propertyList(from: data, options: [], format: &format),
              let dictionary = object as? [String: Any] else {
            throw ResolutionError.invalidPlist
        }
        return (dictionary, format)
    }

    /// Backs up the original plist once, writes the new canvas size and verifies it by reading back.
    @discardableResult
    func apply(width: Int, height: Int, onStep: ((String) -> Void)? = nil) throws -> Int {
        guard Self.isValid(width: width, height: height) else {
            throw ResolutionError.invalidDimensions
        }
        return try withAccess(onStep: onStep) { path in
            onStep?("grant: ok path=\(path)")
            Engine.diagnostic("resset27 apply grant=ok path=\(path)")
            let previous = try TweakSystemFile.readOptional(atPath: path)
            onStep?("read: \(previous == nil ? "file absent" : "\(previous!.count) bytes")")
            do {
                try backupStore.captureIfNeeded(tweakID: Self.tweakID, itemID: Self.itemID,
                                                targetPath: path, original: previous)
                onStep?("backup: captured or already present")
            } catch {
                onStep?("backup: FAILED \(error.localizedDescription)")
                throw ResolutionError.writeFailed(L("не удалось сохранить оригинал: \(error.localizedDescription)", "could not save the original: \(error.localizedDescription)"))
            }
            var dictionary: [String: Any] = [:]
            var format = PropertyListSerialization.PropertyListFormat.binary
            if let previous {
                let parsed = try readPlist(previous)
                dictionary = parsed.dictionary
                format = parsed.format
            }
            dictionary["canvas_width"] = width
            dictionary["canvas_height"] = height
            let payload: Data
            do {
                payload = try PropertyListSerialization.data(fromPropertyList: dictionary, format: format, options: 0)
            } catch {
                onStep?("encode: FAILED \(error.localizedDescription)")
                throw ResolutionError.writeFailed(error.localizedDescription)
            }
            onStep?("chmod: attempting 0644 before write")
            _ = chmod(path, 0o644)
            do {
                try TweakSystemFile.writeVerified(payload, toPath: path)
                onStep?("write: \(payload.count) bytes, read-back verified, chmod 0644")
            } catch {
                onStep?("write: FAILED \(error.localizedDescription)")
                let rollback = restorePrevious(previous, atPath: path)
                throw ResolutionError.writeFailed("\(error.localizedDescription). \(rollback)")
            }
            do {
                try saveState(GraphicsResolutionState(width: width, height: height))
                onStep?("state: saved")
            } catch {
                onStep?("state: FAILED \(error.localizedDescription)")
                let rollback = restorePrevious(previous, atPath: path)
                throw ResolutionError.stateFailed("\(error.localizedDescription). \(rollback)")
            }
            Engine.diagnostic("resset27 operation=apply width=\(width) height=\(height) bytes=\(payload.count) result=verified")
            onStep?("RESULT: verified. Restart the iPhone to apply.")
            return payload.count
        }
    }

    /// Restores the saved original plist (or removes canvas keys when no backup exists), then clears the state.
    @discardableResult
    func reset(onStep: ((String) -> Void)? = nil) throws -> Int {
        try withAccess(onStep: onStep) { path in
            onStep?("grant: ok path=\(path)")
            var restored = 0
            if backupStore.hasBackup(tweakID: Self.tweakID, itemID: Self.itemID) {
                onStep?("backup: found, restoring original")
                do {
                    restored = try backupStore.restore(tweakID: Self.tweakID, itemID: Self.itemID)
                    onStep?("restore: \(restored) file(s), verified")
                } catch {
                    onStep?("restore: FAILED \(error.localizedDescription)")
                    throw ResolutionError.restoreFailed(error.localizedDescription)
                }
            } else if let current = try TweakSystemFile.readOptional(atPath: path) {
                onStep?("backup: none, removing canvas keys")
                let parsed = try readPlist(current)
                var dictionary = parsed.dictionary
                dictionary.removeValue(forKey: "canvas_width")
                dictionary.removeValue(forKey: "canvas_height")
                let payload = try PropertyListSerialization.data(fromPropertyList: dictionary, format: parsed.format, options: 0)
                _ = chmod(path, 0o644)
                do {
                    try TweakSystemFile.writeVerified(payload, toPath: path)
                    restored = 1
                    onStep?("write: verified")
                } catch {
                    onStep?("write: FAILED \(error.localizedDescription)")
                    throw ResolutionError.restoreFailed(error.localizedDescription)
                }
            } else {
                onStep?("file: absent, nothing to restore")
            }
            do {
                try saveState(GraphicsResolutionState())
                onStep?("state: cleared")
            } catch {
                onStep?("state: FAILED \(error.localizedDescription)")
                throw ResolutionError.restoreFailed(error.localizedDescription)
            }
            Engine.diagnostic("resset27 operation=reset files=\(restored) result=verified")
            onStep?("RESULT: restored. Restart the iPhone to apply.")
            return restored
        }
    }

    private func restorePrevious(_ previous: Data?, atPath path: String) -> String {
        do {
            if let previous {
                try TweakSystemFile.writeVerified(previous, toPath: path)
            } else {
                try TweakSystemFile.removeIfExists(atPath: path)
            }
            return L("Файл возвращён как был.", "The file was restored.")
        } catch {
            return L("Не удалось вернуть файл как был: \(error.localizedDescription)", "Could not restore the file: \(error.localizedDescription)")
        }
    }

    // MARK: - Hotd0g access

    private func withAccess<T>(onStep: ((String) -> Void)? = nil, _ body: (String) throws -> T) throws -> T {
        let path = plistPath
        if !usesGrants { onStep?("grant: skipped (usesGrants=false)"); return try body(path) }
        let directory = (path as NSString).deletingLastPathComponent
        let allowed = [path, directory, "/private/var/mobile/Library"]
        guard allowed.contains(path) || path.hasPrefix("/private/var/mobile/Library/") else {
            onStep?("grant: path outside Library")
            throw ResolutionError.accessDenied(L("путь вне Library: \(path)", "path outside Library: \(path)"))
        }
        if !Engine.connected { _ = Engine.connect() }
        var handles: [Int64] = []
        defer {
            for handle in handles where handle >= 0 { Engine.releaseGrant(handle: handle) }
        }
        var details: [String] = []
        var granted = false
        var grantRoute = "none"
        for candidate in [path, directory, "/private/var/mobile/Library"] {
            let direct = Engine.grant(path: candidate)
            if direct.ok {
                if direct.handle >= 0 { handles.append(direct.handle) }
                granted = true
                grantRoute = "bookmark \(candidate) stage=\(direct.stage) provider=\(direct.provider)"
                break
            }
            if direct.handle >= 0 { Engine.releaseGrant(handle: direct.handle) }
            details.append("bookmark \(candidate): \(direct.detail)")
            let inode = Engine.grantByInode(path: candidate)
            if inode.ok {
                if inode.handle >= 0 { handles.append(inode.handle) }
                granted = true
                grantRoute = "inode \(candidate) stage=\(inode.stage) provider=\(inode.provider)"
                break
            }
            if inode.handle >= 0 { Engine.releaseGrant(handle: inode.handle) }
            details.append("inode \(candidate): \(inode.detail)")
        }
        guard granted else {
            onStep?("grant: FAILED \(details.joined(separator: " | "))")
            Engine.diagnostic("resset27 grant=failed details=\(details.joined(separator: " | "))")
            throw ResolutionError.accessDenied(details.joined(separator: " | "))
        }
        onStep?("grant: ok via \(grantRoute)")
        Engine.diagnostic("resset27 grant=ok route=\(grantRoute)")
        return try body(path)
    }
}

final class ResolutionModel: ObservableObject {
    @Published var widthText = ""
    @Published var heightText = ""
    @Published var busy = false
    @Published var message: String?
    @Published var messageIsError = false
    @Published var showConfirmation = false
    @Published var showResetConfirmation = false
    @Published var saved: GraphicsResolutionState = GraphicsResolutionState()
    @Published var diagnosticLog: String = ""

    let store: ResolutionStore
    let native: (width: Int, height: Int)

    init(store: ResolutionStore = ResolutionStore(), native: (width: Int, height: Int)? = nil) {
        self.store = store
        self.native = native ?? ResolutionStore.nativeSize()
    }

    var currentDescription: String {
        if let width = saved.width, let height = saved.height {
            return "\(width) × \(height)"
        }
        return L("родное (\(native.width) × \(native.height))", "native (\(native.width) × \(native.height))")
    }

    func load() {
        saved = store.loadState()
        if widthText.isEmpty { widthText = String(saved.width ?? native.width) }
        if heightText.isEmpty { heightText = String(saved.height ?? native.height) }
    }

    func selectPreset(_ preset: ResolutionPreset) {
        widthText = String(preset.width)
        heightText = String(preset.height)
        message = L("Выбран пресет \(preset.title): \(preset.width) × \(preset.height).", "Preset \(preset.title) selected: \(preset.width) × \(preset.height).")
        messageIsError = false
    }

    private var parsed: (width: Int, height: Int)? {
        guard let width = Int(widthText.trimmingCharacters(in: .whitespacesAndNewlines)),
              let height = Int(heightText.trimmingCharacters(in: .whitespacesAndNewlines)),
              ResolutionStore.isValid(width: width, height: height) else { return nil }
        return (width, height)
    }

    func requestApply() {
        guard !busy else { return }
        guard parsed != nil else {
            message = ResolutionError.invalidDimensions.localizedDescription
            messageIsError = true
            return
        }
        showConfirmation = true
    }

    func confirmApply() {
        guard let size = parsed, !busy else { return }
        busy = true
        message = L("Записываю разрешение…", "Writing resolution…")
        messageIsError = false
        diagnosticLog = ""
        DispatchQueue.global(qos: .userInitiated).async {
            var steps: [String] = []
            let result = Result { try self.store.apply(width: size.width, height: size.height, onStep: { step in
                steps.append(step)
                DispatchQueue.main.async { self.diagnosticLog = steps.joined(separator: "\n") }
            }) }
            DispatchQueue.main.async {
                self.busy = false
                self.diagnosticLog = steps.joined(separator: "\n")
                switch result {
                case .success(let bytes):
                    self.saved = GraphicsResolutionState(width: size.width, height: size.height)
                    self.message = L("Записано и проверено чтением (\(bytes) байт). Перезапуск рабочего стола на iOS 27 не гарантирован — перезагрузи iPhone, чтобы применить разрешение.", "Saved and verified by reading (\(bytes) bytes). Home screen restart is not guaranteed on iOS 27 — restart the iPhone to apply the resolution.")
                    self.messageIsError = false
                    TweakOperationLog.shared.append("Разрешение: записано \(size.width)×\(size.height)")
                case .failure(let error):
                    self.message = error.localizedDescription
                    self.messageIsError = true
                    TweakOperationLog.shared.append("Разрешение: ошибка — \(error.localizedDescription)")
                }
            }
        }
    }

    func requestReset() {
        guard !busy else { return }
        showResetConfirmation = true
    }

    func confirmReset() {
        guard !busy else { return }
        busy = true
        message = L("Возвращаю родное разрешение…", "Restoring the native resolution…")
        messageIsError = false
        diagnosticLog = ""
        DispatchQueue.global(qos: .userInitiated).async {
            var steps: [String] = []
            let result = Result { try self.store.reset(onStep: { step in
                steps.append(step)
                DispatchQueue.main.async { self.diagnosticLog = steps.joined(separator: "\n") }
            }) }
            DispatchQueue.main.async {
                self.busy = false
                self.diagnosticLog = steps.joined(separator: "\n")
                switch result {
                case .success(let restored):
                    self.saved = GraphicsResolutionState()
                    self.widthText = String(self.native.width)
                    self.heightText = String(self.native.height)
                    self.message = restored > 0
                        ? L("Родное разрешение возвращено (\(restored) файл). Перезапуск рабочего стола на iOS 27 не гарантирован — перезагрузи iPhone, чтобы применить.", "Native resolution restored (\(restored) file). Home screen restart is not guaranteed on iOS 27 — restart the iPhone to apply.")
                        : L("Сохранённой резервной копии не было, ключи размера очищены.", "There was no saved backup; size keys were cleared.")
                    self.messageIsError = false
                    TweakOperationLog.shared.append("Разрешение: сброс (файлов \(restored))")
                case .failure(let error):
                    self.message = error.localizedDescription
                    self.messageIsError = true
                    TweakOperationLog.shared.append("Разрешение: ошибка сброса — \(error.localizedDescription)")
                }
            }
        }
    }

}

struct ResolutionView: View {
    let onClose: () -> Void

    @EnvironmentObject private var themeManager: ThemeManager
    @Environment(\.colorScheme) private var colorScheme
    @StateObject private var model = ResolutionModel()

    private var accentColor: Color { themeManager.accentColor }
    private var readableAccentText: Color { NIMEReadableTextColor.foreground(for: colorScheme) }

    var body: some View {
        TweakSheetScaffold(title: L("Разрешение экрана", "Screen resolution"),
                           subtitle: L("ResSet27 · canvas_width и canvas_height", "ResSet27 · canvas_width and canvas_height"),
                           info: TweakCatalog.resolutionInfo,
                           identifier: "resolution-editor",
                           onClose: onClose) {
            TweakWarningBlock(text: L("Экспериментально и рискованно. На iOS 27.3 respring не гарантирован: изменение применится только после перезагрузки iPhone. На iPhone 17 Pro / iOS 26.6 известны случаи чёрного экрана. Меняй только если понимаешь риск. Резервная копия создаётся автоматически; «Сбросить» возвращает оригинал.", "Experimental and risky. On iOS 27.3 respring is not guaranteed: the change applies only after an iPhone restart. Black-screen cases are known on iPhone 17 Pro / iOS 26.6. Change it only if you understand the risk. A backup is created automatically; Reset restores the original."))

            GlassCard {
                VStack(alignment: .leading, spacing: 10) {
                    Text(L("ТЕКУЩЕЕ СОСТОЯНИЕ", "CURRENT STATE"))
                        .nimeFont(size: 9, weight: .bold, design: .rounded)
                        .foregroundStyle(readableAccentText)
                    HStack {
                        Text(L("Родное разрешение", "Native resolution"))
                            .nimeFont(size: 12, weight: .medium, design: .rounded)
                            .foregroundStyle(.secondary)
                        Spacer()
                        Text("\(model.native.width) × \(model.native.height)")
                            .font(.system(size: 13, weight: .semibold, design: .rounded).monospacedDigit())
                    }
                    HStack {
                        Text(L("Сохранённое в NIME", "Saved in NIME"))
                            .nimeFont(size: 12, weight: .medium, design: .rounded)
                            .foregroundStyle(.secondary)
                        Spacer()
                        Text(model.currentDescription)
                            .font(.system(size: 13, weight: .semibold, design: .rounded).monospacedDigit())
                            .accessibilityIdentifier("resolution-current-value")
                    }
                }
            }

            GlassCard {
                VStack(alignment: .leading, spacing: 12) {
                    Text(L("ПРЕСЕТЫ И РУЧНОЙ ВВОД", "PRESETS AND MANUAL INPUT"))
                        .nimeFont(size: 9, weight: .bold, design: .rounded)
                        .foregroundStyle(readableAccentText)
                    ForEach(ResolutionPreset.all) { preset in
                        Button {
                            model.selectPreset(preset)
                        } label: {
                            HStack {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(preset.title)
                                        .nimeFont(size: 13, weight: .semibold, design: .rounded)
                                        .foregroundStyle(.primary)
                                    Text("\(preset.width) × \(preset.height)")
                                        .font(.system(size: 11, weight: .medium, design: .monospaced))
                                        .foregroundStyle(.secondary)
                                }
                                Spacer()
                                Image(systemName: "chevron.right")
                                    .nimeFont(size: 10, weight: .bold)
                                    .foregroundStyle(.tertiary)
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .disabled(model.busy)
                        .accessibilityIdentifier("resolution-preset-\(preset.id)")
                    }
                    HStack(spacing: 10) {
                        VStack(alignment: .leading, spacing: 3) {
                            Text(L("Ширина", "Width"))
                                .nimeFont(size: 10, weight: .semibold, design: .rounded)
                                .foregroundStyle(.secondary)
                            TextField("1170", text: $model.widthText)
                                .keyboardType(.numberPad)
                                .nimeFont(size: 13, weight: .semibold, design: .rounded)
                                .padding(.horizontal, 10)
                                .frame(minHeight: 40)
                                .background(Color.secondary.opacity(0.10), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                                .accessibilityIdentifier("resolution-width-field")
                        }
                        VStack(alignment: .leading, spacing: 3) {
                            Text(L("Высота", "Height"))
                                .nimeFont(size: 10, weight: .semibold, design: .rounded)
                                .foregroundStyle(.secondary)
                            TextField("2532", text: $model.heightText)
                                .keyboardType(.numberPad)
                                .nimeFont(size: 13, weight: .semibold, design: .rounded)
                                .padding(.horizontal, 10)
                                .frame(minHeight: 40)
                                .background(Color.secondary.opacity(0.10), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                                .accessibilityIdentifier("resolution-height-field")
                        }
                    }
                }
            }

            HStack(spacing: 10) {
                GlassButton(prominent: true) {
                    model.requestApply()
                } label: {
                    HStack(spacing: 8) {
                        if model.busy { ProgressView().tint(.white) }
                        else { Image(systemName: "checkmark.circle.fill") }
                        Text(model.busy ? L("Записываю…", "Writing…") : L("Записать (применится после перезагрузки)", "Write (applies after iPhone restart)"))
                            .nimeFont(size: 12, weight: .semibold, design: .rounded)
                    }
                    .frame(maxWidth: .infinity, minHeight: 46)
                }
                .disabled(model.busy)
                .accessibilityIdentifier("resolution-apply-button")

                GlassButton {
                    model.requestReset()
                } label: {
                    Label(L("Сбросить", "Reset"), systemImage: "arrow.uturn.backward")
                        .nimeFont(size: 12, weight: .semibold, design: .rounded)
                        .frame(maxWidth: .infinity, minHeight: 46)
                }
                .disabled(model.busy)
                .accessibilityIdentifier("resolution-reset-button")
            }

            if let message = model.message {
                TweakStatusText(message: message, isError: model.messageIsError, identifier: "resolution-status-message")
            }

            if !model.diagnosticLog.isEmpty {
                GlassCard {
                    VStack(alignment: .leading, spacing: 6) {
                        Text(L("ДИАГНОСТИКА", "DIAGNOSTICS"))
                            .nimeFont(size: 9, weight: .bold, design: .rounded)
                            .foregroundStyle(readableAccentText)
                        Text(model.diagnosticLog)
                            .font(.system(size: 10, weight: .regular, design: .monospaced))
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                            .accessibilityIdentifier("resolution-diagnostic-log")
                    }
                }
            }

            Text(L("Путь: \(ResolutionStore.defaultPlistPath). Ключи: canvas_width, canvas_height (Int). Алступ через Hotd0g (bookmark → inode → photos). Оригинал plist сохраняется в NIME перед первой записью; «Сбросить» возвращает байт-в-байт. Применение: перезагрузка iPhone (respring на iOS 27.3 не гарантирован).", "Path: \(ResolutionStore.defaultPlistPath). Keys: canvas_width, canvas_height (Int). Access via Hotd0g (bookmark → inode → photos). The original plist is saved in NIME before the first write; Reset restores byte-for-byte. Apply: restart the iPhone (respring not guaranteed on iOS 27.3)."))
                .nimeFont(size: 10, weight: .medium, design: .rounded)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .confirmationDialog(L("Применить новое разрешение?", "Apply the new resolution?"), isPresented: $model.showConfirmation, titleVisibility: .visible) {
            Button(L("Записать и показать диагностику", "Write and show diagnostics")) {
                model.confirmApply()
            }
            .accessibilityIdentifier("resolution-confirm-apply-button")
            Button(L("Отмена", "Cancel"), role: .cancel) { }
        } message: {
            Text(L("Запись идёт в com.apple.iokit.IOMobileGraphicsFamily.plist через Hotd0g. После записи перезагрузи iPhone — respring на iOS 27.3 не гарантирован. Если что-то пойдёт не так, нажми «Сбросить».", "The write goes to com.apple.iokit.IOMobileGraphicsFamily.plist through Hotd0g. After writing, restart the iPhone — respring is not guaranteed on iOS 27.3. If something goes wrong, tap Reset."))
        }
        .confirmationDialog(L("Вернуть родное разрешение?", "Restore the native resolution?"), isPresented: $model.showResetConfirmation, titleVisibility: .visible) {
            Button(L("Вернуть оригинал", "Restore original"), role: .destructive) {
                model.confirmReset()
            }
            .accessibilityIdentifier("resolution-confirm-reset-button")
            Button(L("Отмена", "Cancel"), role: .cancel) { }
        } message: {
            Text(L("Будет записан сохранённый оригинал IOMobileGraphicsFamily.plist.", "The saved original IOMobileGraphicsFamily.plist will be written back."))
        }
        .onAppear { model.load() }
    }
}
