import AppKit
import WebKit

/// Hosts only the bundled workbench. Notes are data supplied by the native coordinator.
final class WorkspaceWebHost: NSView, WKNavigationDelegate, WKUIDelegate {
    let webView: WKWebView
    private let coordinator: WorkspaceCoordinator
    private let resources = WorkspaceResourceHandler()
    private let status = NSTextField(wrappingLabelWithString: "")
    private let retry = NSButton(title: "重新载入", target: nil, action: nil)
    private let statusContainer = NSStackView()
    private var recovering = false
    private var ready = false
    private var startupTimeout: DispatchWorkItem?

    init(coordinator: WorkspaceCoordinator) {
        self.coordinator = coordinator
        let configuration = WKWebViewConfiguration()
        configuration.setURLSchemeHandler(resources, forURLScheme: WorkspaceResourceHandler.scheme)
        configuration.userContentController.addScriptMessageHandler(coordinator, contentWorld: .page, name: "trace")
        configuration.userContentController.addUserScript(WKUserScript(source: """
        (() => {
          const report = message => {
            const handler = window.webkit?.messageHandlers?.trace;
            if (handler) handler.postMessage({type: 'rendererError', payload: {message: String(message).slice(0, 600)}}).catch(() => {});
          };
          window.addEventListener('error', event => {
            if (event.message) report(event.message);
            else if (['SCRIPT', 'LINK'].includes(event.target?.tagName)) report('资源未能载入：' + (event.target.src || event.target.href));
          }, true);
          window.addEventListener('unhandledrejection', event => {
            report(event.reason?.message || event.reason || '页面发生未处理的错误。');
          });
        })();
        """, injectionTime: .atDocumentStart, forMainFrameOnly: true))
        configuration.preferences.javaScriptCanOpenWindowsAutomatically = false
        webView = WKWebView(frame: .zero, configuration: configuration)
        super.init(frame: .zero)
        coordinator.webView = webView
        webView.navigationDelegate = self
        webView.uiDelegate = self
        webView.translatesAutoresizingMaskIntoConstraints = false
        addSubview(webView)
        NSLayoutConstraint.activate([
            webView.leadingAnchor.constraint(equalTo: leadingAnchor), webView.trailingAnchor.constraint(equalTo: trailingAnchor),
            webView.topAnchor.constraint(equalTo: topAnchor), webView.bottomAnchor.constraint(equalTo: bottomAnchor)
        ])
        statusContainer.orientation = .vertical
        statusContainer.alignment = .centerX
        statusContainer.spacing = 16
        status.alignment = .center
        status.font = .systemFont(ofSize: 13)
        status.textColor = .secondaryLabelColor
        statusContainer.addArrangedSubview(status)
        statusContainer.addArrangedSubview(retry)
        statusContainer.translatesAutoresizingMaskIntoConstraints = false
        addSubview(statusContainer)
        NSLayoutConstraint.activate([
            statusContainer.centerXAnchor.constraint(equalTo: centerXAnchor),
            statusContainer.centerYAnchor.constraint(equalTo: centerYAnchor),
            statusContainer.widthAnchor.constraint(lessThanOrEqualToConstant: 440),
            statusContainer.leadingAnchor.constraint(greaterThanOrEqualTo: leadingAnchor, constant: 30)
        ])
        retry.target = self; retry.action = #selector(loadWorkspace)
        coordinator.onDeliveryError = { [weak self] message in
            guard let self, !self.webView.isLoading else { return }
            self.showError("工作台连接中断：\(message)")
        }
        coordinator.onReady = { [weak self] in
            guard let self else { return }
            self.ready = true
            self.recovering = false
            self.startupTimeout?.cancel()
            self.statusContainer.isHidden = true
            self.webView.isHidden = false
        }
        coordinator.onRendererError = { [weak self] message in self?.showError("工作台未能运行：\(message)") }
        statusContainer.isHidden = true
        loadWorkspace()
    }

    required init?(coder: NSCoder) { nil }

    @objc func loadWorkspace() {
        startupTimeout?.cancel()
        ready = false
        guard let index = AppResourceBundle.bundle?.url(forResource: "index", withExtension: "html", subdirectory: "WorkspaceWeb") else {
            showError("工作台资源尚未构建。请使用构建应用命令重新生成 Trace。")
            return
        }
        resources.root = index.deletingLastPathComponent().standardizedFileURL.resolvingSymlinksInPath()
        statusContainer.isHidden = true
        webView.isHidden = false
        let timeout = DispatchWorkItem { [weak self] in
            guard let self, !self.ready else { return }
            self.showError("工作台启动超时。已保存的记录仍在本地，请重新载入。")
        }
        startupTimeout = timeout
        DispatchQueue.main.asyncAfter(deadline: .now() + 8, execute: timeout)
        webView.load(URLRequest(url: URL(string: "trace-workspace://app/index.html")!))
    }

