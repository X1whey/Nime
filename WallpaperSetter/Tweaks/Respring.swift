import Foundation
import Combine
import UIKit
import Darwin
import SwiftUI

/// Ordered ways to restart SpringBoard from the app sandbox.
enum RespringMethod: String, CaseIterable, Identifiable {
    case hotd0g = "hotd0g"
    case neoSpring = "neoSpring"
    case fbsSystemService = "fbsSystemService"
    case notify = "notify"

    var id: String { rawValue }

    var title: String {
        switch self {
        case .hotd0g: return "Hotd0g (kill SpringBoard)"
        case .neoSpring: return "NeoSpring (WebKit)"
        case .fbsSystemService: return "FBSSystemService / SBSRelaunchAction"
        case .notify: return "Darwin notify"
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
        RespringReport(attempts: [], method: nil, detail: detail.isEmpty ? L("способ не найден", "no method found") : detail)
    }

    var userMessage: String {
        guard let method else {
            return L("Рабочий способ перезапуска рабочего стола на этой iOS не найден. Проверено: \(detail). Перезагрузи iPhone вручную — это нужно для применения изменений статус-бара, разрешения экрана и MobileGestalt.", "No working home screen restart method was found on this iOS. Tried: \(detail). Restart the iPhone manually — this is needed to apply status bar, screen resolution and MobileGestalt changes.")
        }
        switch method {
        case .hotd0g:
            return L("Перезапуск рабочего стола запущен через Hotd0g (\(detail)). Если экран не мигнул за 20 с, этот способ не сработал на этой iOS.", "Home screen restart started through Hotd0g (\(detail)). If the screen did not flash within 20 seconds, this method did not work on this iOS.")
        case .neoSpring:
            return L("NeoSpring запущен через WebKit (\(detail)). Это приём WebKit (утечка ресурсов), а не API перезапуска; он может сработать, а может нет. Если экран не мигнул за 20 с — перезагрузи iPhone вручную.", "NeoSpring started through WebKit (\(detail)). This is a WebKit resource-exhaustion trick, not a restart API; it may or may not work. If the screen did not flash within 20 seconds, restart the iPhone manually.")
        case .fbsSystemService:
            return L("Команда отправлена через FBSSystemService (\(detail)). Если экран не мигнул, способ не сработал на этой iOS.", "The command was sent through FBSSystemService (\(detail)). If the screen did not flash, this method did not work on this iOS.")
        case .notify:
            return L("Отправлены системные уведомления для перезапуска (\(detail)). Система не подтверждает перезапуск: если экран не мигнул, этот способ не работает на этой iOS.", "Restart system notifications were sent (\(detail)). The system does not confirm the restart: if the screen did not flash, this method does not work on this iOS.")
        }
    }
}

enum RespringService {
    private static let rtldDefault = UnsafeMutableRawPointer(bitPattern: -2)
    private static let objcMsgSendPtr: UnsafeMutableRawPointer? = dlsym(rtldDefault, "objc_msgSend")
    /// Runs the shim attempts in order and parses the log-friendly result.
    static func perform() -> RespringReport {
        perform([.neoSpring])
    }

    static func perform(_ methods: [RespringMethod]) -> RespringReport {
        var attempts: [RespringAttempt] = []
        for method in methods {
            let attempt = attempt(method)
            attempts.append(attempt)
            if attempt.ok { break }
        }
        return RespringReport.select(from: attempts)
    }

    static func perform(_ method: RespringMethod) -> RespringReport {
        RespringReport.select(from: [attempt(method)])
    }

    /// Injectable runner for the hotd0g engine respring. Tests override it.
    static var hotd0gRunner: () -> (ok: Bool, method: String, detail: String) = {
        let result = Engine.respring()
        // notify_post always returns 0, but SpringBoard has no observer for these
        // names on iOS 27, so a notify-only "success" is a false positive.
        let ok = result.ok && result.method != "notify"
        return (ok, result.method, result.detail)
    }

    /// Injectable runner for the NeoSpring (WebKit) respring. Tests override it.
    static var neoSpringRunner: () -> (ok: Bool, detail: String) = {
        guard !Thread.isMainThread else {
            return (false, L("NeoSpring нельзя запускать на главном потоке", "NeoSpring cannot run on the main thread"))
        }
        let semaphore = DispatchSemaphore(value: 0)
        var ok = false
        var detail = "нет ответа"
        let runner = NeoSpringRunner()
        runner.run { success, message in
            ok = success
            detail = message
            semaphore.signal()
        }
        let waitResult = semaphore.wait(timeout: .now() + 25)
        if waitResult == .timedOut {
            return (false, L("NeoSpring не ответил за 25 с", "NeoSpring did not reply within 25 s"))
        }
        return (ok, detail.isEmpty ? "нет ответа" : detail)
    }

