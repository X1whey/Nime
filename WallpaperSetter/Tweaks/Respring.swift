import Foundation
import Combine

/// Ordered ways to restart SpringBoard from the app sandbox.
enum RespringMethod: String, CaseIterable {
    case kill = "kill"
    case launchctl = "launchctl"
    case notify = "notify"

    var title: String {
        switch self {
        case .kill: return "SIGKILL / killall"
        case .launchctl: return "launchctl kickstart"
        case .notify: return "Darwin-уведомление"
        }
    }
}

/// One method attempt. `ok` means the call itself succeeded, not that SpringBoard
/// visibly restarted; the UI reports that limit.
struct RespringAttempt: Equatable {
    let method: RespringMethod
    let ok: Bool
    let detail: String
}

struct RespringReport: Equatable {
    let attempts: [RespringAttempt]
    let method: RespringMethod?
    let detail: String

    var ok: Bool { method != nil }

    /// First successful attempt in the order the shim tried them.
    static func select(from attempts: [RespringAttempt]) -> RespringReport {
        if let winner = attempts.first(where: { $0.ok }) {
            return RespringReport(attempts: attempts, method: winner.method, detail: winner.detail)
        }
        let summary = attempts.map { "\($0.method.title): \($0.detail)" }.joined(separator: "; ")
        return RespringReport(attempts: attempts, method: nil,
                              detail: summary.isEmpty ? "способ не найден" : summary)
    }

    static func failureFromShim(_ detail: String) -> RespringReport {
        RespringReport(attempts: [], method: nil, detail: detail.isEmpty ? "способ не найден" : detail)
    }

    var userMessage: String {
        guard let method else {
            return "Способ перезапуска рабочего стола не найден. Проверено: \(detail)."
        }
        if method == .notify {
            return "Отправлено системное уведомление для перезапуска (\(detail)). Система не подтверждает перезапуск: если экран не мигнул, этот способ не работает на этой iOS."
        }
        return "Команда перезапуска отправлена способом «\(method.title)» (\(detail)). Если экран не мигнул, способ не сработал на этой iOS."
    }
}

enum RespringService {
    /// Runs the shim attempts in order and parses the log-friendly result.
    static func perform() -> RespringReport {
        let dict = asDict(hd_respring())
        var attempts: [RespringAttempt] = []
        for case let raw as [AnyHashable: Any] in (dict["attempts"] as? [Any] ?? []) {
            let row = asDict(raw)
            guard let name = row["method"] as? String,
                  let method = RespringMethod(rawValue: name) else { continue }
            attempts.append(RespringAttempt(method: method,
                                            ok: bool(row["ok"]),
                                            detail: row["detail"] as? String ?? ""))
        }
        if !attempts.isEmpty {
            let selected = RespringReport.select(from: attempts)
            // The shim already stops on the first success; keep its detail when present.
            if selected.ok {
                return RespringReport(attempts: attempts, method: selected.method,
                                      detail: selected.detail)
            }
            return selected
        }
        return .failureFromShim(dict["detail"] as? String ?? "")
    }
}

/// UI state for the "Перезапустить рабочий стол" button. A restart runs only
/// after an explicit confirmation dialog.
final class RespringModel: ObservableObject {
    @Published var showConfirmation = false
    @Published private(set) var busy = false
    @Published var message: String?
    @Published var messageIsError = false

    private let performer: () -> RespringReport

    init(performer: @escaping () -> RespringReport = RespringService.perform) {
        self.performer = performer
    }

    func requestConfirmation() {
        guard !busy else { return }
        message = nil
        showConfirmation = true
    }

    func confirm() {
        guard showConfirmation, !busy else { return }
        showConfirmation = false
        busy = true
        message = nil
        let performer = self.performer
        DispatchQueue.global(qos: .userInitiated).async {
            let report = performer()
            DispatchQueue.main.async {
                self.busy = false
                self.message = report.userMessage
                self.messageIsError = !report.ok
                TweakOperationLog.shared.append("Рабочий стол: \(report.userMessage)")
            }
        }
    }

    func cancel() {
        showConfirmation = false
    }
}
