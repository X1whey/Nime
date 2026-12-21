import Foundation
import Network
import UIKit

// MARK: - State

enum WiFiShareState: Equatable {
    case stopped
    case starting
    case running(port: UInt16)
    case failed(String)
}

struct WiFiShareEvent: Identifiable {
    let id = UUID()
    let timestamp = Date()
    let message: String
    let isError: Bool
}

// MARK: - Model

@MainActor
final class WiFiShareModel: ObservableObject {
    @Published var state: WiFiShareState = .stopped
    @Published var wifiIP: String? = nil
    @Published var shareURL: String? = nil
    @Published var selectedFolder: URL? = nil
    @Published var selectedFolderName: String = ""
    @Published var errorMessage: String? = nil
    @Published var events: [WiFiShareEvent] = []

    private var engine: WiFiShareEngine? = nil

    func selectFolder(_ url: URL) {
        selectedFolder = url
        selectedFolderName = url.lastPathComponent
    }

    func start() {
        guard let folder = selectedFolder else {
            errorMessage = L("Сначала выбери папку", "Choose a folder first")
            return
        }
        stop()
        errorMessage = nil
        wifiIP = WiFiShareEngine.wifiIPv4Address()
        guard let ip = wifiIP, !ip.isEmpty else {
            errorMessage = L("Не найден IP Wi-Fi", "No Wi-Fi IP found")
            state = .failed(L("Нет Wi-Fi подключения", "No Wi-Fi connection"))
            return
        }
        state = .starting
        let eng = WiFiShareEngine(rootURL: folder, port: 8080) { [weak self] newState in
            Task { @MainActor in
                guard let self else { return }
                self.state = newState
                if case .running(let port) = newState {
                    self.shareURL = "http://\(ip):\(port)"
                    self.appendEvent(L("Сервер запущен на порту \(port)", "Server listening on port \(port)"), isError: false)
                } else if case .failed(let msg) = newState {
                    self.errorMessage = msg
                    self.appendEvent(msg, isError: true)
                }
            }
        }
        self.engine = eng
        eng.start()
    }

    func stop() {
        engine?.stop()
        engine = nil
        if state != .stopped {
            state = .stopped
        }
        shareURL = nil
        UIApplication.shared.isIdleTimerDisabled = false
    }

    func appendEvent(_ message: String, isError: Bool) {
        events.insert(WiFiShareEvent(message: message, isError: isError), at: 0)
        if events.count > 40 {
            events = Array(events.prefix(40))
        }
    }

    var isRunning: Bool {
        if case .running = state { return true }
        return false
    }
}

// MARK: - Engine

private final class WiFiShareEngine: @unchecked Sendable {
    let rootURL: URL
    let preferredPort: UInt16 = 8080
    let queue = DispatchQueue(label: "com.nime.wifishare", qos: .userInitiated)
    private let stateLock = NSLock()
    private var listener: NWListener? = nil
    private var stopped = false
    private var onStateChange: (WiFiShareState) -> Void

    init(rootURL: URL, port: UInt16, onStateChange: @escaping (WiFiShareState) -> Void) {
        self.rootURL = rootURL.standardizedFileURL
        self.onStateChange = onStateChange
    }

    func start() {
        queue.async { [weak self] in
            guard let self, !self.isStopped else { return }
            self.startListener(port: NWEndpoint.Port(rawValue: self.preferredPort))
        }
    }

    func stop() {
        stateLock.lock()
        guard !stopped else { stateLock.unlock(); return }
        stopped = true
        let l = listener
        listener = nil
        stateLock.unlock()
        l?.cancel()
        DispatchQueue.main.async {
            UIApplication.shared.isIdleTimerDisabled = false
        }
    }

    private var isStopped: Bool {
        stateLock.lock()
        defer { stateLock.unlock() }
        return stopped
    }

    private func startListener(port: NWEndpoint.Port?) {
        guard !isStopped else { return }
        do {
            let params = NWParameters.tcp
            params.allowLocalEndpointReuse = true
            let newListener: NWListener
            if let port {
                newListener = try NWListener(using: params, on: port)
            } else {
                newListener = try NWListener(using: params)
            }
            stateLock.lock()
            listener = newListener
            stateLock.unlock()

            newListener.stateUpdateHandler = { [weak self, weak newListener] newState in
                guard let self, let newListener else { return }
                guard !self.isStopped else { newListener.cancel(); return }
                switch newState {
                case .ready:
                    let boundPort = newListener.port?.rawValue ?? self.preferredPort
                    self.onStateChange(.running(port: boundPort))
                case .failed(let error):
                    newListener.cancel()
                    if port != nil {
                        self.startListener(port: nil)
                    } else {
                        self.onStateChange(.failed(error.localizedDescription))
                    }
                case .cancelled:
                    break
                default:
                    break
                }
            }

            newListener.newConnectionHandler = { [weak self] connection in
                guard let self, !self.isStopped else { connection.cancel(); return }
                let session = ConnectionHandler(connection: connection, rootURL: self.rootURL, queue: self.queue)
                session.start()
            }

            newListener.start(queue: queue)
        } catch {
            if port != nil {
                startListener(port: nil)
            } else {
                onStateChange(.failed(error.localizedDescription))
            }
        }
    }
}