    private static func attempt(_ method: RespringMethod) -> RespringAttempt {
        switch method {
        case .hotd0g: return attemptHotd0g()
        case .neoSpring: return attemptNeoSpring()
        case .fbsSystemService: return attemptFBS()
        case .notify: return attemptNotify()
        }
    }

    private static func attemptHotd0g() -> RespringAttempt {
        let result = hotd0gRunner()
        let detail = result.detail.isEmpty ? result.method : "\(result.method): \(result.detail)"
        return RespringAttempt(method: .hotd0g, ok: result.ok, detail: detail)
    }

    private static func attemptFBS() -> RespringAttempt {
        guard let msgSendPtr = Self.objcMsgSendPtr else {
            return RespringAttempt(method: .fbsSystemService, ok: false,
                                  detail: L("objc_msgSend недоступен", "objc_msgSend is unavailable"))
        }
        _ = dlopen("/System/Library/PrivateFrameworks/FrontBoardServices.framework/FrontBoardServices", RTLD_NOW)
        _ = dlopen("/System/Library/PrivateFrameworks/SpringBoardServices.framework/SpringBoardServices", RTLD_NOW)
        guard let fbsClass = NSClassFromString("FBSSystemService"),
              let sbsClass = NSClassFromString("SBSRelaunchAction") else {
            return RespringAttempt(method: .fbsSystemService, ok: false,
                                  detail: L("FBSSystemService или SBSRelaunchAction недоступны", "FBSSystemService or SBSRelaunchAction is unavailable"))
        }
        let sharedSel = NSSelectorFromString("sharedService")
        let shared = unsafeBitCast(msgSendPtr,
            to: (@convention(c)(AnyClass, Selector) -> AnyObject?).self)(fbsClass, sharedSel)
        guard let shared else {
            return RespringAttempt(method: .fbsSystemService, ok: false,
                                  detail: L("FBSSystemService.sharedService недоступен", "FBSSystemService.sharedService is unavailable"))
        }
        let actionSel = NSSelectorFromString("actionWithReason:options:targetURL:")
        let action = unsafeBitCast(msgSendPtr,
            to: (@convention(c)(AnyClass, Selector, NSString, Int, AnyObject?) -> AnyObject?).self)(
                sbsClass, actionSel, "RestartRenderServer" as NSString, 4, nil)
        guard let action else {
            return RespringAttempt(method: .fbsSystemService, ok: false,
                                  detail: L("SBSRelaunchAction не создался", "SBSRelaunchAction was not created"))
        }
        let sendSel = NSSelectorFromString("sendActions:withResult:")
        var resultDescription = L("нет ответа", "no reply")
        let semaphore = DispatchSemaphore(value: 0)
        let resultBlock: @convention(block) (Any?) -> Void = { result in
            if let error = result as? NSError {
                resultDescription = L("ошибка \(error.domain) \(error.code): \(error.localizedDescription)", "error \(error.domain) \(error.code): \(error.localizedDescription)")
            } else if let result = result {
                resultDescription = L("ответ: \(result)", "reply: \(result)")
            } else {
                resultDescription = L("nil (без ошибки)", "nil (no error)")
            }
            semaphore.signal()
        }
        _ = unsafeBitCast(msgSendPtr,
            to: (@convention(c)(AnyObject, Selector, NSSet, AnyObject) -> Void).self)(
                shared, sendSel, NSSet(object: action), resultBlock as AnyObject)
        let waitResult = semaphore.wait(timeout: .now() + 5)
        if waitResult == .timedOut {
            resultDescription = L("таймаут 5 с (SpringBoard не ответил)", "5 s timeout (SpringBoard did not reply)")
        }
        // On iOS 27 an untrusted (sandboxed) client is not confirmed to restart SpringBoard.
        return RespringAttempt(method: .fbsSystemService, ok: false,
                              detail: L("FBSSystemService sendActions вызван; результат: \(resultDescription). На iOS 27 перезапуск не подтверждён (недоверенный клиент).", "FBSSystemService sendActions called; result: \(resultDescription). On iOS 27 the restart is not confirmed (untrusted client)."))
    }

    private static func attemptNotify() -> RespringAttempt {
        var symbol = dlsym(Self.rtldDefault, "notify_post")
        if symbol == nil {
            _ = dlopen("/usr/lib/libnotify.dylib", RTLD_NOW)
            symbol = dlsym(Self.rtldDefault, "notify_post")
        }
        guard let symbol else {
            return RespringAttempt(method: .notify, ok: false, detail: L("notify_post недоступен", "notify_post is unavailable"))
        }
        let post = unsafeBitCast(symbol, to: (@convention(c)(UnsafePointer<CChar>) -> Int32).self)
        let names = ["com.apple.uikit.respring",
                     "com.apple.springboard.respring",
                     "com.apple.springboard.relaunch"]
        var parts: [String] = []
        for name in names {
            errno = 0
            let rc = post(name)
            let e = errno
            parts.append("\(name)=\(rc) errno=\(e)")
        }
        // notify_post returns 0 even when no process observes the name; SpringBoard
        // has no observer for these names on iOS 27, so this never restarts it.
        return RespringAttempt(method: .notify, ok: false,
                              detail: parts.joined(separator: "; ") + L(" (на iOS 27 уведомления не перезапускают SpringBoard)", " (on iOS 27 notifications do not restart SpringBoard)"))
    }

