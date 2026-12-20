import SwiftUI
import UIKit
import Foundation

/// Changes the carrier name shown in the status bar via the Carrier Bundles folder.
/// Only /var/mobile/Library/Carrier Bundles is touched. A byte backup is kept for rollback.
struct CarrierBundleStore {
    static let defaultPath = "/var/mobile/Library/Carrier Bundles"
    static let tweakID = "carrier-bundle-name"
    static let itemID = "operator-name"

    let basePath: String
    let backupStore: TweakBackupStore

    init(basePath: String = CarrierBundleStore.defaultPath, backupStore: TweakBackupStore = TweakBackupStore()) {
        self.basePath = basePath
        self.backupStore = backupStore
    }

    /// Lists bundle directories under the carrier bundles root.
    func listBundles() -> [URL] {
        let url = URL(fileURLWithPath: basePath)
        guard let items = try? FileManager.default.contentsOfDirectory(at: url, includingPropertiesForKeys: [.isDirectoryKey]) else { return [] }
        return items.filter { (try? $0.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true }
    }

    /// Reads the current carrier name from a bundle's Info.plist if present.
    func currentName(in bundle: URL) -> String? {
        let plist = bundle.appendingPathComponent("Info.plist")
        guard let data = try? Data(contentsOf: plist),
              let dict = try? PropertyListSerialization.propertyList(from: data, options: [], format: nil) as? [String: Any] else { return nil }
        return dict["CarrierName"] as? String ?? dict["SIMStatus"] as? String
    }

    /// Writes a new carrier name into the bundle's Info.plist with a byte backup.
    func apply(name: String, bundle: URL) throws {
        let plist = bundle.appendingPathComponent("Info.plist")
        let previous = try? Data(contentsOf: plist)
        do {
            try backupStore.captureIfNeeded(tweakID: Self.tweakID, itemID: Self.itemID, targetPath: plist.path, original: previous)
        } catch {
            throw CarrierBundleError.backupFailed(error.localizedDescription)
        }
        var dict: [String: Any] = [:]
        if let previous {
            if let parsed = try? PropertyListSerialization.propertyList(from: previous, options: [], format: nil) as? [String: Any] {
                dict = parsed
            }
        }
        dict["CarrierName"] = name
        let data: Data
        do {
            data = try PropertyListSerialization.data(fromPropertyList: dict, format: .xml, options: 0)
        } catch {
            throw CarrierBundleError.writeFailed(error.localizedDescription)
        }
        do {
            try data.write(to: plist, options: .atomic)
        } catch {
            // rollback
            if let previous { try? previous.write(to: plist, options: .atomic) }
            throw CarrierBundleError.writeFailed(error.localizedDescription)
        }
    }

    /// Restores the original Info.plist from backup.
    func reset(bundle: URL) throws {
        let plist = bundle.appendingPathComponent("Info.plist")
        if backupStore.hasBackup(tweakID: Self.tweakID, itemID: Self.itemID) {
            do {
                _ = try backupStore.restore(tweakID: Self.tweakID, itemID: Self.itemID)
            } catch {
                throw CarrierBundleError.restoreFailed(error.localizedDescription)
            }
        } else {
            // remove CarrierName key
            if let data = try? Data(contentsOf: plist),
               var dict = try? PropertyListSerialization.propertyList(from: data, options: [], format: nil) as? [String: Any] {
                dict.removeValue(forKey: "CarrierName")
                if let payload = try? PropertyListSerialization.data(fromPropertyList: dict, format: .xml, options: 0) {
                    try? payload.write(to: plist, options: .atomic)
                }
            }
        }
    }
}

enum CarrierBundleError: LocalizedError {
    case accessDenied(String)
    case backupFailed(String)
    case writeFailed(String)
    case restoreFailed(String)
    case noBundle

    var errorDescription: String? {
        switch self {
        case .accessDenied(let detail):
            return L("Нет доступа к Carrier Bundles: \(detail)", "No access to Carrier Bundles: \(detail)")
        case .backupFailed(let detail):
            return L("Не удалось сохранить оригинал: \(detail)", "Could not save the original: \(detail)")
        case .writeFailed(let detail):
            return L("Не удалось записать имя оператора: \(detail)", "Could not write the carrier name: \(detail)")
        case .restoreFailed(let detail):
            return L("Не удалось вернуть имя оператора: \(detail)", "Could not restore the carrier name: \(detail)")
        case .noBundle:
            return L("Папка Carrier Bundles не найдена или пуста.", "Carrier Bundles folder not found or empty.")
        }
    }
}

final class CarrierBundleViewModel: ObservableObject {
    @Published var nameText = ""
    @Published var busy = false
    @Published var message: String?
    @Published var messageIsError = false
    @Published var bundles: [URL] = []
    @Published var selectedBundle: URL?

