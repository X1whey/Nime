// Ported from Facet StatusBarStore.swift (model + presets), adapted to Nime.

import Foundation
import Combine

@MainActor
final class FacetStatusBarModel: ObservableObject {
    @Published var config = FacetStatusBarConfig()
    @Published var busy = false
    @Published var busyTitle = ""
    @Published var log: [String] = []
    @Published var alertMessage: String?
    @Published var diagnostics = ""
    /// Must stay false after an iOS 27+ restore (respringing causes SpringBoard
    /// to write systemstatusd's cached override back to disk).
    @Published var offerRespring = false

    private var applied = FacetStatusBarConfig()

    var accessMethod: String { FacetStatusBarStore.shared.accessMethod }
    var usesArchive: Bool { FacetStatusBarStore.shared.usesArchive }
    var hasBackup: Bool { FacetStatusBarStore.shared.hasBackup }
    var backupDate: Date? { FacetStatusBarStore.shared.backupDate }

    var canApply: Bool {
        config != applied || (usesArchive && config.hasCarrierName)
    }

    init() {
        if let saved = FacetStatusBarStore.shared.loadSavedConfig() {
            config = saved
            applied = saved
        }
    }

    func apply() async {
        guard !busy else { return }
        let desired = config
        let restoringIcons = usesArchive && desired.restoresLastHiddenIcon(from: applied)
        busy = true
        busyTitle = restoringIcons ? L("Возвращаю иконки…", "Restoring icons…") : L("Применяю изменения…", "Applying changes…")
        log = []
        let collector = FacetLineCollector()
        let result: Result<Void, Error> = await Task.detached(priority: .userInitiated) {
            do {
                let store = FacetStatusBarStore.shared
                if restoringIcons {
                    try store.restoreIconArchive(log: { collector.add($0) })
                } else {
                    try store.apply(desired, log: { collector.add($0) })
                }
                return .success(())
            } catch {
                collector.add("[Ошибка] " + error.localizedDescription)
                return .failure(error)
            }
        }.value
        busy = false
        log = collector.snapshot
        switch result {
        case .success:
            applied = desired
            FacetStatusBarStore.shared.saveConfig(desired)
            if restoringIcons {
                offerRespring = false
                alertMessage = L("Оригинальный статус-бар возвращён. Перезагрузи устройство без перезапуска SpringBoard.", "Original status bar restored. Restart your device without refreshing SpringBoard.")
                return
            }
            offerRespring = true
            if FacetStatusBarStore.shared.usesArchive {
                alertMessage = L("Изменения статус-бара записаны. Перезапусти SpringBoard, чтобы применить. При возврате оригинала сразу перезагрузи устройство без respring.", "Status bar overrides written. Refresh SpringBoard to apply. When restoring later, reboot immediately without respringing.")
            } else {
                alertMessage = L("Изменения статус-бара записаны. Перезапусти SpringBoard, чтобы применить.", "Status bar overrides written. Refresh SpringBoard to apply.")
            }
        case .failure(let error):
            offerRespring = false
            alertMessage = L("Ошибка: ", "Failed: ") + error.localizedDescription
        }
    }

    func restoreOriginal() async {
        guard !busy else { return }
        busy = true
        busyTitle = L("Возвращаю оригинал…", "Restoring…")
        log = []
        let collector = FacetLineCollector()
        let result: Result<Void, Error> = await Task.detached(priority: .userInitiated) {
            do { try FacetStatusBarStore.shared.restore(log: { collector.add($0) }); return .success(()) }
            catch { collector.add("[Ошибка] " + error.localizedDescription); return .failure(error) }
        }.value
        busy = false
        log = collector.snapshot
        switch result {
        case .success:
            config = FacetStatusBarConfig()
            applied = config
            FacetStatusBarStore.shared.removeSavedConfig()
            if FacetStatusBarStore.shared.usesArchive {
                offerRespring = false
                alertMessage = L("Архив статус-бара удалён. Сразу перезагрузи устройство без respring — иначе SpringBoard вернёт старую настройку из systemstatusd.", "Status bar archive removed. Reboot your device immediately without respringing — respringing causes SpringBoard to write the old override back from systemstatusd.")
            } else {
                offerRespring = true
                alertMessage = L("Статус-бар возвращён. Перезапусти SpringBoard, чтобы применить.", "Status bar restored. Refresh SpringBoard to apply.")
            }
        case .failure(let error):
            offerRespring = false
            alertMessage = L("Ошибка: ", "Failed: ") + error.localizedDescription
        }
    }

    func runDiagnostics() async {
        guard !busy else { return }
        busy = true
        busyTitle = L("Собираю диагностику…", "Running diagnostics…")
        diagnostics = await Task.detached { FacetStatusBarStore.shared.diagnostics() }.value
        busy = false
    }

    // MARK: - Presets

    func applyOldiPhonePreset() {
        config.cellularType = 6 // LTE
        config.batteryOn = true
        config.battery = 100
        config.hideBatteryIcon = false
        config.hideClock = false
        config.gsmOn = true
        config.gsmBars = 4
        config.secondaryGsmOn = false
        config.secondaryGsmBars = 4
        config.wifiOn = true
        config.wifiBars = 3
        config.time = ""
        config.timeOn = false
        log = [L("Выбран пресет «Как на старом iPhone»: LTE, процент батареи, полоски. Нажми «Применить».", "Preset “Like an old iPhone” selected: LTE, battery percentage, bars. Tap Apply.")]
    }

    func applyCarrierPreset(_ name: String) {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        config.carrierOn = true
        config.carrier = trimmed.isEmpty ? "NIME" : String(trimmed.prefix(64))
        log = [L("Выбран пресет «Свой оператор»: \(config.carrier). Нажми «Применить».", "Preset “Own carrier” selected: \(config.carrier). Tap Apply.")]
    }

    func resetFields() {
        config = FacetStatusBarConfig()
        log = [L("Поля сброшены. Это не меняет файл на диске — для возврата нажми «Вернуть оригинал».", "Fields reset. This does not change the file on disk — tap Restore original to undo.")]
    }
}

final class FacetLineCollector: @unchecked Sendable {
    private let lock = NSLock()
    private var lines: [String] = []
    func add(_ line: String) {
        lock.lock(); lines.append(line); lock.unlock()
    }
    var snapshot: [String] {
        lock.lock(); defer { lock.unlock() }; return lines
    }
}
