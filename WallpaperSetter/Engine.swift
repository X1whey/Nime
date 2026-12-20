import Foundation

/// Результат попытки получить доступ к пути через hotd0g.
struct GrantOutcome {
    var ok: Bool
    var inode: Int
    var resolvedPath: String
    var tokenClass: String
    var handle: Int64
    var detail: String
    var stage: String
    var provider: String
}

/// Результат read-only проверки каталога. Ошибка listing не смешивается с пустым каталогом.
struct DirectoryInspection {
    var entries: [String]
    var listOK: Bool
    var complete: Bool
    var listErrno: Int
    var statusErrno: Int
    var exists: Bool
    var isDirectory: Bool
    var readable: Bool
    var writable: Bool

    var entryCount: Int { listOK ? entries.count : -1 }
}

/// Bundle id read from a data container (xattr or container metadata plist).
struct ContainerIdentity {
    var path: String
    var uuid: String
    var identifier: String
    var source: String
    var detail: String
}

/// Тонкая обёртка над C-шимом hotd0g (Hotd0gShim.m).
enum Engine {

    private(set) static var connected = false
    private static var logHandler: ((String) -> Void)?

    static func setLogHandler(_ handler: @escaping (String) -> Void) {
        logHandler = handler
        hd_set_logger { line in handler(line ?? "") }
    }

    /// Structured operational diagnostics. Never pass bookmark bytes or extension tokens here.
    static func diagnostic(_ message: String) {
        logHandler?(singleLine(message))
    }

    @discardableResult
    static func connect() -> (ok: Bool, detail: String) {
        let d = asDict(hd_connect())
        connected = bool(d["ok"])
        let gotProxy = bool(d["gotProxy"])
        if connected {
            let real = bool(d["protocolReal"])
            let control = d["control"] as? String ?? "?"
            let detail = "канал открыт (\(real ? "реальный протокол" : "локальный протокол")), контроль: \(control)"
            diagnostic("hotd0g connect gotProxy=\(gotProxy) control reply=\(control)")
            return (true, detail)
        }
        let detail = d["error"] as? String ?? "сервис не ответил"
        diagnostic("hotd0g connect gotProxy=\(gotProxy) control reply=\(detail)")
        return (false, detail)
    }

    /// Запускает поиск carrier-закладки и возвращает её состояние.
    static func prepareCarrier() -> (source: String, fpid: Bool) {
        let d = asDict(hd_prepare_carrier())
        return (d["source"] as? String ?? "none", bool(d["fpid"]))
    }

    /// Забывает кэшированную carrier-закладку и принуждает повторный поиск.
    static func clearCarrier() -> (ok: Bool, detail: String) {
        let d = asDict(hd_clear_carrier())
        return (bool(d["ok"]), d["error"] as? String ?? "")
    }

    /// Принимает bookmark, выбранный пользователем в пикере, проверяет fpid и делает его carrier.
    static func setCarrierBookmark(_ data: Data) -> (ok: Bool, source: String, detail: String) {
        let d = asDict(hd_set_carrier_bookmark(data as NSData))
        return (bool(d["ok"]), d["source"] as? String ?? "none",
                d["error"] as? String ?? "")
    }

    /// Состояние carrier-закладки: имя сработавшего источника и наличие fpid.
    static func carrierStatus() -> (source: String, fpid: Bool) {
        let d = asDict(hd_carrier_status())
        return (d["source"] as? String ?? "none", bool(d["fpid"]))
    }

    /// Прямой маршрут: bookmarked path -> sandbox extension.
    static func grant(path: String) -> GrantOutcome {
        outcome(asDict(hd_grant(path)), requestedPath: path, route: "bookmark",
                resolvedKeys: ["resolvedPath"], detailKeys: ["error", "detail"])
    }

    /// Маршрут SwissKnife: Mobile Documents → Library → Caches.
    static func grantLibraryRoute(path: String) -> GrantOutcome {
        outcome(asDict(hd_grant_library_route(path)), requestedPath: path, route: "mobile-documents-library",
                resolvedKeys: ["resolvedPath"], detailKeys: ["detail", "error"])
    }

    /// Маршрут PhotosFileProvider: relative traversal item -> expected path.
    static func grantPhotosTraversal(item: String, expectedPath: String) -> GrantOutcome {
        outcome(asDict(hd_photos_traversal(item, expectedPath)), requestedPath: expectedPath, route: "photos-traversal",
                resolvedKeys: ["standardizedResolvedPath", "resolved", "url", "path"], detailKeys: ["error", "detail"])
    }

    /// Маршрут через LocalStorage + inode: работает там, где путь нельзя даже stat-нуть.
    static func grantByInode(path: String) -> GrantOutcome {
        let d = asDict(hd_fid_grant(path))
        let ino = (d["ino"] as? NSNumber)?.intValue ?? -1
        let carrierBlob = d["carrierBlob"] as? String ?? ""
        let carrierDomain = d["carrierDomain"] as? String ?? ""
        let provider = d["provider"] as? String ?? "com.apple.FileProvider.LocalStorage"
        let item = d["item"] as? String ?? "fid=\(ino)"
        let resolved = d["resolved"] as? String ?? d["path"] as? String ?? path
        diagnostic("hotd0g fid carrier blob=\(carrierBlob) domain=\(carrierDomain)")
        diagnostic("hotd0g fid forged provider=\(provider) item=\(item)")
        diagnostic("hotd0g fid path=\(path) inode=\(ino) stage=\(d["stage"] as? String ?? "?") resolved=\(resolved) tokenClass=\(d["tokenClass"] as? String ?? "none") writable=\(bool(d["writable"])) entries=\(d["entries"] ?? -1)")
        return outcome(d, requestedPath: path, route: "LocalStorage/fid",
                       resolvedKeys: ["resolved", "path"], detailKeys: ["detail", "error"])
    }