    private static func attemptNeoSpring() -> RespringAttempt {
        let (ok, detail) = neoSpringRunner()
        return RespringAttempt(method: .neoSpring, ok: ok,
                               detail: detail.isEmpty ? "нет ответа" : detail)
    }

    private static func asDict(_ value: Any?) -> [AnyHashable: Any] {
        value as? [AnyHashable: Any] ?? [:]
    }

    private static func bool(_ value: Any?) -> Bool {
        if let number = value as? NSNumber { return number.boolValue }
        if let boolValue = value as? Bool { return boolValue }
        return false
    }
}

final class NeoSpringRunner {
    private var overlay: UIWindow?
    private var finished = false
    private var timeoutWork: DispatchWorkItem?
    private var completion: ((Bool, String) -> Void)?

    func run(completion: @escaping (Bool, String) -> Void) {
        self.completion = completion
        DispatchQueue.main.async { self.present() }
    }

    private func present() {
        guard let scene = UIApplication.shared.connectedScenes
                .compactMap({ $0 as? UIWindowScene }).first,
              let window = scene.windows.first(where: { $0.isKeyWindow }) ?? scene.windows.first else {
            finish(false, "нет key window")
            return
        }
        let overlay = UIWindow(frame: window.bounds)
        overlay.windowScene = scene
        overlay.windowLevel = .alert + 1
        overlay.backgroundColor = .black
        let controller = UIHostingController(rootView: NeoSpringOverlayView(
            started: { [weak self] in self?.started() },
            failed: { [weak self] in self?.finish(false, "WebKit не смог запустить NeoSpring") }
        ))
        overlay.rootViewController = controller
        overlay.makeKeyAndVisible()
        self.overlay = overlay

        let work = DispatchWorkItem { [weak self] in
            self?.finish(false, "NeoSpring не привёл к перезапуску за 20 с")
        }
        timeoutWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 20, execute: work)
    }

    private func started() {
        // The WebView started the payload. Wait for the 20 s timeout or a restart.
    }

    private func finish(_ ok: Bool, _ detail: String) {
        guard !finished else { return }
        finished = true
        timeoutWork?.cancel()
        DispatchQueue.main.async { [weak self] in
            self?.overlay?.isHidden = true
            self?.overlay = nil
        }
        completion?(ok, detail)
    }
}

/// UI state for the "Перезапустить рабочий стол" button. A restart runs only
/// after an explicit confirmation dialog.
final class RespringModel: ObservableObject {
    @Published var showConfirmation = false
    @Published private(set) var busy = false
    @Published var message: String?
    @Published var messageIsError = false

    @Published var selectedMethod: RespringMethod = .neoSpring
    @Published var pendingMethod: RespringMethod?
    @Published var results: [RespringMethod: RespringAttempt] = [:]
    @Published var methodLog: [String] = []

    private let allPerformer: () -> RespringReport
    private let methodPerformer: (RespringMethod) -> RespringReport

    init(performer: @escaping () -> RespringReport = RespringService.perform,
         methodPerformer: @escaping (RespringMethod) -> RespringReport = RespringService.perform) {
        self.allPerformer = performer
        self.methodPerformer = methodPerformer
    }

    func requestConfirmation() {
        guard !busy else { return }
        pendingMethod = nil
        message = nil
        showConfirmation = true
    }

    func requestTest(_ method: RespringMethod) {
        guard !busy else { return }
        pendingMethod = method
        selectedMethod = method
        message = nil
        showConfirmation = true
    }

    func confirm() {
        guard showConfirmation, !busy else { return }
        showConfirmation = false
        let method = pendingMethod
        pendingMethod = nil
        busy = true
        message = nil
        let methodPerformer = self.methodPerformer
        let allPerformer = self.allPerformer
        DispatchQueue.global(qos: .userInitiated).async {
            let report: RespringReport
            if let method {
                report = methodPerformer(method)
            } else {
                report = allPerformer()
            }
            DispatchQueue.main.async {
                self.busy = false
                self.message = report.userMessage
                self.messageIsError = !report.ok
                if let method, let attempt = report.attempts.first {
                    self.results[method] = attempt
                    self.methodLog.append("\(method.title): \(attempt.detail)")
                }
                TweakOperationLog.shared.append("Рабочий стол: \(report.userMessage)")
            }
        }
    }

    func cancel() {
        showConfirmation = false
        pendingMethod = nil
    }
}