// MARK: - Connection Handler

private final class ConnectionHandler: @unchecked Sendable {
    let connection: NWConnection
    let rootURL: URL
    let queue: DispatchQueue

    init(connection: NWConnection, rootURL: URL, queue: DispatchQueue) {
        self.connection = connection
        self.rootURL = rootURL
        self.queue = queue
    }

    func start() {
        connection.stateUpdateHandler = { [weak self] state in
            guard let self else { return }
            switch state {
            case .ready:
                self.receiveRequest()
            case .failed, .cancelled:
                self.connection.cancel()
            default:
                break
            }
        }
        connection.start(queue: queue)
    }

    private func receiveRequest() {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 65536) { [weak self] data, _, isComplete, error in
            guard let self else { return }
            if let error {
                self.connection.cancel()
                return
            }
            guard let data, !data.isEmpty else {
                if isComplete { self.connection.cancel() }
                return
            }
            self.handleRequest(data)
        }
    }

    private func handleRequest(_ data: Data) {
        guard let requestText = String(data: data, encoding: .utf8) else {
            sendResponse(status: 400, body: "Bad Request")
            return
        }
        let lines = requestText.split(separator: "\r\n", omittingEmptySubsequences: false)
        guard let requestLine = lines.first else {
            sendResponse(status: 400, body: "Bad Request")
            return
        }
        let parts = requestLine.split(separator: " ")
        guard parts.count >= 2 else {
            sendResponse(status: 400, body: "Bad Request")
            return
        }
        let method = String(parts[0])
        let path = String(parts[1])

        // Parse headers
        var headers: [String: String] = [:]
        var headerEnd = 0
        for (i, line) in lines.enumerated() {
            if i == 0 { continue }
            if line.isEmpty {
                headerEnd = i
                break
            }
            let kv = line.split(separator: ":", maxSplits: 1)
            if kv.count == 2 {
                headers[String(kv[0]).lowercased().trimmingCharacters(in: .whitespaces)] = String(kv[1]).trimmingCharacters(in: .whitespaces)
            }
        }

        // Handle routes
        if method == "GET" {
            if path == "/" || path == "/index.html" {
                serveFileList(path: "/")
            } else if path.hasPrefix("/download/") {
                let fileName = String(path.dropFirst("/download/".count)).removingPercentEncoding ?? ""
                serveFile(fileName: fileName)
            } else {
                sendResponse(status: 404, body: "Not Found")
            }
        } else if method == "POST" && path == "/upload" {
            // Handle multipart upload - simplified: save raw body
            handleUpload(headers: headers, bodyData: data, headerEnd: headerEnd, lines: lines)
        } else {
            sendResponse(status: 405, body: "Method Not Allowed")
        }
    }

    private func serveFileList(path: String) {
        let fm = FileManager.default
        let items = (try? fm.contentsOfDirectory(at: rootURL, includingPropertiesForKeys: [.fileSizeKey, .contentModificationDateKey])) ?? []
        var html = "<!DOCTYPE html><html><head><meta charset=\"utf-8\"><meta name=\"viewport\" content=\"width=device-width,initial-scale=1\"><title>Nime Wi-Fi Share</title><style>body{font-family:-apple-system,sans-serif;margin:20px;background:#1a1a2e;color:#eee}h1{color:#fff}a{color:#64b5f6;text-decoration:none}a:hover{text-decoration:underline}.file{padding:8px 0;border-bottom:1px solid #333}.upload{margin:20px 0;padding:20px;border:2px dashed #555;border-radius:10px}</style></head><body>"
        html += "<h1>Nime Wi-Fi Share</h1>"
        html += "<p>Folder: \(escapeHTML(rootURL.lastPathComponent))</p>"
        html += "<div class=\"upload\"><form method=\"post\" action=\"/upload\" enctype=\"multipart/form-data\"><input type=\"file\" name=\"file\" multiple><button type=\"submit\">Upload</button></form></div>"
        html += "<h2>Files</h2>"
        for item in items.sorted(by: { $0.lastPathComponent < $1.lastPathComponent }) {
            let name = item.lastPathComponent
            let isDir = (try? item.resourceValues(forKeys: [.isDirectoryKey]))?.isDirectory ?? false
            if isDir {
                html += "<div class=\"file\">📁 \(escapeHTML(name))/</div>"
            } else {
                html += "<div class=\"file\">📄 <a href=\"/download/\(name.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? name)\">\(escapeHTML(name))</a></div>"
            }
        }
        if items.isEmpty {
            html += "<p>No files</p>"
        }
        html += "</body></html>"
        sendResponse(status: 200, contentType: "text/html; charset=utf-8", body: html)
    }

    private func serveFile(fileName: String) {
        let fileURL = rootURL.appendingPathComponent(fileName)
        // Security: ensure within root
        let resolved = fileURL.standardizedFileURL.path
        guard resolved.hasPrefix(rootURL.standardizedFileURL.path) else {
            sendResponse(status: 403, body: "Forbidden")
            return
        }
        guard FileManager.default.fileExists(atPath: fileURL.path),
              let data = try? Data(contentsOf: fileURL) else {
            sendResponse(status: 404, body: "Not Found")
            return
        }
        let mime = mimeType(for: fileURL.pathExtension)
        sendResponse(status: 200, contentType: mime, bodyData: data, extraHeaders: "Content-Disposition: attachment; filename=\"\(fileName)\"\r\n")
    }

    private func handleUpload(headers: [String: String], bodyData: Data, headerEnd: Int, lines: [Substring]) {
        // Simple upload: look for file content in multipart body
        // For simplicity, save the entire body as a file if Content-Disposition present
        // This is a basic implementation
        guard let contentType = headers["content-type"], contentType.contains("multipart/form-data") else {
            sendResponse(status: 400, body: "Expected multipart/form-data")
            return
        }
        // Extract boundary
        guard let boundaryRange = contentType.range(of: "boundary=") else {
            sendResponse(status: 400, body: "No boundary")
            return
        }
        let boundary = String(contentType[boundaryRange.upperBound...]).trimmingCharacters(in: .whitespaces)
        let boundaryData = "--\(boundary)".data(using: .utf8)!
        let endBoundary = "--\(boundary)--".data(using: .utf8)!

        // Find file part
        guard let bodyStart = findBodyStart(in: bodyData, headerEnd: headerEnd) else {
            sendResponse(status: 400, body: "No body")
            return
        }
        let body = bodyData.subdata(in: bodyStart..<bodyData.count)

        // Split by boundary
        var parts: [Data] = []
        var searchRange = body.startIndex..<body.endIndex
        while let range = body.range(of: boundaryData, in: searchRange) {
            if searchRange.lowerBound < range.lowerBound {
                parts.append(body.subdata(in: searchRange.lowerBound..<range.lowerBound))
            }
            searchRange = range.upperBound..<body.endIndex
        }
        if searchRange.lowerBound < body.endIndex {
            parts.append(body.subdata(in: searchRange.lowerBound..<body.endIndex))
        }

        var savedCount = 0
        for part in parts {
            // Parse part headers
            guard let partStr = String(data: part, encoding: .utf8) ?? String(data: part, encoding: .ascii) else { continue }
            let partLines = partStr.split(separator: "\r\n", omittingEmptySubsequences: false)
            var partHeaders: [String: String] = [:]
            var partHeaderEnd = 0
            for (i, line) in partLines.enumerated() {
                if line.isEmpty { partHeaderEnd = i; break }
                let kv = line.split(separator: ":", maxSplits: 1)
                if kv.count == 2 {
                    partHeaders[String(kv[0]).lowercased().trimmingCharacters(in: .whitespaces)] = String(kv[1]).trimmingCharacters(in: .whitespaces)
                }
            }
            guard let cd = partHeaders["content-disposition"], cd.contains("filename=") else { continue }
            // Extract filename
            var fileName = ""
            if let fnRange = cd.range(of: "filename=\"") {
                let start = fnRange.upperBound
                if let endRange = cd[start...].range(of: "\"") {
                    fileName = String(cd[start..<endRange.lowerBound])
                }
            }
            if fileName.isEmpty { continue }
            // Extract file data (after blank line in part)
            let headerStr = partLines.prefix(partHeaderEnd + 1).joined(separator: "\r\n")
            let headerData = (headerStr + "\r\n").data(using: .utf8)!
            // Find the data after headers
            if let dataRange = part.range(of: "\r\n\r\n".data(using: .utf8)!) {
                let fileData = part.subdata(in: dataRange.upperBound..<part.count)
                // Remove trailing boundary marker
                var cleanData = fileData
                if let trailingRange = cleanData.range(of: "\r\n".data(using: .utf8)!) {
                    // trim trailing \r\n before boundary
                    cleanData = cleanData.subdata(in: 0..<trailingRange.lowerBound)
                }
                let destURL = nonCollidingURL(in: rootURL, desiredName: fileName)
                do {
                    try cleanData.write(to: destURL, options: .atomic)
                    savedCount += 1
                } catch {
                    // ignore individual errors
                }
            }
        }

        if savedCount > 0 {
            sendResponse(status: 200, body: "Uploaded \(savedCount) file(s). <a href=\"/\">Back</a>")
        } else {
            sendResponse(status: 400, body: "No files uploaded")
        }
    }

    private func findBodyStart(in data: Data, headerEnd: Int) -> Int? {
        // Find \r\n\r\n
        let separator = "\r\n\r\n".data(using: .utf8)!
        if let range = data.range(of: separator) {
            return range.upperBound
        }
        return nil
    }

    private func nonCollidingURL(in directory: URL, desiredName: String) -> URL {
        let initial = directory.appendingPathComponent(desiredName)
        if !FileManager.default.fileExists(atPath: initial.path) {
            return initial
        }
        let ext = (desiredName as NSString).pathExtension
        let stem = ext.isEmpty ? desiredName : (desiredName as NSString).deletingPathExtension
        var index = 2
        while true {
            let candidateName = ext.isEmpty ? "\(stem) \(index)" : "\(stem) \(index).\(ext)"
            let candidate = directory.appendingPathComponent(candidateName)
            if !FileManager.default.fileExists(atPath: candidate.path) {
                return candidate
            }
            index += 1
        }
    }

    private func sendResponse(status: Int, contentType: String = "text/plain; charset=utf-8", body: String = "", bodyData: Data? = nil, extraHeaders: String = "") {
        let statusText: String
        switch status {
        case 200: statusText = "OK"
        case 400: statusText = "Bad Request"
        case 403: statusText = "Forbidden"
        case 404: statusText = "Not Found"
        case 405: statusText = "Method Not Allowed"
        default: statusText = "Error"
        }
        let data = bodyData ?? body.data(using: .utf8) ?? Data()
        var headers = "HTTP/1.1 \(status) \(statusText)\r\n"
        headers += "Content-Type: \(contentType)\r\n"
        headers += "Content-Length: \(data.count)\r\n"
        headers += "Connection: close\r\n"
        headers += extraHeaders
        headers += "\r\n"
        var responseData = headers.data(using: .utf8)!
        responseData.append(data)
        connection.send(content: responseData, completion: .contentProcessed { [weak self] _ in
            self?.connection.cancel()
        })
    }

    private func escapeHTML(_ s: String) -> String {
        s.replacingOccurrences(of: "&", with: "&amp;")
         .replacingOccurrences(of: "<", with: "&lt;")
         .replacingOccurrences(of: ">", with: "&gt;")
         .replacingOccurrences(of: "\"", with: "&quot;")
    }

    private func mimeType(for ext: String) -> String {
        switch ext.lowercased() {
        case "html", "htm": return "text/html"
        case "jpg", "jpeg": return "image/jpeg"
        case "png": return "image/png"
        case "gif": return "image/gif"
        case "pdf": return "application/pdf"
        case "zip": return "application/zip"
        case "mp4": return "video/mp4"
        case "mp3": return "audio/mpeg"
        case "txt": return "text/plain"
        case "json": return "application/json"
        default: return "application/octet-stream"
        }
    }
}

