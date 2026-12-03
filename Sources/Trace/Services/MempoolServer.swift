import Foundation
import Network

enum MempoolServerError: LocalizedError {
    case missingResources
    case failedToStart(String)

    var errorDescription: String? {
        let lang = AppSettings.shared.languageSnapshot()
        switch self {
        case .missingResources:
            return L10n.pick(lang, zh: "未找到内置的时间链静态页面资源。", en: "Bundled Timeline web resources are missing.")
        case .failedToStart(let reason):
            return L10n.pick(lang, zh: "本地时间链服务启动失败：\(reason)", en: "Failed to start local Timeline server: \(reason)")
        }
    }
}

/// Strictly 127.0.0.1 read-only lazy localhost HTTP server for viewing Trace Daily Notes.
final class MempoolServer {
    struct SourceItem: Codable, Equatable {
        let label: String
        let path: String
    }

    private struct SourcesResponse: Codable {
        let sources: [SourceItem]
        let defaultDir: String
    }

    private let settings: AppSettings
    private let preferredPort: NWEndpoint.Port
    private let resourcesDirectoryOverride: URL?
    private let queue = DispatchQueue(label: "com.trace.app.mempoolServer", qos: .userInitiated)
    private let fileManager: FileManager

    private var listener: NWListener?
    private var activePort: UInt16?
    private var isStarting = false
    private var pendingCompletions: [(Result<URL, Error>) -> Void] = []

    init(
        settings: AppSettings,
        preferredPort: NWEndpoint.Port = NWEndpoint.Port(rawValue: 3737)!,
        resourcesDirectory: URL? = nil,
        fileManager: FileManager = .default
    ) {
        self.settings = settings
        self.preferredPort = preferredPort
        self.resourcesDirectoryOverride = resourcesDirectory
        self.fileManager = fileManager
    }

    func ensureRunning(completion: @escaping (Result<URL, Error>) -> Void) {
        queue.async { [weak self] in
            guard let self else { return }

            if let port = self.activePort, self.listener != nil,
               let url = self.serverURL(port: port) {
                completion(.success(url))
                return
            }

            self.pendingCompletions.append(completion)
            guard !self.isStarting else { return }

            guard self.resolveResourcesDirectory() != nil else {
                self.finishStart(with: .failure(MempoolServerError.missingResources))
                return
            }

            self.isStarting = true
            self.startListener(on: self.preferredPort, allowEphemeralFallback: self.preferredPort != .any)
        }
    }

    func stop() {
        queue.async { [weak self] in
            guard let self else { return }
            self.listener?.stateUpdateHandler = nil
            self.listener?.newConnectionHandler = nil
            self.listener?.cancel()
            self.listener = nil
            self.activePort = nil
            self.isStarting = false
        }
    }

    // MARK: - Listener Lifecycle

    private func startListener(on port: NWEndpoint.Port, allowEphemeralFallback: Bool) {
        let params = NWParameters.tcp
        params.allowLocalEndpointReuse = true
        params.requiredLocalEndpoint = NWEndpoint.hostPort(host: .ipv4(.loopback), port: port)

        let newListener: NWListener
        do {
            newListener = try NWListener(using: params)
        } catch {
            if allowEphemeralFallback {
                startListener(on: .any, allowEphemeralFallback: false)
            } else {
                finishStart(with: .failure(MempoolServerError.failedToStart(error.localizedDescription)))
            }
            return
        }

        newListener.stateUpdateHandler = { [weak self] state in
            guard let self else { return }
            switch state {
            case .ready:
                guard let boundPort = newListener.port?.rawValue,
                      let url = self.serverURL(port: boundPort) else {
                    newListener.cancel()
                    self.finishStart(with: .failure(MempoolServerError.failedToStart("无法获取本地监听端口")))
                    return
                }
                self.activePort = boundPort
                self.isStarting = false
                self.finishStart(with: .success(url))

            case .failed(let error):
                newListener.stateUpdateHandler = nil
                newListener.newConnectionHandler = nil
                newListener.cancel()
                if self.listener === newListener {
                    self.listener = nil
                    self.activePort = nil
                }
                if self.isStarting, allowEphemeralFallback {
                    self.startListener(on: .any, allowEphemeralFallback: false)
                } else if self.isStarting {
                    self.finishStart(with: .failure(MempoolServerError.failedToStart(error.localizedDescription)))
                }

            case .cancelled:
                if self.listener === newListener {
                    self.listener = nil
                    self.activePort = nil
                }

            default:
                break
            }
        }

        newListener.newConnectionHandler = { [weak self] connection in
            self?.handleConnection(connection)
        }

        self.listener = newListener
        newListener.start(queue: queue)
    }

