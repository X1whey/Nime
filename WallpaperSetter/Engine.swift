import Foundation

/// Результат попытки получить доступ к пути через hotd0g.
struct GrantOutcome {
    var ok: Bool
    var resolvedPath: String
    var tokenClass: String
    var handle: Int64
    var detail: String
}

/// Тонкая обёртка над C-шимом hotd0g (Hotd0gShim.m).
enum Engine {

    private(set) static var connected = false

    static func setLogHandler(_ handler: @escaping (String) -> Void) {
        hd_set_logger { line in handler(line ?? "") }
    }

    @discardableResult
    static func connect() -> (ok: Bool, detail: String) {
        let d = asDict(hd_connect())
        connected = bool(d["ok"])
        if connected {
            let real = bool(d["protocolReal"])
            let control = d["control"] as? String ?? "?"
            return (true, "канал открыт (\(real ? "реальный протокол" : "локальный протокол")), контроль: \(control)")
        }
        if hd_kamui_has_app_group() {
            return (true, "legacy VoiceShortcuts helper не ответил; доступ к контейнеру будет пробоваться через KAMUI class-7 App Group")
        }
        return (false, d["error"] as? String ?? "сервис не ответил")
    }

    /// Прямой маршрут: bookmarked path -> sandbox extension.
    static func grant(path: String) -> GrantOutcome {
        let d = asDict(hd_grant(path))
        return GrantOutcome(
            ok: bool(d["ok"]),
            resolvedPath: d["resolvedPath"] as? String ?? path,
            tokenClass: d["tokenClass"] as? String ?? "none",
            handle: (d["handle"] as? NSNumber)?.int64Value ?? -1,
            detail: d["error"] as? String ?? (d["stage"] as? String ?? "")
        )
    }

    static func releaseGrant(handle: Int64) {
        guard handle >= 0 else { return }
        _ = hd_release_scope(handle)
    }

    /// Маршрут через LocalStorage + inode: работает там, где путь нельзя даже stat-нуть.
    static func grantByInode(path: String) -> GrantOutcome {
        let d = asDict(hd_fid_grant(path))
        return GrantOutcome(
            ok: bool(d["ok"]),
            resolvedPath: d["resolved"] as? String ?? path,
            tokenClass: d["tokenClass"] as? String ?? "none",
            handle: 0,
            detail: d["detail"] as? String ?? (d["stage"] as? String ?? "")
        )
    }

    static func openPosterBoard() -> Bool {
        hd_open_posterboard()
    }

    static var hasKamuiAppGroup: Bool {
        hd_kamui_has_app_group()
    }

    static func kamuiGrant(path: String) -> GrantOutcome {
        var resolved: NSString?
        var detail: NSString?
        var handle: Int64 = -1
        let ok = hd_kamui_grant(path, &resolved, &handle, &detail)
        return GrantOutcome(ok: ok,
                            resolvedPath: resolved as String? ?? path,
                            tokenClass: ok ? "MCM class-7 App Group" : "none",
                            handle: handle,
                            detail: detail as String? ?? "class-7 grant failed")
    }

    static func endKamuiGrant(handle: Int64) {
        hd_kamui_end(handle)
    }

    static func inodeSweep(maxInodes: UInt64 = 1_200_000, seconds: Double = 10) -> [[String: Any]] {
        let result = asDict(hd_inode_sweep(maxInodes, seconds))
        return result["paths"] as? [[String: Any]] ?? []
    }

    static func entries(at path: String) -> [String] {
        let d = asDict(hd_list(path))
        let list = d["entries"] as? [[AnyHashable: Any]] ?? []
        return list.compactMap { $0["name"] as? String }
    }
}

// MARK: - helpers

func asDict(_ value: Any?) -> [String: Any] {
    if let d = value as? [String: Any] { return d }
    if let d = value as? [AnyHashable: Any] {
        var out: [String: Any] = [:]
        for (k, v) in d { if let key = k as? String { out[key] = v } }
        return out
    }
    return [:]
}

func bool(_ value: Any?) -> Bool {
    if let b = value as? Bool { return b }
    if let n = value as? NSNumber { return n.boolValue }
    return false
}
