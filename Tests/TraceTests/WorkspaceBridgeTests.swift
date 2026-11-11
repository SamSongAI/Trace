import Combine
import XCTest
@testable import Trace

final class WorkspaceBridgeTests: XCTestCase {
    private var root: URL!
    private var suite: String!
    private var settings: AppSettings!
    private var model: MemoLibraryModel!
    private var bridge: WorkspaceCoordinator!

    override func setUpWithError() throws {
        root = FileManager.default.temporaryDirectory.resolvingSymlinksInPath()
            .appendingPathComponent("Trace.BridgeTests." + UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        suite = "Trace.BridgeTests." + UUID().uuidString
        settings = AppSettings(defaults: UserDefaults(suiteName: suite)!)
        settings.vaultPath = root.path
        settings.dailyFolderName = "Daily"
        settings.dailyFileDateFormat = "yyyy-MM-dd"
        settings.dailyEntryThemePreset = .plainTextTimestamp
        model = MemoLibraryModel(settings: settings)
        bridge = WorkspaceCoordinator(settings: settings, model: model, onSettings: {},
                                      pi: LibraryPiModel(storageDirectory: root.appendingPathComponent("sessions")))
    }

    override func tearDownWithError() throws {
        bridge = nil
        model = nil
        settings = nil
        UserDefaults.standard.removePersistentDomain(forName: suite)
        try FileManager.default.removeItem(at: root)
    }

    private var sequence = 0

    private func request(type: String, payload: [String: Any] = [:]) -> [String: Any] {
        var message = payload
        if message["scopeID"] == nil { message["scopeID"] = model.workingDirectory.path }
        if message["routeID"] == nil { message["routeID"] = bridge.currentRouteID }
        sequence += 1
        message["clientID"] = "bridge-test"
        message["seq"] = sequence
        return bridge.handle(type: type, payload: message)
    }

    func testBridgeCreatesRealMarkdownAndRepeatedRequestDoesNotDuplicateRecord() throws {
        let payload: [String: Any] = ["text": "通过 React 保存的中文记录", "requestID": UUID().uuidString, "routeID": "all"]
        XCTAssertEqual(request(type: "createRecord", payload: payload)["ok"] as? Bool, true)
        let file = try XCTUnwrap(model.lastSavedURL)
        XCTAssertTrue(file.isInside(model.inboxURL))
        XCTAssertTrue(try String(contentsOf: file, encoding: .utf8).contains("通过 React 保存的中文记录"))
        XCTAssertEqual(request(type: "createRecord", payload: payload)["ok"] as? Bool, true)
        let snapshot = MemoLibraryScanner().scan(MemoLibraryConfiguration(settings: settings))
        XCTAssertEqual(snapshot.records.filter { $0.text == "通过 React 保存的中文记录" }.count, 1)
    }

    func testProjectRouteUsesProjectWriterWithoutChangingNativeCaptureMode() throws {
        let project = root.appendingPathComponent("项目")
        try FileManager.default.createDirectory(at: project, withIntermediateDirectories: true)
        let originalMode = settings.noteWriteMode
        XCTAssertEqual(request(type: "navigate", payload: ["kind": "project", "id": project.path])["ok"] as? Bool, true)
        XCTAssertEqual(bridge.currentRouteID, project.appendingPathComponent("记录.md").path)
        XCTAssertEqual(FileManager.default.fileExists(atPath: project.appendingPathComponent("记录.md").path), false)
        XCTAssertEqual(request(type: "createRecord", payload: ["text": "项目想法", "requestID": UUID().uuidString,
                                                                  "routeID": bridge.currentRouteID])["ok"] as? Bool, true)
        XCTAssertEqual(model.lastSavedURL, project.appendingPathComponent("记录.md"))
        XCTAssertEqual(settings.noteWriteMode, originalMode)
    }

    func testDelayedDraftCannotOverwriteNewProjectDraft() throws {
        let project = root.appendingPathComponent("项目")
        try FileManager.default.createDirectory(at: project, withIntermediateDirectories: true)
        _ = request(type: "updateDraft", payload: ["text": "原位置草稿", "routeID": "all"])
        _ = request(type: "navigate", payload: ["kind": "project", "id": project.path])
        let result = request(type: "updateDraft", payload: ["text": "迟到的原位置草稿", "routeID": "all"])
        XCTAssertEqual(result["ok"] as? Bool, false)
        XCTAssertEqual(model.draft, "")
        _ = request(type: "navigate", payload: ["kind": "all"])
        XCTAssertEqual(model.draft, "原位置草稿")
    }

    func testSaveFailurePreservesSubmittedText() throws {
        try "阻止创建日记目录".write(to: root.appendingPathComponent("Daily"), atomically: true, encoding: .utf8)
        let result = request(type: "createRecord", payload: ["text": "保存失败也不能丢", "requestID": UUID().uuidString, "routeID": "all"])
        XCTAssertEqual(result["ok"] as? Bool, false)
        XCTAssertEqual(model.draft, "保存失败也不能丢")
    }

    func testChangingLibraryRejectsOldAllRecordsDraft() throws {
        let oldScope = model.workingDirectory.path
        let newRoot = root.appendingPathComponent("另一个笔记库")
        try FileManager.default.createDirectory(at: newRoot, withIntermediateDirectories: true)
        settings.vaultPath = newRoot.path
        model.reload()
        let result = request(type: "updateDraft", payload: ["text": "旧笔记库的迟到内容", "scopeID": oldScope, "routeID": "all"])
        XCTAssertEqual(result["ok"] as? Bool, false)
        XCTAssertEqual(model.draft, "")
    }

    func testFileBridgeRejectsSymlinkOutsideLibrary() throws {
        let outside = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".md")
        defer { try? FileManager.default.removeItem(at: outside) }
        try "不能被工作台读取".write(to: outside, atomically: true, encoding: .utf8)
        let link = root.appendingPathComponent("外部.md")
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: outside)
        XCTAssertEqual(request(type: "openDocument", payload: ["id": link.path])["ok"] as? Bool, false)
        XCTAssertNil(model.openedDocument)
    }

    func testDocumentSaveRetainsDraftWhenDiskChanged() throws {
        let file = root.appendingPathComponent("文档.md")
        try "原文".write(to: file, atomically: true, encoding: .utf8)
        XCTAssertEqual(request(type: "openDocument", payload: ["id": file.path])["ok"] as? Bool, true)
        try "外部新内容".write(to: file, atomically: true, encoding: .utf8)
        let result = request(type: "saveDocument", payload: ["id": file.path, "text": "我的草稿", "routeID": file.path])
        XCTAssertEqual(result["ok"] as? Bool, false)
        XCTAssertEqual(model.documentText, "我的草稿")
        XCTAssertEqual(try String(contentsOf: file, encoding: .utf8), "外部新内容")
    }

    func testSnapshotContainsOnlyJSONRepresentableValues() throws {
        XCTAssertTrue(JSONSerialization.isValidJSONObject(bridge.snapshot()))
        _ = try JSONSerialization.data(withJSONObject: bridge.snapshot())
    }

    func testSelectedPlainDocumentUsesRecordViewAndAppendPreservesOriginalBytes() throws {
        let file = root.appendingPathComponent("方案.md")
        let original = "---\r\ntitle: 原有方案\r\n---\r\n\r\n# 方案\r\n\r\n完整正文，不能伪造为一条带时间的记录。\r\n\r\n## 需求\r\n- 保留原始格式\r\n"
        try original.write(to: file, atomically: true, encoding: .utf8)
        XCTAssertEqual(request(type: "openDocument", payload: ["id": file.path])["ok"] as? Bool, true)
        let doc = try XCTUnwrap(bridge.snapshot()["document"] as? [String: Any])
        XCTAssertEqual(doc["viewMode"] as? String, "records")
        XCTAssertEqual(bridge.snapshot()["recordCount"] as? Int, 0)
        XCTAssertEqual(try String(contentsOf: file, encoding: .utf8), original)
        XCTAssertEqual(request(type: "createRecord", payload: ["text": "追加到选中的方案文档", "requestID": UUID().uuidString])["ok"] as? Bool, true)
        XCTAssertEqual(model.lastSavedURL, file)
        let saved = try String(contentsOf: file, encoding: .utf8)
        XCTAssertTrue(saved.hasPrefix(original))
        XCTAssertTrue(saved.contains("追加到选中的方案文档"))
        let records = try XCTUnwrap(bridge.snapshot()["records"] as? [[String: Any]])
        XCTAssertEqual(records.count, 1)
        XCTAssertEqual(records.first?["text"] as? String, "追加到选中的方案文档")
        let all = MemoLibraryScanner().scan(MemoLibraryConfiguration(settings: settings))
        XCTAssertEqual(all.records.filter { $0.fileURL == file }.count, 1)
        XCTAssertTrue((bridge.snapshot()["documentBody"] as? String)?.contains("完整正文") == true)
    }

    func testCaptureDraftsAreIndependentForDocumentsInSameProject() throws {
        let first = root.appendingPathComponent("甲.md"), second = root.appendingPathComponent("乙.md")
        try "甲正文".write(to: first, atomically: true, encoding: .utf8)
        try "乙正文".write(to: second, atomically: true, encoding: .utf8)
        _ = request(type: "openDocument", payload: ["id": first.path])
        _ = request(type: "updateDraft", payload: ["text": "甲文档新增草稿"])
        _ = request(type: "openDocument", payload: ["id": second.path])
        XCTAssertEqual(model.draft, "")
        _ = request(type: "updateDraft", payload: ["text": "乙文档新增草稿"])
        _ = request(type: "openDocument", payload: ["id": first.path])
        XCTAssertEqual(model.draft, "甲文档新增草稿")
        XCTAssertEqual(model.documentText, "甲正文")
        _ = request(type: "openDocument", payload: ["id": second.path])
        XCTAssertEqual(model.draft, "乙文档新增草稿")
        XCTAssertEqual(model.documentText, "乙正文")
    }

    func testLegacyProjectDraftMigratesOnceToDefaultDocument() throws {
        let project = root.appendingPathComponent("旧项目")
        try FileManager.default.createDirectory(at: project, withIntermediateDirectories: true)
        var drafts = settings.libraryWorkspaceDrafts
        drafts[settings.vaultPath + "|" + project.path] = "旧版留下的项目草稿"
        settings.libraryWorkspaceDrafts = drafts
        _ = request(type: "navigate", payload: ["kind": "project", "id": project.path])
        XCTAssertEqual(model.draft, "旧版留下的项目草稿")
        XCTAssertEqual(request(type: "createRecord", payload: ["text": model.draft, "requestID": UUID().uuidString])["ok"] as? Bool, true)
        _ = request(type: "navigate", payload: ["kind": "all"])
        _ = request(type: "openDocument", payload: ["id": project.appendingPathComponent("记录.md").path])
        XCTAssertEqual(model.draft, "")
    }

    func testSelectedPastDailyFileReceivesNewRecordInsteadOfTodaysFile() throws {
        try FileManager.default.createDirectory(at: model.inboxURL, withIntermediateDirectories: true)
        let file = model.inboxURL.appendingPathComponent("2020-01-01.md")
        let original = "# Note\n\n原有每日记录\n2020-01-01 10:00\n\n"
        try original.write(to: file, atomically: true, encoding: .utf8)
        _ = request(type: "openDocument", payload: ["id": file.path])
        XCTAssertEqual(request(type: "createRecord", payload: ["text": "追加到过去的指定文件", "requestID": UUID().uuidString])["ok"] as? Bool, true)
        XCTAssertEqual(model.lastSavedURL, file)
        XCTAssertTrue(try String(contentsOf: file, encoding: .utf8).hasPrefix(original))
        let all = MemoLibraryScanner().scan(MemoLibraryConfiguration(settings: settings))
        XCTAssertEqual(all.records.filter { $0.text == "原有每日记录" }.count, 1)
        XCTAssertEqual(all.records.filter { $0.text == "追加到过去的指定文件" }.count, 1)
    }

    func testSourceEditingAndRecordAppendKeepIndependentDraftsAndConflictBaseline() throws {
        let file = root.appendingPathComponent("文档.md")
        try "# 原正文\n\n不应被覆盖。\n".write(to: file, atomically: true, encoding: .utf8)
        _ = request(type: "openDocument", payload: ["id": file.path])
        XCTAssertEqual(request(type: "setDocumentView", payload: ["mode": "source"])["ok"] as? Bool, true)
        _ = request(type: "updateDocument", payload: ["id": file.path, "text": "# 尚未保存的正文\n"])
        _ = request(type: "setDocumentView", payload: ["mode": "records"])
        let result = request(type: "createRecord", payload: ["text": "新记录草稿", "requestID": UUID().uuidString])
        XCTAssertEqual(result["ok"] as? Bool, false)
        XCTAssertEqual(model.draft, "新记录草稿")
        XCTAssertEqual(model.documentText, "# 尚未保存的正文\n")
        XCTAssertEqual(try String(contentsOf: file, encoding: .utf8), "# 原正文\n\n不应被覆盖。\n")
    }

    func testTimestampExampleInsideCodeFenceNeverBecomesTrace() throws {
        let file = root.appendingPathComponent("语法说明.md")
        let original = "# 时间格式示例\n\n```markdown\n## 2026-11-11 10:00\n这只是示例代码。\n```\n\n普通文章结尾。\n"
        try original.write(to: file, atomically: true, encoding: .utf8)
        _ = request(type: "openDocument", payload: ["id": file.path])
        XCTAssertEqual(bridge.snapshot()["recordCount"] as? Int, 0)
        XCTAssertTrue((bridge.snapshot()["documentBody"] as? String)?.contains("这只是示例代码") == true)
        XCTAssertEqual(MemoLibraryScanner().scan(MemoLibraryConfiguration(settings: settings)).records.count, 0)
        XCTAssertEqual(try String(contentsOf: file, encoding: .utf8), original)
    }

    func testAppendingDoesNotOverwriteExternallyChangedDocument() throws {
        let file = root.appendingPathComponent("合作文档.md")
        try "原文\n".write(to: file, atomically: true, encoding: .utf8)
        _ = request(type: "openDocument", payload: ["id": file.path])
        try "其他编辑器的新内容\n".write(to: file, atomically: true, encoding: .utf8)
        let result = request(type: "createRecord", payload: ["text": "我的待追加记录", "requestID": UUID().uuidString])
        XCTAssertEqual(result["ok"] as? Bool, false)
        XCTAssertEqual(model.draft, "我的待追加记录")
        XCTAssertEqual(try String(contentsOf: file, encoding: .utf8), "其他编辑器的新内容\n")
    }

    func testHeadingRecordKeepsStandaloneDateLinesInsideItsBody() throws {
        let file = root.appendingPathComponent("时间记录.md")
        let content = "# 时间记录\n\n## 2026-11-11 21:00\n\n会议安排\n2026-11-12 10:00\n仍属于这一条记录。\n\n## 2026-11-11 22:00\n\n最后一行也是内容\n2026-11-13 09:30\n"
        try content.write(to: file, atomically: true, encoding: .utf8)
        _ = request(type: "openDocument", payload: ["id": file.path])
        let records = try XCTUnwrap(bridge.snapshot()["records"] as? [[String: Any]])
        XCTAssertEqual(records.count, 2)
        let texts = records.compactMap { $0["text"] as? String }
        XCTAssertTrue(texts.contains("会议安排\n2026-11-12 10:00\n仍属于这一条记录。"))
        XCTAssertTrue(texts.contains("最后一行也是内容\n2026-11-13 09:30"))
    }

    func testSourceModeRefreshDoesNotAdvanceBaselineBehindVisibleEditor() throws {
        let file = root.appendingPathComponent("源码冲突.md")
        try "原先看到的正文".write(to: file, atomically: true, encoding: .utf8)
        _ = request(type: "openDocument", payload: ["id": file.path])
        _ = request(type: "setDocumentView", payload: ["mode": "source"])
        try "其他编辑器写入的新正文".write(to: file, atomically: true, encoding: .utf8)
        let loaded = expectation(description: "external file refresh")
        var fulfilled = false
        let subscription = model.$isLoading.dropFirst().sink { loading in
            if !loading && !fulfilled { fulfilled = true; loaded.fulfill() }
        }
        model.reload()
        wait(for: [loaded], timeout: 8)
        withExtendedLifetime(subscription) {}
        let result = request(type: "saveDocument", payload: ["id": file.path, "text": "原先看到的正文，加了一个字"])
        XCTAssertEqual(result["ok"] as? Bool, false)
        XCTAssertEqual(try String(contentsOf: file, encoding: .utf8), "其他编辑器写入的新正文")
        XCTAssertEqual(model.documentText, "原先看到的正文，加了一个字")
    }
}