    private func finishStart(with result: Result<URL, Error>) {
        isStarting = false
        let callbacks = pendingCompletions
        pendingCompletions.removeAll()
        for callback in callbacks {
            callback(result)
        }
    }

    private func serverURL(port: UInt16) -> URL? {
        var components = URLComponents()
        components.scheme = "http"
        components.host = "127.0.0.1"
        components.port = Int(port)
        components.path = "/"
        if let dir = currentDailyFolderURL()?.path {
            components.queryItems = [URLQueryItem(name: "dir", value: dir)]
        }
        return components.url
    }

    // MARK: - Connection & HTTP/1.1 Handling

    private func handleConnection(_ connection: NWConnection) {
        connection.start(queue: queue)
        receiveHTTPRequest(on: connection, buffer: Data())
    }

    private func receiveHTTPRequest(on connection: NWConnection, buffer: Data) {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 16_384) { [weak self] data, _, isComplete, error in
            guard let self else {
                connection.cancel()
                return
            }

            if let error {
                _ = error
                connection.cancel()
                return
            }

            var accumulated = buffer
            if let data, !data.isEmpty {
                accumulated.append(data)
            }

            if accumulated.count > 32_768 {
                self.sendResponse(
                    on: connection,
                    status: "400 Bad Request",
                    contentType: "text/plain; charset=utf-8",
                    cacheControl: "no-store",
                    body: Data("Request headers too large".utf8),
                    headOnly: false
                )
                return
            }

            let delimiter = Data("\r\n\r\n".utf8)
            if let headerRange = accumulated.range(of: delimiter) {
                let headerData = accumulated[..<headerRange.lowerBound]
                self.routeRequest(headerData: headerData, on: connection)
                return
            }

            if isComplete {
                connection.cancel()
                return
            }

            self.receiveHTTPRequest(on: connection, buffer: accumulated)
        }
    }

    private func routeRequest(headerData: Data, on connection: NWConnection) {
        guard let headerString = String(data: headerData, encoding: .utf8) else {
            sendResponse(
                on: connection,
                status: "400 Bad Request",
                contentType: "text/plain; charset=utf-8",
                cacheControl: "no-store",
                body: Data("Malformed request".utf8),
                headOnly: false
            )
            return
        }

        let headerLines = headerString.components(separatedBy: "\r\n")
        guard let requestLine = headerLines.first else {
            sendResponse(
                on: connection,
                status: "400 Bad Request",
                contentType: "text/plain; charset=utf-8",
                cacheControl: "no-store",
                body: Data("Malformed request".utf8),
                headOnly: false
            )
            return
        }

        if let hostHeaderValue = Self.headerValue(named: "host", in: Array(headerLines.dropFirst())),
           !Self.isAllowedLoopbackHost(hostHeaderValue) {
            sendResponse(
                on: connection,
                status: "403 Forbidden",
                contentType: "text/plain; charset=utf-8",
                cacheControl: "no-store",
                body: Data("Forbidden host".utf8),
                headOnly: false
            )
            return
        }

        let parts = requestLine.split(separator: " ", omittingEmptySubsequences: true)
        guard parts.count >= 2 else {
            sendResponse(
                on: connection,
                status: "400 Bad Request",
                contentType: "text/plain; charset=utf-8",
                cacheControl: "no-store",
                body: Data("Malformed request line".utf8),
                headOnly: false
            )
            return
        }

        let method = String(parts[0]).uppercased()
        let rawTarget = String(parts[1])

        guard method == "GET" || method == "HEAD" else {
            sendResponse(
                on: connection,
                status: "405 Method Not Allowed",
                contentType: "text/plain; charset=utf-8",
                cacheControl: "no-store",
                body: Data("Read-only localhost server: only GET/HEAD supported".utf8),
                headOnly: false
            )
            return
        }

        let headOnly = (method == "HEAD")
        guard let components = URLComponents(string: rawTarget) else {
            sendResponse(
                on: connection,
                status: "400 Bad Request",
                contentType: "text/plain; charset=utf-8",
                cacheControl: "no-store",
                body: Data("Invalid URL".utf8),
                headOnly: headOnly
            )
            return
        }

        let path = components.path
        let query = Dictionary(
            (components.queryItems ?? []).map { ($0.name, $0.value ?? "") },
            uniquingKeysWith: { first, _ in first }
        )

        switch path {
        case "/", "/index.html":
            serveStaticResource(named: "index.html", contentType: "text/html; charset=utf-8", cacheControl: "no-store", on: connection, headOnly: headOnly)

        case "/vendor/daub.css":
            serveStaticResource(named: "daub.css", contentType: "text/css; charset=utf-8", cacheControl: "public, max-age=3600", on: connection, headOnly: headOnly)

        case "/api/sources":
            let sources = discoverSources()
            let payload = SourcesResponse(sources: sources, defaultDir: sources.first?.path ?? "")
            sendJSON(payload, status: "200 OK", on: connection, headOnly: headOnly)

        case "/api/mempool":
            let config = settings.mempoolConfigSnapshot()
            switch resolveRequestedDailyDirectory(query["dir"]) {
            case .forbidden:
                sendErrorJSON(
                    L10n.pick(config.language, zh: "目录超出当前笔记库范围", en: "Directory is outside current notes folder"),
                    status: "403 Forbidden",
                    on: connection,
                    headOnly: headOnly
                )
            case .invalid:
                sendErrorJSON(
                    L10n.pick(config.language, zh: "日记目录不存在或无法访问", en: "Daily notes folder does not exist or cannot be accessed"),
                    status: "400 Bad Request",
                    on: connection,
                    headOnly: headOnly
                )
            case .valid(let targetDir):
                let snapshot = MempoolSnapshotBuilder.buildSnapshot(
                    in: targetDir,
                    theme: config.themePreset.rawValue,
                    language: config.language.rawValue,
                    fileManager: fileManager
                )
                sendJSON(snapshot, status: "200 OK", on: connection, headOnly: headOnly)
            }

        case "/api/asset":
            serveAsset(query: query, on: connection, headOnly: headOnly)

        default:
            sendResponse(
                on: connection,
                status: "404 Not Found",
                contentType: "text/plain; charset=utf-8",
                cacheControl: "no-store",
                body: Data("Not Found".utf8),
                headOnly: headOnly
            )
        }
    }

    private func serveStaticResource(
        named filename: String,
        contentType: String,
        cacheControl: String,
        on connection: NWConnection,
        headOnly: Bool
    ) {
        guard let resDir = resolveResourcesDirectory() else {
            sendResponse(
                on: connection,
                status: "404 Not Found",
                contentType: "text/plain; charset=utf-8",
                cacheControl: "no-store",
                body: Data("Missing bundled resource".utf8),
                headOnly: headOnly
            )
            return
        }

        let fileURL = resDir.appendingPathComponent(filename, isDirectory: false)
        guard let data = try? Data(contentsOf: fileURL) else {
            sendResponse(
                on: connection,
                status: "404 Not Found",
                contentType: "text/plain; charset=utf-8",
                cacheControl: "no-store",
                body: Data("File not found".utf8),
                headOnly: headOnly
            )
            return
        }

        sendResponse(
            on: connection,
            status: "200 OK",
            contentType: contentType,
            cacheControl: cacheControl,
            body: data,
            headOnly: headOnly
        )
    }

    private func serveAsset(query: [String: String], on connection: NWConnection, headOnly: Bool) {
        guard let src = query["src"], !src.isEmpty else {
            sendResponse(on: connection, status: "400 Bad Request", contentType: "text/plain; charset=utf-8", cacheControl: "no-store", body: Data("Missing src".utf8), headOnly: headOnly)
            return
        }

        let rootDir: URL
        switch resolveRequestedDailyDirectory(query["dir"]) {
        case .valid(let dir):
            rootDir = dir
        case .forbidden:
            sendResponse(on: connection, status: "403 Forbidden", contentType: "text/plain; charset=utf-8", cacheControl: "no-store", body: Data("Forbidden".utf8), headOnly: headOnly)
            return
        case .invalid:
            sendResponse(on: connection, status: "400 Bad Request", contentType: "text/plain; charset=utf-8", cacheControl: "no-store", body: Data("Invalid dir".utf8), headOnly: headOnly)
            return
        }

        let resolvedRoot = rootDir.standardizedFileURL.resolvingSymlinksInPath()
        let noteRel = query["note"] ?? ""
        let noteParent: URL = noteRel.isEmpty
            ? resolvedRoot
            : resolvedRoot.appendingPathComponent(noteRel, isDirectory: false).deletingLastPathComponent().standardizedFileURL.resolvingSymlinksInPath()

        guard noteParent.isInside(resolvedRoot) else {
            sendResponse(on: connection, status: "403 Forbidden", contentType: "text/plain; charset=utf-8", cacheControl: "no-store", body: Data("Forbidden".utf8), headOnly: headOnly)
            return
        }

        let candidate = noteParent.appendingPathComponent(src, isDirectory: false).standardizedFileURL.resolvingSymlinksInPath()
        guard candidate.isInside(resolvedRoot), candidate.path != resolvedRoot.path else {
            sendResponse(on: connection, status: "403 Forbidden", contentType: "text/plain; charset=utf-8", cacheControl: "no-store", body: Data("Forbidden".utf8), headOnly: headOnly)
            return
        }

        guard Self.allowedAssetExtensions.contains(candidate.pathExtension.lowercased()) else {
            sendResponse(on: connection, status: "403 Forbidden", contentType: "text/plain; charset=utf-8", cacheControl: "no-store", body: Data("Forbidden asset type".utf8), headOnly: headOnly)
            return
        }

        var isDir: ObjCBool = false
        guard fileManager.fileExists(atPath: candidate.path, isDirectory: &isDir), !isDir.boolValue,
              let data = try? Data(contentsOf: candidate) else {
            sendResponse(on: connection, status: "404 Not Found", contentType: "text/plain; charset=utf-8", cacheControl: "no-store", body: Data("Not Found".utf8), headOnly: headOnly)
            return
        }

        sendResponse(
            on: connection,
            status: "200 OK",
            contentType: mimeType(forExtension: candidate.pathExtension),
            cacheControl: "private, max-age=300",
            extraHeaders: ["Content-Security-Policy: sandbox"],
            body: data,
            headOnly: headOnly
        )
    }

    private func sendJSON<T: Encodable>(_ value: T, status: String, on connection: NWConnection, headOnly: Bool) {
        let encoder = JSONEncoder()
        guard let data = try? encoder.encode(value) else {
            sendResponse(
                on: connection,
                status: "500 Internal Server Error",
                contentType: "text/plain; charset=utf-8",
                cacheControl: "no-store",
                body: Data("JSON encoding failed".utf8),
                headOnly: headOnly
            )
            return
        }
        sendResponse(
            on: connection,
            status: status,
            contentType: "application/json; charset=utf-8",
            cacheControl: "no-store",
            body: data,
            headOnly: headOnly
        )
    }

    private func sendErrorJSON(_ message: String, status: String, on connection: NWConnection, headOnly: Bool) {
        sendJSON(["error": message], status: status, on: connection, headOnly: headOnly)
    }

    private func sendResponse(
        on connection: NWConnection,
        status: String,
        contentType: String,
        cacheControl: String,
        extraHeaders: [String] = [],
        body: Data,
        headOnly: Bool
    ) {
        var headerLines = [
            "HTTP/1.1 \(status)",
            "Content-Type: \(contentType)",
            "Content-Length: \(body.count)",
            "Cache-Control: \(cacheControl)",
            "X-Content-Type-Options: nosniff",
            "Connection: close"
        ]
        headerLines.append(contentsOf: extraHeaders)
        headerLines.append("")
        headerLines.append("")
        let header = headerLines.joined(separator: "\r\n")

        var payload = Data(header.utf8)
        if !headOnly {
            payload.append(body)
        }

        connection.send(content: payload, completion: .contentProcessed { _ in
            connection.cancel()
        })
    }

    // MARK: - Paths & Resources

    private enum DirectoryResolution {
        case valid(URL)
        case invalid
        case forbidden
    }

    private func resolveRequestedDailyDirectory(_ rawDir: String?) -> DirectoryResolution {
        guard let vaultRoot = resolvedVaultURL() else {
            return .invalid
        }

        if let rawDir, !rawDir.isEmpty {
            let candidate = URL(fileURLWithPath: rawDir, isDirectory: true).standardizedFileURL.resolvingSymlinksInPath()
            guard candidate.isInside(vaultRoot) else {
                return .forbidden
            }
            var isDir: ObjCBool = false
            guard fileManager.fileExists(atPath: candidate.path, isDirectory: &isDir), isDir.boolValue else {
                return .invalid
            }
            return .valid(candidate)
        }

        if let dailyURL = currentDailyFolderURL() {
            return .valid(dailyURL)
        }
        return .valid(vaultRoot)
    }

    private func resolvedVaultURL() -> URL? {
        let trimmed = settings.storagePathSnapshot().vaultPath.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        var isDir: ObjCBool = false
        guard fileManager.fileExists(atPath: trimmed, isDirectory: &isDir),
              isDir.boolValue,
              fileManager.isWritableFile(atPath: trimmed) else {
            return nil
        }
        return URL(fileURLWithPath: trimmed, isDirectory: true).standardizedFileURL.resolvingSymlinksInPath()
    }

    private func currentDailyFolderURL() -> URL? {
        let dailyFolder = settings.storagePathSnapshot().dailyFolderName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let vaultRoot = resolvedVaultURL(),
              DailyNoteWriter.isSafeRelativeFolderPath(dailyFolder) else {
            return nil
        }

        let target = dailyFolder.isEmpty
            ? vaultRoot
            : vaultRoot.appendingPathComponent(dailyFolder, isDirectory: true).standardizedFileURL.resolvingSymlinksInPath()

        guard target.isInside(vaultRoot) else { return nil }
        var isDir: ObjCBool = false
        guard fileManager.fileExists(atPath: target.path, isDirectory: &isDir), isDir.boolValue else {
            return nil
        }
        return target
    }

    private func discoverSources() -> [SourceItem] {
        let lang = settings.languageSnapshot()
        if let dailyURL = currentDailyFolderURL() {
            return [
                SourceItem(
                    label: L10n.pick(lang, zh: "当前 Trace 日记", en: "Trace Daily Notes"),
                    path: dailyURL.path
                )
            ]
        }
        if let vaultURL = resolvedVaultURL() {
            return [
                SourceItem(
                    label: L10n.pick(lang, zh: "当前笔记库", en: "Current Notes Folder"),
                    path: vaultURL.path
                )
            ]
        }
        return []
    }

    private func resolveResourcesDirectory() -> URL? {
        if let override = resourcesDirectoryOverride {
            let indexURL = override.appendingPathComponent("index.html", isDirectory: false)
            if fileManager.isReadableFile(atPath: indexURL.path) {
                return override
            }
        }

        if let indexURL = AppResourceBundle.url(forResource: "index", withExtension: "html", subdirectory: "Mempool") {
            return indexURL.deletingLastPathComponent()
        }

        return nil
    }

    private static let allowedAssetExtensions: Set<String> = [
        "png", "jpg", "jpeg", "gif", "webp", "svg", "heic", "bmp", "ico", "pdf"
    ]

    static func isAllowedLoopbackHost(_ rawHost: String) -> Bool {
        let lower = rawHost.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !lower.isEmpty else { return false }

        let hostOnly: String
        if lower.hasPrefix("[") {
            guard let closeBracket = lower.firstIndex(of: "]") else { return false }
            hostOnly = String(lower[...closeBracket])
            let remainder = lower[lower.index(after: closeBracket)...]
            if !remainder.isEmpty {
                guard remainder.hasPrefix(":") else { return false }
                let portPart = remainder.dropFirst()
                guard !portPart.isEmpty, portPart.allSatisfy(\.isNumber) else { return false }
            }
        } else if let colon = lower.firstIndex(of: ":") {
            hostOnly = String(lower[..<colon])
            let portPart = lower[lower.index(after: colon)...]
            guard !portPart.isEmpty, portPart.allSatisfy(\.isNumber) else { return false }
        } else {
            hostOnly = lower
        }

        return hostOnly == "127.0.0.1" || hostOnly == "localhost" || hostOnly == "[::1]"
    }

    private static func headerValue(named targetName: String, in lines: [String]) -> String? {
        let lowerTarget = targetName.lowercased()
        for line in lines {
            guard let colon = line.firstIndex(of: ":") else { continue }
            let name = line[..<colon].trimmingCharacters(in: .whitespaces).lowercased()
            if name == lowerTarget {
                return line[line.index(after: colon)...].trimmingCharacters(in: .whitespaces)
            }
        }
        return nil
    }

    private func mimeType(forExtension ext: String) -> String {
        switch ext.lowercased() {
        case "png": return "image/png"
        case "jpg", "jpeg": return "image/jpeg"
        case "gif": return "image/gif"
        case "webp": return "image/webp"
        case "svg": return "image/svg+xml"
        case "heic": return "image/heic"
        case "bmp": return "image/bmp"
        case "ico": return "image/x-icon"
        case "pdf": return "application/pdf"
        default: return "application/octet-stream"
        }
    }
}
