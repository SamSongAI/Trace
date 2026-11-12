import AppKit
import Combine
import SwiftUI
import WebKit

/// The native owner of files, drafts and Pi. The web page is only a presentation client.
final class WorkspaceCoordinator: NSObject, WKScriptMessageHandlerWithReply {
    let model: MemoLibraryModel
    let pi: LibraryPiModel
    private let settings: AppSettings
    private let onPiConfiguration: () -> Void
    private let revealInFinder: (URL) -> Void
    private var subscriptions = Set<AnyCancellable>()
    private var savedRequests: [String] = []
    private var entryReceipts: [String: String] = [:]
    private var entryReceiptOrder: [String] = []
    private var pageSize = 50
    private let recordDateFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "zh_CN")
        formatter.dateFormat = "yyyy-MM-dd HH:mm"
        return formatter
    }()
    private var revision = 0
    private var draftSequences: [String: Int] = [:]
    weak var webView: WKWebView?
    var onDeliveryError: ((String) -> Void)?
    var onReady: (() -> Void)?
    var onRendererError: ((String) -> Void)?
    private let defaults = UserDefaults.standard

    init(settings: AppSettings, model: MemoLibraryModel, onPiConfiguration: @escaping () -> Void,
         pi: LibraryPiModel = LibraryPiModel(),
         revealInFinder: @escaping (URL) -> Void = { NSWorkspace.shared.activateFileViewerSelecting([$0]) }) {
        self.settings = settings
        self.model = model
        self.pi = pi
        self.onPiConfiguration = onPiConfiguration
        self.revealInFinder = revealInFinder
        super.init()
        pi.switchScope(to: model.workingDirectory)
        Publishers.Merge3(model.objectWillChange.map { _ in () }, pi.objectWillChange.map { _ in () }, settings.objectWillChange.map { _ in () })
            .receive(on: DispatchQueue.main)
            .throttle(for: .milliseconds(80), scheduler: DispatchQueue.main, latest: true)
            .sink { [weak self] in self?.publish() }
            .store(in: &subscriptions)
    }

    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage,
                               replyHandler: @escaping (Any?, String?) -> Void) {
        guard message.frameInfo.isMainFrame,
              let body = message.body as? [String: Any], let type = body["type"] as? String else {
            replyHandler(["ok": false, "error": "无效的工作台请求。"], nil)
            return
        }
        let payload = body["payload"] as? [String: Any] ?? [:]
        if type == "rendererError" {
            onRendererError?(String((payload["message"] as? String ?? "页面脚本未能运行。").prefix(600)))
            replyHandler(["ok": true], nil)
            return
        }
        let result = handle(type: type, payload: payload)
        if type == "bootstrap", result["ok"] as? Bool == true { onReady?() }
        replyHandler(result, nil)
    }

    /// Also used by native integration checks; every successful save goes through the existing writer.
    func handle(type: String, payload: [String: Any] = [:]) -> [String: Any] {
        do {
            pi.switchScope(to: model.workingDirectory)
            let entryActions: Set<String> = ["createDocument", "createFolder", "renameEntry"]
            var entryRequestID: String?
            var entryFingerprint: String?
            if entryActions.contains(type) {
                let id = try string("requestID", in: payload)
                guard !id.isEmpty, id.count <= 128 else { throw WorkspaceError.message("请求标识无效。") }
                let fields: [String] = [model.rootDirectoryID, type,
                                        payload["parentID"] as? String ?? "",
                                        payload["id"] as? String ?? "",
                                        payload["name"] as? String ?? ""]
                let fingerprint = fields.map { String($0.utf8.count) + ":" + $0 }.joined()
                if let saved = entryReceipts[id] {
                    guard saved == fingerprint else { throw WorkspaceError.message("请求标识已用于另一个操作，请重新打开窗口。") }
                    return ["ok": true, "state": snapshot()]
                }
                entryRequestID = id; entryFingerprint = fingerprint
            }
            let routeMutations: Set<String> = ["deleteRecord", "updateDraft", "createRecord", "editRecord", "updateRecordDraft", "updateDocument", "saveDocument", "setDocumentView", "sendPi", "updatePiDraft", "addContext", "createDocument", "createFolder", "renameEntry"]
            if routeMutations.contains(type) {
                guard payload["routeID"] as? String == currentRouteID,
                      payload["scopeID"] as? String == model.workingDirectory.path else {
                    throw WorkspaceError.message("位置已切换，内容未保存到其他项目。请在原位置重试。")
                }
            }
            let piActions: Set<String> = ["sendPi", "updatePiDraft", "addContext", "removeContext", "clearContext", "stopPi", "newConversation", "selectConversation", "restoreLastRequest"]
            if piActions.contains(type), payload["scopeID"] as? String != model.workingDirectory.path {
                throw WorkspaceError.message("项目已切换，请在当前项目重试。")
            }
            let conversationActions: Set<String> = ["sendPi", "updatePiDraft", "removeContext", "clearContext", "stopPi", "restoreLastRequest"]
            if conversationActions.contains(type), payload["conversationID"] as? String != pi.currentID?.uuidString {
                throw WorkspaceError.message("对话已切换，请在当前对话重试。")
            }
            if ["updateDraft", "updateDocument", "updateRecordDraft", "updatePiDraft"].contains(type),
               let sequence = payload["seq"] as? Int, let client = payload["clientID"] as? String {
                _ = try text(in: payload)
                let key = [client, model.workingDirectory.path, currentRouteID, type, payload["id"] as? String ?? "", payload["conversationID"] as? String ?? ""].joined(separator: "|")
                if let last = draftSequences[key], sequence <= last { return ["ok": true, "state": snapshot()] }
                draftSequences[key] = sequence
                if draftSequences.count > 1_000 { draftSequences = [key: sequence] }
            }
            switch type {
            case "bootstrap": break
            case "reload": model.reload()
            case "navigate":
                let kind = try string("kind", in: payload)
                if kind == "all" { model.navigate(to: .all) }
                else if kind == "inbox" { model.navigate(to: .inbox(model.inboxURL)) }
                else if kind == "project" {
                    let url = try directory(try string("id", in: payload))
                    model.navigate(to: .project(url))
                } else { throw WorkspaceError.message("未知的位置。") }
                pageSize = 50
                pi.switchScope(to: model.workingDirectory)
            case "search":
                model.query = try string("query", in: payload)
                if !model.query.isEmpty { model.setDocumentView("records") }
                pageSize = max(50, min(payload["limit"] as? Int ?? 50, 10000))
            case "loadMore": pageSize += 50
            case "updateDraft": model.draft = try text(in: payload)
            case "createRecord":
                let requestID = try string("requestID", in: payload)
                guard !requestID.isEmpty, requestID.count <= 128 else { throw WorkspaceError.message("保存请求无效。") }
                if !savedRequests.contains(requestID) {
                    let submitted = try text(in: payload)
                    guard !submitted.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { throw WorkspaceError.message("请先写下内容。") }
                    model.draft = submitted
                    guard model.save() else { throw WorkspaceError.message(model.saveError ?? "记录未能保存，请重试。") }
                    savedRequests.append(requestID)
                    if savedRequests.count > 200 { savedRequests.removeFirst(savedRequests.count - 200) }
                }
            case "selectRecord": model.selectRecord(try record(in: payload))
            case "deleteRecord": try model.deleteRecord(record(in: payload))
            case "restoreRecord": try model.restoreRecord(string("id", in: payload))
            case "loadTrash": _ = try RecordTrash.entries(root: model.rootURL)
            case "locateRecord":
                let selected = try record(in: payload)
                model.openDocument(selected.fileURL)
                guard model.openedDocument == selected.fileURL else { throw WorkspaceError.message("原文档无法打开。") }
                if let target = model.documentRecords.first(where: { $0.sourceOrder == selected.sourceOrder && $0.text == selected.text }) {
                    model.selectRecord(target)
                    pageSize = max(pageSize, (model.documentRecords.firstIndex(of: target) ?? 0) + 1)
                } else { throw WorkspaceError.message("记录已变化，请重新搜索。") }
            case "updateRecordDraft":
                let record = try record(in: payload)
                var drafts = settings.libraryWorkspaceDrafts
                let value = try text(in: payload)
                drafts["edit|" + record.id] = value == record.text ? nil : value
                settings.libraryWorkspaceDrafts = drafts
            case "editRecord":
                let record = try record(in: payload)
                guard model.edit(record, text: try text(in: payload)) else { throw WorkspaceError.message(model.saveError ?? "修改未保存。") }
                var drafts = settings.libraryWorkspaceDrafts
                drafts.removeValue(forKey: "edit|" + record.id)
                settings.libraryWorkspaceDrafts = drafts
            case "revealInFinder":
                let url = URL(fileURLWithPath: try string("id", in: payload)).standardizedFileURL.resolvingSymlinksInPath()
                guard settings.hasValidVaultPath, url.isInside(model.rootURL) else { throw WorkspaceError.message("此位置不在当前笔记库中。") }
                guard FileManager.default.fileExists(atPath: url.path) else { throw WorkspaceError.message("文件尚未保存或已被移走，无法在 Finder 中显示。") }
                revealInFinder(url)
            case "openDocument":
                let url = try file(try string("id", in: payload))
                model.openDocument(url, allowingMissing: url == model.defaultDocumentURL(in: url.deletingLastPathComponent()))
                guard model.openedDocument == url else { throw WorkspaceError.message(model.saveError ?? "无法打开文档。") }
                pi.switchScope(to: model.workingDirectory)
            case "setDocumentView":
                let mode = try string("mode", in: payload)
                guard ["records", "source"].contains(mode), model.openedDocument != nil else { throw WorkspaceError.message("文档视图无效。") }
                model.setDocumentView(mode)
            case "updateDocument", "saveDocument":
                let url = try file(try string("id", in: payload))
                guard model.openedDocument == url else { throw WorkspaceError.message("文档已切换，请重新打开后保存。") }
                model.documentText = try text(in: payload)
                if type == "saveDocument", !model.saveOpenDocument() { throw WorkspaceError.message(model.saveError ?? "文档未保存。") }
            case "copyText":
                let value = try text(in: payload)
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(value, forType: .string)
            case "saveDocumentCopy":
                guard let document = model.openedDocument else { throw WorkspaceError.message("请先打开文档。") }
                let value = (payload["text"] as? String) ?? model.documentText
                guard value.utf8.count <= 4_000_000 else { throw WorkspaceError.message("内容过长。") }
                let panel = NSSavePanel()
                panel.nameFieldStringValue = document.deletingPathExtension().lastPathComponent + " 草稿.md"
                panel.directoryURL = document.deletingLastPathComponent()
                if panel.runModal() == .OK, let url = panel.url {
                    guard url.standardizedFileURL.resolvingSymlinksInPath() != document.standardizedFileURL.resolvingSymlinksInPath() else { throw WorkspaceError.message("请选择不同的文件名，以保留磁盘上的版本。") }
                    try value.write(to: url, atomically: true, encoding: .utf8)
                    model.reload()
                }
            case "discardDocumentDraft":
                let alert = NSAlert()
                alert.messageText = "载入磁盘版本？"
                alert.informativeText = "当前文档的未保存草稿将被丢弃。"
                alert.addButton(withTitle: "载入磁盘版本"); alert.addButton(withTitle: "取消")
                if alert.runModal() == .alertFirstButtonReturn { model.discardDocumentDraft() }
            case "chooseLibrary":
                let panel = NSOpenPanel()
                panel.canChooseDirectories = true; panel.canChooseFiles = false; panel.prompt = "选择笔记库"
                if panel.runModal() == .OK, let url = panel.url {
                    settings.vaultPath = url.path
                    model.reload()
                    pi.switchScope(to: model.workingDirectory)
                }
            case "configurePi": onPiConfiguration()
            case "createDocument":
                _ = try model.createDocument(parentID: string("parentID", in: payload), name: string("name", in: payload))
                pi.switchScope(to: model.workingDirectory)
            case "createFolder":
                _ = try model.createFolder(parentID: string("parentID", in: payload), name: string("name", in: payload))
            case "renameEntry":
                let plan = try model.entryRenamePlan(id: string("id", in: payload), name: string("name", in: payload))
                let scopes = model.scopeDirectories
                try pi.validateEntryRelocation(from: plan.old, to: plan.new, scopeDirectories: scopes)
                try model.renameEntry(plan)
                pi.relocateEntry(from: plan.old, to: plan.new, scopeDirectories: scopes)
            case "createProject":
                let name = try string("name", in: payload).trimmingCharacters(in: .whitespacesAndNewlines)
                guard !name.isEmpty, name != ".", name != "..", !name.hasPrefix("."), !name.contains("/"), !name.contains(":"), !name.contains("\\") else { throw WorkspaceError.message("请输入有效的项目名称。") }
                model.createProject(name: name)
                if let error = model.saveError { throw WorkspaceError.message(error) }
                pi.switchScope(to: model.workingDirectory)
            case "addContext":
                let value = try text(in: payload)
                guard !value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { throw WorkspaceError.message("请先选中正文。") }
                let context: LibraryContext
                if let id = payload["recordID"] as? String {
                    let source = try record(id: id)
                    // Rendered Markdown can omit punctuation present in the source.
                    // Resolve the immutable record ID for provenance, and retain the selected snapshot verbatim.
                    context = LibraryContext(text: value, fileURL: source.fileURL, date: source.date)
                } else if let url = model.openedDocument {
                    context = LibraryContext(text: value, fileURL: url, date: Date())
                } else { throw WorkspaceError.message("未找到选段来源，请重新选择。") }
                pi.add(context)
                defaults.set(true, forKey: "trace.libraryPiVisible")
            case "removeContext":
                let id = try string("id", in: payload)
                pi.context.removeAll { $0.id.uuidString == id }
            case "clearContext": pi.context = []
            case "updatePiDraft": pi.draft = try text(in: payload)
            case "sendPi":
                guard !pi.isRunning else { throw WorkspaceError.message("Pi 正在处理上一个请求。") }
                pi.draft = try text(in: payload)
                pi.send()
                if let error = pi.error { throw WorkspaceError.message(error) }
            case "stopPi": pi.stop()
            case "newConversation": pi.newConversation()
            case "selectConversation":
                guard let id = UUID(uuidString: try string("id", in: payload)) else { throw WorkspaceError.message("对话不存在。") }
                pi.selectConversation(id)
            case "restoreLastRequest": pi.restoreLastRequest()
            case "setExpandedFolders":
                guard let paths = payload["ids"] as? [String], paths.count <= 2_000 else { throw WorkspaceError.message("目录状态无效。") }
                model.expandedFolders = Set(try paths.map(directory))
            case "setVisibility":
                if let value = payload["sidebarVisible"] as? Bool { defaults.set(value, forKey: "trace.librarySidebarVisible") }
                if let value = payload["piVisible"] as? Bool { defaults.set(value, forKey: "trace.libraryPiVisible") }
            default: throw WorkspaceError.message("这个操作暂不可用。")
            }
            if let id = entryRequestID, let fingerprint = entryFingerprint {
                entryReceipts[id] = fingerprint
                entryReceiptOrder.append(id)
                if entryReceiptOrder.count > 200, let first = entryReceiptOrder.first {
                    entryReceipts.removeValue(forKey: first); entryReceiptOrder.removeFirst()
                }
            }
            let state = snapshot()
            publish(state)
            return ["ok": true, "state": state]
        } catch {
            return ["ok": false, "error": error.localizedDescription, "state": snapshot()]
        }
    }

    var currentRouteID: String {
        if let document = model.openedDocument { return document.path }
        switch model.selection {
        case .project(let url): return url.path
        case .inbox: return "inbox"
        case .all: return "all"
        case .tag(let tag): return "tag:" + tag
        case .untagged: return "untagged"
        }
    }

    func snapshot() -> [String: Any] {
        model.persistNavigation()
        pi.switchScope(to: model.workingDirectory)
        revision += 1
        var route: [String: Any] = ["kind": "all", "title": model.selection.title]
        if let url = model.openedDocument { route = ["kind": "document", "id": url.path, "title": url.lastPathComponent] }
        else if case .project(let url) = model.selection { route = ["kind": "project", "id": url.path, "title": url.lastPathComponent] }
        else if case .inbox = model.selection { route["kind"] = "inbox" }
        let formatter = recordDateFormatter
        let drafts = settings.libraryWorkspaceDrafts
        // Only the opened document can need a synthetic, not-yet-created tree entry.
        let opened = model.openedDocument?.standardizedFileURL.resolvingSymlinksInPath()
        let defaultFile = opened.map { model.defaultDocumentURL(in: $0.deletingLastPathComponent()) }
        let pendingFile = opened == defaultFile ? opened : nil
        let records: [[String: Any]] = model.filteredRecords.prefix(pageSize).map { record in
            var result: [String: Any] = ["id": record.id, "text": record.text, "timestamp": formatter.string(from: record.date),
                                       "sourceFileID": record.fileURL.path, "sourceName": record.fileURL.lastPathComponent,
                                       "editable": record.sourceBlock != nil && record.sourceSnapshot != nil]
            if let draft = drafts["edit|" + record.id] { result["draftText"] = draft }
            return result
        }
        var state: [String: Any] = [
            "trash": ((try? RecordTrash.entries(root: model.rootURL)) ?? []).map { ["id": $0.id, "text": $0.text, "fileName": URL(fileURLWithPath: $0.path).lastPathComponent, "deletedAt": formatter.string(from: $0.deletedAt)] },
            "version": 1, "revision": revision, "workspaceName": model.workspaceName,
            "rootDirectoryID": model.rootDirectoryID, "managementParentID": model.managementParentID,
            "hasLibrary": settings.hasValidVaultPath, "route": route, "scopeID": model.workingDirectory.path,
            "query": model.query, "draft": model.draft, "records": records, "recordCount": model.filteredRecords.count,
            "documentBody": model.openedDocument != nil ? model.documentBody : "",
            "folders": model.folders.map { folder($0, pendingFile: pendingFile) }, "documents": model.documents.map(fileEntry),
            "documentResults": model.documentResults.map(fileEntry), "loading": model.isLoading,
            "expandedFolders": model.expandedFolders.map { $0.standardizedFileURL.resolvingSymlinksInPath().path },
            "sidebarVisible": defaults.object(forKey: "trace.librarySidebarVisible") as? Bool ?? true,
            "piVisible": defaults.bool(forKey: "trace.libraryPiVisible"), "theme": theme(),
            "pi": ["draft": pi.draft, "messages": pi.messages.map { ["id": $0.id.uuidString, "role": $0.role, "text": $0.text] },
                   "context": pi.context.map(context), "isRunning": pi.isRunning,
                   "error": pi.error as Any? ?? NSNull(), "activity": pi.activity as Any? ?? NSNull(),
                   "conversationID": pi.currentID?.uuidString as Any? ?? NSNull(),
                   "conversations": pi.conversations.map { ["id": $0.id.uuidString, "title": $0.title] }]
        ]
        if let error = model.saveError ?? model.warning { state["error"] = error }
        if let record = model.selectedRecord { state["selectedRecordID"] = record.id }
        if let selected = model.selectedRecord,
           let origin = model.folders.lazy.compactMap({ $0.containing(selected.fileURL) }).first {
            state["originFolderID"] = origin.url.path
        }
        if let url = model.openedDocument {
            let root = model.rootURL.standardizedFileURL.resolvingSymlinksInPath().path
            let path = url.standardizedFileURL.resolvingSymlinksInPath().path
            let relativePath = path.hasPrefix(root + "/") ? String(path.dropFirst(root.count + 1)) : url.lastPathComponent
            state["document"] = ["id": url.path, "name": url.lastPathComponent, "relativePath": relativePath, "text": model.documentText,
                                 "hasChanges": model.hasDocumentChanges, "conflict": model.documentConflict, "viewMode": model.documentViewMode]
        }
        return state
    }

    func publish(_ state: [String: Any]? = nil) {
        pi.switchScope(to: model.workingDirectory)
        guard let webView else { return }
        webView.callAsyncJavaScript("window.dispatchEvent(new CustomEvent('trace:state', { detail: state }));", arguments: ["state": state ?? snapshot()], in: nil, in: .page) { [weak self] result in
            if case .failure(let error) = result { self?.onDeliveryError?(error.localizedDescription) }
        }
    }

    func command(_ type: String) {
        webView?.callAsyncJavaScript("window.dispatchEvent(new CustomEvent('trace:command', { detail: {type} }));", arguments: ["type": type], in: nil, in: .page, completionHandler: nil)
    }

    private func folder(_ value: LibraryFolder, pendingFile: URL?) -> [String: Any] {
        // The catalog already canonicalizes its root and excludes symbolic links.
        // Resolving every path again here performs filesystem work on the UI thread.
        var files = value.files
        if let pendingFile, pendingFile.deletingLastPathComponent() == value.url,
           !files.contains(pendingFile) {
            files.insert(pendingFile, at: 0)
        }
        return ["id": value.url.path, "name": value.name,
                "children": value.children.map { folder($0, pendingFile: pendingFile) }, "files": files.map(fileEntry)]
    }
    private func fileEntry(_ value: URL) -> [String: Any] { ["id": value.path, "name": value.lastPathComponent] }
    private func context(_ value: LibraryContext) -> [String: Any] {
        ["id": value.id.uuidString, "text": value.text, "fileID": value.fileURL.path, "fileName": value.fileURL.lastPathComponent, "sourceName": value.fileURL.lastPathComponent]
    }
    private func string(_ name: String, in payload: [String: Any]) throws -> String {
        guard let value = payload[name] as? String else { throw WorkspaceError.message("请求缺少必要内容。") }
        return value
    }
    private func text(in payload: [String: Any]) throws -> String {
        let value = try string("text", in: payload)
        guard value.utf8.count <= 4_000_000 else { throw WorkspaceError.message("内容过长，请分成几条记录。") }
        return value
    }
    private func record(in payload: [String: Any]) throws -> MemoRecord { try record(id: string("id", in: payload)) }
    private func record(id: String) throws -> MemoRecord {
        guard let value = (model.documentRecords + model.records).first(where: { $0.id == id }), value.fileURL.isInside(model.rootURL) else { throw WorkspaceError.message("这条记录已变化，请刷新后重试。") }
        return value
    }
    private func file(_ id: String) throws -> URL {
        let url = URL(fileURLWithPath: id).standardizedFileURL.resolvingSymlinksInPath()
        guard settings.hasValidVaultPath, url.isInside(model.rootURL), url.pathExtension.lowercased() == "md" else { throw WorkspaceError.message("文件不在当前笔记库中。") }
        return url
    }
    private func directory(_ id: String) throws -> URL {
        let url = URL(fileURLWithPath: id).standardizedFileURL.resolvingSymlinksInPath()
        var isDirectory: ObjCBool = false
        guard settings.hasValidVaultPath, url.isInside(model.rootURL), FileManager.default.fileExists(atPath: url.path, isDirectory: &isDirectory), isDirectory.boolValue else { throw WorkspaceError.message("项目不在当前笔记库中。") }
        return url
    }
    private func theme() -> [String: String] {
        let palette = settings.appTheme.capture
        func css(_ color: Color) -> String {
            guard let value = NSColor(color).usingColorSpace(.sRGB) else { return "#777777" }
            return String(format: "rgba(%d,%d,%d,%.3f)", Int(value.redComponent * 255), Int(value.greenComponent * 255), Int(value.blueComponent * 255), value.alphaComponent)
        }
        return ["--background": css(palette.panelBackground), "--sidebar": css(palette.chromeBackground),
                "--surface": css(palette.surface), "--border": css(palette.border),
                "--text": css(palette.textPrimary), "--text-secondary": css(palette.textSecondary),
                "--muted": css(palette.caption), "--accent": css(palette.accentStrong),
                "--selected": css(palette.selectedSurface), "--selected-text": css(palette.selectedText),
                "--navigation-selection": css(palette.textPrimary.opacity(0.065)),
                "--selection-background": css(palette.accentStrong.opacity(0.16)),
                "--selection-border": css(palette.textSecondary.opacity(0.35)),
                "--focus-ring": css(palette.textSecondary.opacity(0.5))]
    }
}

private enum WorkspaceError: LocalizedError {
    case message(String)
    var errorDescription: String? { if case .message(let message) = self { return message }; return nil }
}