    private static func outcome(_ d: [String: Any], requestedPath: String, route: String,
                                resolvedKeys: [String], detailKeys: [String]) -> GrantOutcome {
        let stage = firstString(d, keys: ["stage", "state"], fallback: "unknown")
        var detail = firstString(d, keys: detailKeys, fallback: "")
        if detail.isEmpty { detail = stage }
        let result = GrantOutcome(
            ok: bool(d["ok"]),
            inode: (d["ino"] as? NSNumber)?.intValue ?? -1,
            resolvedPath: firstString(d, keys: resolvedKeys, fallback: requestedPath),
            tokenClass: d["tokenClass"] as? String ?? "none",
            handle: (d["handle"] as? NSNumber)?.int64Value ?? -1,
            detail: detail,
            stage: stage,
            provider: firstString(d, keys: ["provider"], fallback: "unspecified")
        )
        diagnostic("hotd0g grant route=\(route) stage=\(result.stage) path=\(requestedPath) resolved=\(result.resolvedPath) provider=\(result.provider) tokenClass=\(result.tokenClass) grant=\(result.handle >= 0 ? "held" : "none") result=\(result.ok ? "ok" : "error") detail=\(result.detail)")
        return result
    }

    static func openPosterBoard() -> Bool {
        hd_open_posterboard()
    }

    /// Restart SpringBoard through the hotd0g engine (sandbox extension via siriactionsd).
    /// ok means one of kill/launchctl/notify succeeded; kill is the confirmed restart.
    static func respring() -> (ok: Bool, method: String, detail: String) {
        let d = asDict(hd_respring())
        return (bool(d["ok"]), d["method"] as? String ?? "none",
                d["detail"] as? String ?? "")
    }

    @discardableResult
    static func releaseGrant(handle: Int64) -> Bool {
        guard handle >= 0 else { return true }
        let status = hd_release_grant(handle)
        diagnostic("hotd0g grant stage=release result=\(status == 0 ? "ok" : "error") status=\(status)")
        return status == 0
    }

    static func inodeSweep(maxInodes: UInt64 = 1_200_000, seconds: Double = 10) -> [[String: Any]] {
        let result = asDict(hd_inode_sweep(maxInodes, seconds))
        return result["paths"] as? [[String: Any]] ?? []
    }

    /// Reads bundle ids for data containers. Paths are hints from the inode sweep.
    static func containerIdentities(paths: [String]) -> [ContainerIdentity] {
        let raw = hd_container_identities(paths) as? [[AnyHashable: Any]] ?? []
        return raw.map { row in
            let d = asDict(row)
            return ContainerIdentity(
                path: d["path"] as? String ?? "",
                uuid: d["uuid"] as? String ?? "",
                identifier: d["identifier"] as? String ?? "",
                source: d["source"] as? String ?? "none",
                detail: d["detail"] as? String ?? ""
            )
        }
    }

    /// Performs only lstat/access/opendir/readdir operations; it never creates or changes files.
    static func inspectDirectory(at path: String) -> DirectoryInspection {
        let status = asDict(hd_status(path))
        let list = asDict(hd_list(path))
        var names: [String] = []
        for case let row as [AnyHashable: Any] in (list["entries"] as? [Any] ?? []) {
            if let name = row["name"] as? String { names.append(name) }
        }
        let result = DirectoryInspection(
            entries: names,
            listOK: bool(list["ok"]),
            complete: bool(list["complete"]),
            listErrno: (list["errnoValue"] as? NSNumber)?.intValue ?? 0,
            statusErrno: (status["errnoValue"] as? NSNumber)?.intValue ?? 0,
            exists: bool(status["exists"]),
            isDirectory: bool(status["isDir"]),
            readable: bool(status["readable"]),
            writable: bool(status["writable"])
        )
        diagnostic("hotd0g directory stage=inspect path=\(path) exists=\(result.exists) isDir=\(result.isDirectory) readable=\(result.readable) writable=\(result.writable) listOK=\(result.listOK) complete=\(result.complete) entries=\(result.entryCount) listErrno=\(result.listErrno) statusErrno=\(result.statusErrno)")
        return result
    }

    static func entries(at path: String) -> [String] {
        let d = asDict(hd_list(path))
        let list = d["entries"] as? [[AnyHashable: Any]] ?? []
        return list.compactMap { $0["name"] as? String }
    }

    private static func firstString(_ d: [String: Any], keys: [String], fallback: String) -> String {
        for key in keys {
            if let value = d[key] as? String, !value.isEmpty { return value }
        }
        return fallback
    }

    private static func singleLine(_ value: String) -> String {
        let flattened = value
            .replacingOccurrences(of: "\r", with: " ")
            .replacingOccurrences(of: "\n", with: " ")
        return String(flattened.prefix(1_200))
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