// MARK: - Network helpers

extension WiFiShareEngine {
    static func wifiIPv4Address() -> String? {
        var ifaddr: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&ifaddr) == 0, let firstAddr = ifaddr else { return nil }
        defer { freeifaddrs(ifaddr) }

        var en0IP: String?
        var fallbackIP: String?

        var ptr: UnsafeMutablePointer<ifaddrs>? = firstAddr
        while let interface = ptr?.pointee {
            defer { ptr = interface.ifa_next }
            let flags = Int32(interface.ifa_flags)
            let isUp = (flags & IFF_UP) != 0
            let isRunning = (flags & IFF_RUNNING) != 0
            let isLoopback = (flags & IFF_LOOPBACK) != 0
            guard isUp, isRunning, !isLoopback,
                  let addr = interface.ifa_addr,
                  addr.pointee.sa_family == UInt8(AF_INET) else { continue }
            let name = String(cString: interface.ifa_name)
            var hostBuffer = [CChar](repeating: 0, count: Int(NI_MAXHOST))
            let rc = getnameinfo(addr, socklen_t(addr.pointee.sa_len), &hostBuffer, socklen_t(hostBuffer.count), nil, 0, NI_NUMERICHOST)
            guard rc == 0 else { continue }
            let ip = String(cString: hostBuffer)
            guard !ip.isEmpty, !ip.hasPrefix("169.254.") else { continue }
            if name == "en0" {
                en0IP = ip
                break
            } else if fallbackIP == nil && (name.hasPrefix("en") || name.hasPrefix("bridge")) {
                fallbackIP = ip
            }
        }
        return en0IP ?? fallbackIP
    }
}
