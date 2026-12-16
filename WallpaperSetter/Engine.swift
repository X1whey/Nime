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

    /// Experimental PhotosFileProvider traversal; this shim supports only Media and Containers.
    static func grantByPhotos(path: String) -> GrantOutcome {
        outcome(asDict(hd_photos_grant(path)), requestedPath: path, route: "PhotosFileProvider",
                resolvedKeys: ["standardizedResolvedPath", "url", "resolved"],
                detailKeys: ["error", "detail"])
    }

    private static func outcome(_ d: [String: Any], requestedPath: String, route: String,
                                resolvedKeys: [String], detailKeys: [String]) -> GrantOutcome {
        let stage = firstString(d, keys: ["stage", "state"], fallback: "unknown")
        var detail = firstString(d, keys: detailKeys, fallback: "")
        if detail.isEmpty { detail = stage }
        let result = GrantOutcome(
            ok: bool(d["ok"]),
            inode: (d["ino"] as? NSNumber)?.intValue ?? -1,
            resolvedPath: firstString(d, key