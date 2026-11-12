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
        bridge = WorkspaceCoordinator(settings: settings, model: model, onPiConfiguration: {},
                                      pi: LibraryPiModel(storageDirectory: root.appendingPathComponent("sessions")))
    }

    override func tearDownWithError() throws {
        bridge = nil
        model = nil
        settings = nil
        UserDefaults.standard.removePersistentDomain(forName: suite)
        try FileManager.default.removeItem(at: root)
    }

    func testAliasedLibraryFolderExpansionSurvivesSnapshotRoundTrip() throws {
        let alias = root.appendingPathComponent("alias")
        let real = root.appendingPathComponent("real")
        try FileManager.default.createDirectory(at: real.appendingPathComponent("项目/子目录"), withIntermediateDirectories: true)
        try FileManager.default.createSymbolicLink(at: alias, withDestinationURL: real)
        settings.vaultPath = alias.path
        let loaded = expectation(description: "alias catalog")
        var fulfilled = false
        let observation = model.$isLoading.sink { loading in
            if !loading && !fulfilled && !self.model.folders.isEmpty { fulfilled = true; loaded.fulfill() }
        }
        model.reload()
        wait(for: [loaded], timeout: 5)
        observation.cancel()
        let folders = try XCTUnwrap(bridge.snapshot()["folders"] as? [[String: Any]])
        let id = try XCTUnwrap(folders.first?["id"] as? String)
        XCTAssertEqual(id, real.appendingPathComponent("项目").path)
        let document = real.appendingPathComponent("项目/记录.md")
        try "# 记录\n".write(to: document, atomically: true, encoding: .utf8)
        _ = request(type: "openDocument", payload: ["id": document.path])
        let refreshed = expectation(description: "refresh default file")
        var didRefresh = false
        let subscription = model.$isLoading.dropFirst().sink { loading in
            if !loading && !didRefresh { didRefresh = true; refreshed.fulfill() }
        }
        model.reload()
        wait(for: [refreshed], timeout: 5)
        withExtendedLifetime(subscription) {}
        let tree = try XCTUnwrap(bridge.snapshot()["folders"] as? [[String: Any]])
        let files = try XCTUnwrap(tree.first?["files"] as? [[String: Any]])
        XCTAssertEqual(files.filter { $0["id"] as? String == document.path }.count, 1)

        XCTAssertEqual(request(type: "setExpandedFolders", payload: ["ids": [id]])["ok"] as? Bool, true)
        XCTAssertEqual(bridge.snapshot()["expandedFolders"] as? [String], [id])
        XCTAssertEqual(request(type: "setExpandedFolders", payload: ["ids": []])["ok"] as? Bool, true)
        XCTAssertEqual(bridge.snapshot()["expandedFolders"] as? [String], [])
    }

    func testNavigationRestoresDocumentModeExpansionAndDraftAfterRestart() throws {
        let folder = root.appendingPathComponent("恢复")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let file = folder.appendingPathComponent("笔记.md")
        try "正文".write(to: file, atomically: true, encoding: .utf8)
        model.openDocument(file)
        model.draft = "未保存记录"
        model.setDocumentView("source")
        model.documentText = "未保存源码"
        model.expandedFolders = [folder]
        model.persistNavigation()
        let reopened = MemoLibraryModel(settings: settings)
        XCTAssertEqual(reopened.openedDocument, file)
        XCTAssertEqual(reopened.documentViewMode, "source")
        XCTAssertEqual(reopened.draft, "未保存记录")
        XCTAssertEqual(reopened.documentText, "未保存源码")
        XCTAssertTrue(reopened.expandedFolders.contains { $0.path == folder.path })
        try FileManager.default.removeItem(at: file)
        let missing = MemoLibraryModel(settings: settings)
        XCTAssertNil(missing.openedDocument)
        XCTAssertTrue(settings.libraryWorkspaceDrafts.values.contains("未保存源码"))
    }

    func testSameMinuteRecordsShowLatestAppendFirstWithoutRewritingSource() throws {
        let file = root.appendingPathComponent("排序.md")
        let original = "# 排序\n\n## 2026-11-11 09:00\n\n先写入\n\n## 2026-11-11 09:00\n\n后写入\n"
        try original.write(to: file, atomically: true, encoding: .utf8)
        model.openDocument(file)
        XCTAssertEqual(model.filteredRecords.map(\.text), ["后写入", "先写入"])
        XCTAssertEqual(try String(contentsOf: file, encoding: .utf8), original)
    }

    func testFinderRevealValidatesTargetAndSupportsFilesAndFolders() throws {
        var revealed: [URL] = []
        let coordinator = WorkspaceCoordinator(settings: settings, model: model, onPiConfiguration: {},
            pi: LibraryPiModel(storageDirectory: root.appendingPathComponent("finder-sessions")),
            revealInFinder: { revealed.append($0) })
        let file = root.appendingPathComponent("显示.md")
        try "正文".write(to: file, atomically: true, encoding: .utf8)
        XCTAssertEqual(coordinator.handle(type: "revealInFinder", payload: ["id": file.path])["ok"] as? Bool, true)
        XCTAssertEqual(coordinator.handle(type: "revealInFinder", payload: ["id": root.path])["ok"] as? Bool, true)
        XCTAssertEqual(revealed.map(\.path), [file.path, root.path])
        XCTAssertEqual(coordinator.handle(type: "revealInFinder", payload: ["id": "/etc/passwd"])["ok"] as? Bool, false)
        XCTAssertEqual(coordinator.handle(type: "revealInFinder", payload: ["id": root.appendingPathComponent("不存在.md").path])["ok"] as? Bool, false)
        XCTAssertEqual(revealed.count, 2)
    }

    func testTrashDeletesOnlyOneRecordAndUndoRestoresExactBytes() throws {
        let file = root.appendingPathComponent("记录.md")
        let original = "# 原有正文\r\n\r\n## 2026-11-12 09:00\r\n\r\n第一条\r\n\r\n## 2026-11-12 10:00\r\n\r\n第二条\r\n"
        try original.write(to: file, atomically: true, encoding: .utf8)
        _ = request(type: "openDocument", payload: ["id": file.path])
        let record = try XCTUnwrap(model.documentRecords.first(where: { $0.text == "第一条" }))
        XCTAssertEqual(request(type: "deleteRecord", payload: ["id": record.id])["ok"] as? Bool, true)
        let deleted = try String(contentsOf: file, encoding: .utf8)
        XCTAssertTrue(!deleted.contains("09:00")); XCTAssertTrue(!deleted.contains("第一条")); XCTAssertTrue(deleted.contains("第二条")); XCTAssertTrue(deleted.hasPrefix("# 原有正文\r\n"))
        let trash = try RecordTrash.entries(root: root)
        XCTAssertEqual(trash.count, 1)
        XCTAssertEqual(request(type: "restoreRecord", payload: ["id": trash[0].id])["ok"] as? Bool, true)
        XCTAssertEqual(try String(contentsOf: file, encoding: .utf8), original)
        XCTAssertEqual(try RecordTrash.entries(root: root).count, 0)
        try RecordTrash.restore(trash[0].id, root: root)
        XCTAssertEqual(try String(contentsOf: file, encoding: .utf8), original)
    }

    func testTrashRestorePreservesLaterEditsAndOriginalDate() throws {
        let file = root.appendingPathComponent("记录.md")
        try "## 2026-11-12 09:00\n\n删除后恢复\n".write(to: file, atomically: true, encoding: .utf8)
        _ = request(type: "openDocument", payload: ["id": file.path])
        let record = try XCTUnwrap(model.documentRecords.first)
        let id = try RecordTrash.delete(record, root: root)
        let later = "# 外部新增的正文\n\n## 2026-11-12 10:00\n\n之后记录\n"
        try later.write(to: file, atomically: true, encoding: .utf8)
        XCTAssertEqual(try RecordTrash.entries(root: root).first?.id, id)
        try RecordTrash.restore(id, root: root)
        let restored = try String(contentsOf: file, encoding: .utf8)
        XCTAssertTrue(restored.hasPrefix(later))
        XCTAssertTrue(restored.contains("## 2026-11-12 09:00\n\n删除后恢复"))
        try RecordTrash.restore(id, root: root)
        XCTAssertEqual(try String(contentsOf: file, encoding: .utf8), restored)
    }

    func testStaleDeleteDoesNotOfferFalseUndoOrLoseExternalChanges() throws {
        let file = root.appendingPathComponent("记录.md")
        try "## 2026-11-12 09:00\n\n原记录\n".write(to: file, atomically: true, encoding: .utf8)
        _ = request(type: "openDocument", payload: ["id": file.path])
        let record = try XCTUnwrap(model.documentRecords.first)
        let external = "## 2026-11-12 09:00\n\n外部修改\n"
        try external.write(to: file, atomically: true, encoding: .utf8)
        var rejected = false
        do { _ = try RecordTrash.delete(record, root: root) } catch { rejected = true }
        XCTAssertTrue(rejected)
        XCTAssertEqual(try RecordTrash.entries(root: root).count, 0)
        XCTAssertEqual(try String(contentsOf: file, encoding: .utf8), external)
    }

    func testRestoreRejectsOpenFenceAndCanRetryAfterRepair() throws {
        let file = root.appendingPathComponent("记录.md")
        try "## 2026-11-12 09:00\n\n待恢复\n".write(to: file, atomically: true, encoding: .utf8)
        _ = request(type: "openDocument", payload: ["id": file.path])
        let id = try RecordTrash.delete(XCTUnwrap(model.documentRecords.first), root: root)
        let external = "````md\n```\n"
        try external.write(to: file, atomically: true, encoding: .utf8)
        var rejected = false
        do { try RecordTrash.restore(id, root: root) } catch { rejected = true }
        XCTAssertTrue(rejected)
        XCTAssertEqual(try String(contentsOf: file, encoding: .utf8), external)
        XCTAssertEqual(try RecordTrash.entries(root: root).count, 1)
        try (external + "````\n").write(to: file, atomically: true, encoding: .utf8)
        try RecordTrash.restore(id, root: root)
        XCTAssertTrue(try String(contentsOf: file, encoding: .utf8).contains("待恢复"))
    }

    func testSearchLocateIncludesTargetBeyondFirstPage() throws {
        let file = root.appendingPathComponent("记录.md")
        let text = (0..<90).map { "## 2026-11-12 09:00\n\n第\($0)条 搜索命中\n" }.joined(separator: "\n")
        try text.write(to: file, atomically: true, encoding: .utf8)
        _ = request(type: "openDocument", payload: ["id": file.path])
        let loaded = expectation(description: "search index")
        var fulfilled = false
        let observation = model.$isLoading.dropFirst().sink { loading in
            if !loading && !fulfilled { DispatchQueue.main.async { if !fulfilled { fulfilled = true; loaded.fulfill() } } }
        }
        model.reload()
        wait(for: [loaded], timeout: 5)
        observation.cancel()
        _ = request(type: "search", payload: ["query": "第0条"])
        let records = try XCTUnwrap(bridge.snapshot()["records"] as? [[String: Any]])
        let id = try XCTUnwrap(records.first?["id"] as? String)
        XCTAssertEqual(request(type: "locateRecord", payload: ["id": id])["ok"] as? Bool, true)
        XCTAssertEqual(model.query, "")
        XCTAssertEqual(model.selectedRecord?.text, "第0条 搜索命中")
        let located = try XCTUnwrap(bridge.snapshot()["records"] as? [[String: Any]])
        XCTAssertTrue(located.contains { $0["id"] as? String == model.selectedRecord?.id })
        _ = request(type: "search", payload: ["query": "搜索命中", "limit": 90])
        XCTAssertEqual((bridge.snapshot()["records"] as? [[String: Any]])?.count, 90)
    }

    func testLargeCatalogSnapshotRetainsEveryFolder() throws {
        for index in 0..<200 {
            let folder = root.appendingPathComponent("项目-\(index)")
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try "# 正文".write(to: folder.appendingPathComponent("笔记.md"), atomically: true, encoding: .utf8)
        }
        model.reload()
        let deadline = Date().addingTimeInterval(10)
        while model.folders.filter({ $0.name.hasPrefix("项目-") }).count != 200 && Date() < deadline { RunLoop.current.run(until: Date().addingTimeInterval(0.01)) }
        XCTAssertEqual(model.folders.filter { $0.name.hasPrefix("项目-") }.count, 200)
        let start = Date()
        for _ in 0..<10 {
            let folders = try XCTUnwrap(bridge.snapshot()["folders"] as? [[String: Any]]).filter { ($0["name"] as? String)?.hasPrefix("项目-") == true }
            XCTAssertEqual(folders.count, 200)
            XCTAssertTrue(folders.allSatisfy { ($0["files"] as? [[String: Any]])?.count == 1 })
        }
        print("PERF 200 folders / 10 snapshots: \(Date().timeIntervalSince(start) * 1000) ms")
    }

    private var sequence = 0

    private func request(type: String, payload: [String: Any] = [:]) -> [String: Any] {
        var message = payload
        if message["scopeID"] == nil { message["scopeID"] = model.workingDirectory.path }
        if message["routeID"] == nil { message["routeID"] = bridge.currentRouteID }
        if ["createDocument", "createFolder", "renameEntry"].contains(type), message["requestID"] == nil {
            message["requestID"] = UUID().uuidString
        }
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

    func testEmptyLibraryExcludesLegacyAbsoluteThreadDestinations() throws {
        let outside = root.appendingPathComponent("旧库")
        let fresh = root.appendingPathComponent("空库")
        try FileManager.default.createDirectory(at: outside, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: fresh, withIntermediateDirectories: true)
        let oldFile = outside.appendingPathComponent("旧记录.md")
        let original = "# 旧记录\n\n## 2026-08-31 15:42\n\n不应出现在新库的记录\n"
        try original.write(to: oldFile, atomically: true, encoding: .utf8)
        settings.vaultPath = fresh.path
        settings.threadConfigs = [ThreadConfig(name: "旧来源", targetFile: oldFile.path, order: 0)]
        // Also cover an old daily-folder setting escaping the chosen library.
        settings.dailyFolderName = "../旧库"
        let configuration = MemoLibraryConfiguration(settings: settings)
        XCTAssertEqual(configuration.threads.count, 0)
        let snapshot = MemoLibraryScanner().scan(configuration)
        XCTAssertEqual(snapshot.records.count, 0)
        XCTAssertEqual(snapshot.documentSearchIndex.count, 0)
        XCTAssertEqual(try String(contentsOf: oldFile, encoding: .utf8), original)
        // Absolute paths inside the selected library remain compatible.
        let local = fresh.appendingPathComponent("本地.md")
        try original.write(to: local, atomically: true, encoding: .utf8)
        settings.dailyFolderName = "Daily"
        settings.threadConfigs.append(ThreadConfig(name: "本地", targetFile: local.path, order: 1))
        let localSnapshot = MemoLibraryScanner().scan(MemoLibraryConfiguration(settings: settings))
        XCTAssertEqual(localSnapshot.records.count, 1)
        XCTAssertEqual(localSnapshot.records.first?.fileURL.path, local.resolvingSymlinksInPath().path)
    }

    func testNewLibraryDoesNotReuseOldRecordsAndCaptureWritesToNewRoot() throws {
        let scanner = MemoLibraryScanner()
        let writer = DailyNoteWriter(settings: settings)
        try writer.saveCapture(text: "旧库内容")
        let old = scanner.scan(MemoLibraryConfiguration(settings: settings))
        XCTAssertEqual(old.records.map(\.text), ["旧库内容"])
        let fresh = root.appendingPathComponent("新笔记库")
        try FileManager.default.createDirectory(at: fresh, withIntermediateDirectories: true)
        settings.vaultPath = fresh.path
        model.reload()
        XCTAssertEqual(scanner.scan(MemoLibraryConfiguration(settings: settings)).records.count, 0)
        try writer.saveCapture(text: "新的开始")
        let current = scanner.scan(MemoLibraryConfiguration(settings: settings))
        XCTAssertEqual(current.records.map(\.text), ["新的开始"])
        XCTAssertTrue(try XCTUnwrap(current.records.first).fileURL.isInside(fresh))
        XCTAssertTrue(FileManager.default.fileExists(atPath: try XCTUnwrap(old.records.first).fileURL.path))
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

    func testCreatesDocumentInRequestedFolderAndRetryDoesNotDuplicateIt() throws {
        let folder = root.appendingPathComponent("资料")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let payload: [String: Any] = ["parentID": folder.path, "name": "方案", "requestID": UUID().uuidString,
                                      "routeID": bridge.currentRouteID, "scopeID": model.workingDirectory.path]
        XCTAssertEqual(request(type: "createDocument", payload: payload)["ok"] as? Bool, true)
        let file = folder.appendingPathComponent("方案.md")
        XCTAssertEqual(model.openedDocument, file)
        XCTAssertTrue(FileManager.default.fileExists(atPath: file.path))
        XCTAssertEqual(try Data(contentsOf: file).count, 0)
        XCTAssertEqual(request(type: "createDocument", payload: payload)["ok"] as? Bool, true)
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: folder.path), ["方案.md"])
        XCTAssertEqual(request(type: "createRecord", payload: ["text": "新文档第一条", "requestID": UUID().uuidString])["ok"] as? Bool, true)
        XCTAssertEqual(model.lastSavedURL, file)
    }

    func testExplicitCreationParentWinsOverSelectedNestedDocument() throws {
        let nested = root.appendingPathComponent("已有项目/内层")
        try FileManager.default.createDirectory(at: nested, withIntermediateDirectories: true)
        XCTAssertEqual(request(type: "createDocument", payload: ["parentID": nested.path, "name": "原记录"])["ok"] as? Bool, true)
        XCTAssertEqual(request(type: "createFolder", payload: ["parentID": root.path, "name": "新项目"])["ok"] as? Bool, true)
        XCTAssertTrue(FileManager.default.fileExists(atPath: root.appendingPathComponent("新项目").path))
        XCTAssertEqual(FileManager.default.fileExists(atPath: nested.appendingPathComponent("新项目").path), false)
        // Explicit context-menu target remains authoritative even after navigation changed.
        XCTAssertEqual(request(type: "createFolder", payload: ["parentID": nested.path, "name": "子文件夹"])["ok"] as? Bool, true)
        XCTAssertTrue(FileManager.default.fileExists(atPath: nested.appendingPathComponent("子文件夹").path))
        XCTAssertEqual(request(type: "createDocument", payload: ["parentID": nested.appendingPathComponent("子文件夹").path, "name": "想法"])["ok"] as? Bool, true)
        XCTAssertEqual(request(type: "createRecord", payload: ["text": "写入指定层级", "requestID": UUID().uuidString])["ok"] as? Bool, true)
        XCTAssertEqual(model.lastSavedURL, nested.appendingPathComponent("子文件夹/想法.md"))
    }

    func testCreatesNestedFolderAndRejectsInvalidNamesWithoutOverwriting() throws {
        let parent = root.appendingPathComponent("外层")
        try FileManager.default.createDirectory(at: parent, withIntermediateDirectories: true)
        XCTAssertEqual(request(type: "createFolder", payload: ["parentID": parent.path, "name": "内层"])["ok"] as? Bool, true)
        let nested = parent.appendingPathComponent("内层")
        XCTAssertTrue(FileManager.default.fileExists(atPath: nested.path))
        XCTAssertEqual(request(type: "createDocument", payload: ["parentID": nested.path, "name": "笔记.md"])["ok"] as? Bool, true)
        let file = nested.appendingPathComponent("笔记.md")
        try "已经存在的内容".write(to: file, atomically: true, encoding: .utf8)
        XCTAssertEqual(request(type: "createDocument", payload: ["parentID": nested.path, "name": "笔记"])["ok"] as? Bool, false)
        XCTAssertEqual(try String(contentsOf: file, encoding: .utf8), "已经存在的内容")
        XCTAssertEqual(request(type: "createDocument", payload: ["parentID": nested.path, "name": "../越界"])["ok"] as? Bool, false)
        XCTAssertEqual(request(type: "createFolder", payload: ["parentID": nested.path, "name": ".隐藏"])["ok"] as? Bool, false)
        XCTAssertEqual(request(type: "createDocument", payload: ["parentID": nested.path, "name": "不可\n见"])["ok"] as? Bool, false)
    }

    func testFileRenamePreservesSourceCaptureAndRecordEditDrafts() throws {
        let folder = root.appendingPathComponent("项目")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let old = folder.appendingPathComponent("旧文档.md"), new = folder.appendingPathComponent("新文档.md")
        let original = "# 计划\n\n## 2026-11-11 10:00\n\n原始记录正文\n"
        try original.write(to: old, atomically: true, encoding: .utf8)
        settings.threadConfigs = [ThreadConfig(name: "预设", targetFile: "项目/旧文档.md")]
        _ = request(type: "openDocument", payload: ["id": old.path])
        let record = try XCTUnwrap((bridge.snapshot()["records"] as? [[String: Any]])?.first)
        let recordID = try XCTUnwrap(record["id"] as? String)
        _ = request(type: "updateRecordDraft", payload: ["id": recordID, "text": "未保存的卡片修改"])
        _ = request(type: "updateDraft", payload: ["text": "未提交的新增内容"])
        _ = request(type: "setDocumentView", payload: ["mode": "source"])
        let sourceDraft = original + "\n未保存的源码修改\n"
        _ = request(type: "updateDocument", payload: ["id": old.path, "text": sourceDraft])
        let payload: [String: Any] = ["id": old.path, "name": "新文档", "requestID": UUID().uuidString,
                                      "routeID": bridge.currentRouteID, "scopeID": model.workingDirectory.path]
        XCTAssertEqual(request(type: "renameEntry", payload: payload)["ok"] as? Bool, true)
        XCTAssertEqual(model.openedDocument, new)
        XCTAssertEqual(model.documentText, sourceDraft)
        XCTAssertEqual(model.draft, "未提交的新增内容")
        XCTAssertEqual(try String(contentsOf: new, encoding: .utf8), original)
        XCTAssertEqual(FileManager.default.fileExists(atPath: old.path), false)
        XCTAssertEqual((bridge.snapshot()["document"] as? [String: Any])?["viewMode"] as? String, "source")
        XCTAssertEqual((bridge.snapshot()["records"] as? [[String: Any]])?.first?["draftText"] as? String, "未保存的卡片修改")
        XCTAssertEqual(settings.threadConfigs.first?.targetFile, "项目/新文档.md")
        XCTAssertEqual(request(type: "renameEntry", payload: payload)["ok"] as? Bool, true)
        XCTAssertEqual(request(type: "saveDocument", payload: ["id": new.path, "text": sourceDraft])["ok"] as? Bool, true)
        XCTAssertEqual(try String(contentsOf: new, encoding: .utf8), sourceDraft)
    }

    func testFolderRenameMovesDescendantDraftsAndPiScopeWithoutTouchingSiblingPrefix() throws {
        let folder = root.appendingPathComponent("项目"), renamed = root.appendingPathComponent("新项目")
        let sub = folder.appendingPathComponent("子目录")
        try FileManager.default.createDirectory(at: sub, withIntermediateDirectories: true)
        let oldFile = sub.appendingPathComponent("笔记.md"), newFile = renamed.appendingPathComponent("子目录/笔记.md")
        try "原始正文".write(to: oldFile, atomically: true, encoding: .utf8)
        var drafts = settings.libraryWorkspaceDrafts
        let siblingKey = root.appendingPathComponent("项目二/无关.md").path
        drafts[siblingKey] = "相似前缀的草稿不能被改动"
        settings.libraryWorkspaceDrafts = drafts
        _ = request(type: "openDocument", payload: ["id": oldFile.path])
        _ = request(type: "updateDraft", payload: ["text": "子目录新增草稿"])
        _ = request(type: "updateDocument", payload: ["id": oldFile.path, "text": "源码未提交修改"])
        bridge.pi.draft = "Pi 对话草稿"
        bridge.pi.add(LibraryContext(text: "原始正文", fileURL: oldFile, date: Date()))
        let conversation = bridge.pi.currentID
        XCTAssertEqual(request(type: "renameEntry", payload: ["id": folder.path, "name": "新项目"])["ok"] as? Bool, true)
        XCTAssertEqual(model.openedDocument, newFile)
        XCTAssertEqual(model.documentText, "源码未提交修改")
        XCTAssertEqual(model.draft, "子目录新增草稿")
        XCTAssertEqual(settings.libraryWorkspaceDrafts[siblingKey], "相似前缀的草稿不能被改动")
        XCTAssertEqual(bridge.pi.currentID, conversation)
        XCTAssertEqual(bridge.pi.draft, "Pi 对话草稿")
        XCTAssertEqual(bridge.pi.context.first?.fileURL, newFile)
        bridge.pi.switchScope(to: root)
        bridge.pi.switchScope(to: newFile.deletingLastPathComponent())
        XCTAssertEqual(bridge.pi.currentID, conversation)
        XCTAssertEqual(bridge.pi.draft, "Pi 对话草稿")
    }

    func testRenamedDefaultFileStaysDefaultWhenReopeningProject() throws {
        let folder = root.appendingPathComponent("默认项目")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        _ = request(type: "navigate", payload: ["kind": "project", "id": folder.path])
        let old = folder.appendingPathComponent("记录.md"), new = folder.appendingPathComponent("灵感.md")
        XCTAssertEqual(FileManager.default.fileExists(atPath: old.path), false)
        XCTAssertEqual(request(type: "renameEntry", payload: ["id": old.path, "name": "灵感"])["ok"] as? Bool, true)
        XCTAssertEqual(model.openedDocument, new)
        XCTAssertTrue(FileManager.default.fileExists(atPath: new.path))
        _ = request(type: "navigate", payload: ["kind": "all"])
        _ = request(type: "navigate", payload: ["kind": "project", "id": folder.path])
        XCTAssertEqual(model.openedDocument, new)
        XCTAssertEqual(FileManager.default.fileExists(atPath: old.path), false)
    }

    func testRenameCollisionAndOutsideFolderAreRejected() throws {
        let first = root.appendingPathComponent("甲.md"), second = root.appendingPathComponent("乙.md")
        try "甲内容".write(to: first, atomically: true, encoding: .utf8)
        try "乙内容".write(to: second, atomically: true, encoding: .utf8)
        XCTAssertEqual(request(type: "renameEntry", payload: ["id": first.path, "name": "乙.md"])["ok"] as? Bool, false)
        XCTAssertEqual(try String(contentsOf: first, encoding: .utf8), "甲内容")
        XCTAssertEqual(try String(contentsOf: second, encoding: .utf8), "乙内容")
        XCTAssertEqual(request(type: "renameEntry", payload: ["id": root.path, "name": "重命名笔记库"])["ok"] as? Bool, false)
        let outside = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: outside, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: outside) }
        let link = root.appendingPathComponent("外部目录")
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: outside)
        XCTAssertEqual(request(type: "createDocument", payload: ["parentID": link.path, "name": "越界"])["ok"] as? Bool, false)
        XCTAssertEqual(FileManager.default.fileExists(atPath: outside.appendingPathComponent("越界.md").path), false)
    }
}