    private let store = CarrierBundleStore()

    init() {
        bundles = store.listBundles()
        selectedBundle = bundles.first
        if let b = selectedBundle { nameText = store.currentName(in: b) ?? "" }
    }

    func apply() {
        guard !busy else { return }
        guard let bundle = selectedBundle else {
            message = CarrierBundleError.noBundle.localizedDescription
            messageIsError = true
            return
        }
        let name = nameText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else {
            message = L("Имя оператора не может быть пустым.", "Carrier name cannot be empty.")
            messageIsError = true
            return
        }
        busy = true
        message = L("Записываю имя оператора…", "Writing carrier name…")
        messageIsError = false
        DispatchQueue.global(qos: .userInitiated).async {
            do {
                try self.store.apply(name: name, bundle: bundle)
                DispatchQueue.main.async {
                    self.busy = false
                    self.message = L("Имя оператора изменено на «\(name)». Нужен respring.", "Carrier name changed to \(name). Respring needed.")
                    self.messageIsError = false
                    TweakOperationLog.shared.append("Carrier Bundles: имя оператора — \(name)")
                }
            } catch {
                DispatchQueue.main.async {
                    self.busy = false
                    self.message = error.localizedDescription
                    self.messageIsError = true
                    TweakOperationLog.shared.append("Carrier Bundles: ошибка — \(error.localizedDescription)")
                }
            }
        }
    }

    func reset() {
        guard !busy else { return }
        guard let selectedBundle else { return }
        busy = true
        DispatchQueue.global(qos: .userInitiated).async {
            do {
                try self.store.reset(bundle: selectedBundle)
                DispatchQueue.main.async {
                    self.busy = false
                    self.nameText = self.store.currentName(in: selectedBundle) ?? ""
                    self.message = L("Имя оператора возвращено как было.", "Carrier name restored.")
                    self.messageIsError = false
                    TweakOperationLog.shared.append("Carrier Bundles: возврат имени оператора")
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

struct CarrierBundleView: View {
    let onClose: () -> Void

    @EnvironmentObject private var themeManager: ThemeManager
    @Environment(\.colorScheme) private var colorScheme
    @StateObject private var model = CarrierBundleViewModel()

    private var accentColor: Color { themeManager.accentColor }
    private var readableAccentText: Color { NIMEReadableTextColor.foreground(for: colorScheme) }

    var body: some View {
        TweakSheetScaffold(title: L("Имя оператора (Carrier Bundle)", "Carrier name (Carrier Bundle)"),
                           subtitle: L("Только /var/mobile/Library/Carrier Bundles", "Only /var/mobile/Library/Carrier Bundles"),
                           info: TweakCatalog.carrierBundleInfo,
                           identifier: "carrier-bundle-editor",
                           onClose: onClose) {
            TweakWarningBlock(text: L("Меняется только папка Carrier Bundles. /System и настройки SIM не затрагиваются. При ошибке записи оригинал возвращается.", "Only the Carrier Bundles folder changes. /System and SIM settings are untouched. On write failure the original is restored."))

            GlassCard {
                VStack(alignment: .leading, spacing: 12) {
                    Text(L("ИМЯ ОПЕРАТОРА", "CARRIER NAME"))
                        .nimeFont(size: 9, weight: .bold, design: .rounded)
                        .foregroundStyle(readableAccentText)
                    TextField(L("Имя оператора", "Carrier name"), text: $model.nameText)
                        .nimeFont(size: 13, weight: .semibold, design: .rounded)
                        .padding(.horizontal, 10)
                        .frame(minHeight: 40)
                        .background(Color.secondary.opacity(0.10), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                        .accessibilityIdentifier("carrier-bundle-name-field")
                    if model.bundles.count > 1 {
                        Picker(L("Бандл", "Bundle"), selection: $model.selectedBundle) {
                            ForEach(model.bundles, id: \.self) { bundle in
                                Text(bundle.lastPathComponent).tag(Optional(bundle))
                            }
                        }
                        .pickerStyle(.menu)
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
                .accessibilityIdentifier("carrier-bundle-apply-button")

                GlassButton {
                    model.reset()
                } label: {
                    Label(L("Вернуть", "Restore"), systemImage: "arrow.uturn.backward")
                        .nimeFont(size: 12, weight: .semibold, design: .rounded)
                        .frame(maxWidth: .infinity, minHeight: 46)
                }
                .disabled(model.busy)
                .accessibilityIdentifier("carrier-bundle-reset-button")
            }

            if let message = model.message {
                TweakStatusText(message: message, isError: model.messageIsError, identifier: "carrier-bundle-status-message")
            }
        }
    }
}