    private func showError(_ message: String) {
        startupTimeout?.cancel()
        status.stringValue = message
        statusContainer.isHidden = false
        webView.isHidden = true
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        // Navigation finishing is not proof that React mounted. Bootstrap is the ready handshake.
        if ready { statusContainer.isHidden = true }
        coordinator.publish()
    }
    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) { showError("工作台未能载入：\(error.localizedDescription)") }
    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        if (error as NSError).code != NSURLErrorCancelled { showError("工作台未能载入：\(error.localizedDescription)") }
    }
    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        if recovering { showError("工作台意外退出。已保存的记录仍在本地，可以重新载入。"); return }
        recovering = true
        loadWorkspace()
    }
    func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction, decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
        guard let url = navigationAction.request.url else { decisionHandler(.cancel); return }
        if url.scheme == WorkspaceResourceHandler.scheme, url.host == "app", navigationAction.targetFrame?.isMainFrame != false {
            decisionHandler(.allow); return
        }
        if navigationAction.navigationType == .linkActivated, ["https", "http", "mailto"].contains(url.scheme?.lowercased() ?? "") { NSWorkspace.shared.open(url) }
        decisionHandler(.cancel)
    }
    func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration, for navigationAction: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
        if let url = navigationAction.request.url, ["https", "http", "mailto"].contains(url.scheme?.lowercased() ?? "") { NSWorkspace.shared.open(url) }
        return nil
    }

    func invalidate() {
        startupTimeout?.cancel()
        webView.configuration.userContentController.removeScriptMessageHandler(forName: "trace", contentWorld: .page)
        webView.stopLoading()
        coordinator.webView = nil
        coordinator.onReady = nil
        coordinator.onRendererError = nil
    }
}

/// A bounded read-only origin for application assets, never the user's note directory.
private final class WorkspaceResourceHandler: NSObject, WKURLSchemeHandler {
    static let scheme = "trace-workspace"
    var root: URL?

    func webView(_ webView: WKWebView, start urlSchemeTask: WKURLSchemeTask) {
        guard let url = urlSchemeTask.request.url, url.scheme == Self.scheme, url.host == "app",
              let root, ["GET", "HEAD"].contains(urlSchemeTask.request.httpMethod ?? "GET") else {
            urlSchemeTask.didFailWithError(URLError(.unsupportedURL)); return
        }
        let relative = url.path.hasPrefix("/") ? String(url.path.dropFirst()) : url.path
        let file = root.appendingPathComponent(relative).standardizedFileURL.resolvingSymlinksInPath()
        guard !relative.isEmpty, file.isInside(root), file != root else {
            urlSchemeTask.didFailWithError(URLError(.noPermissionsToReadFile)); return
        }
        do {
            let values = try file.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey])
            guard values.isRegularFile == true, let size = values.fileSize, size <= 12_000_000 else {
                throw URLError(.dataLengthExceedsMaximum)
            }
            let data = try Data(contentsOf: file, options: .mappedIfSafe)
            let headers = ["Content-Type": mimeType(file.pathExtension), "Content-Length": String(data.count),
                           "Access-Control-Allow-Origin": "*", "X-Content-Type-Options": "nosniff",
                           "Content-Security-Policy": "default-src 'self'; script-src 'self'; style-src 'self' 'unsafe-inline'; img-src 'self' data: https:; font-src 'self' data:; connect-src 'self'; object-src 'none'; frame-src 'none'; base-uri 'none'"]
            guard let response = HTTPURLResponse(url: url, statusCode: 200, httpVersion: "HTTP/1.1", headerFields: headers) else { throw URLError(.badServerResponse) }
            urlSchemeTask.didReceive(response)
            if urlSchemeTask.request.httpMethod != "HEAD" { urlSchemeTask.didReceive(data) }
            urlSchemeTask.didFinish()
        } catch { urlSchemeTask.didFailWithError(error) }
    }
    func webView(_ webView: WKWebView, stop urlSchemeTask: WKURLSchemeTask) {}

    private func mimeType(_ ext: String) -> String {
        switch ext.lowercased() {
        case "html": return "text/html; charset=utf-8"
        case "js", "mjs": return "text/javascript; charset=utf-8"
        case "css": return "text/css; charset=utf-8"
        case "json", "map": return "application/json"
        case "svg": return "image/svg+xml"
        case "png": return "image/png"
        case "jpg", "jpeg": return "image/jpeg"
        case "webp": return "image/webp"
        case "woff": return "font/woff"
        case "woff2": return "font/woff2"
        case "ico": return "image/x-icon"
        default: return "application/octet-stream"
        }
    }
}
