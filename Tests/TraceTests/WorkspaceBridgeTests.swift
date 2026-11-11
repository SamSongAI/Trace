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
        XCTAssertEqual(request(type: "createRecord", payload: ["text": "项目想法", "requestID": UUID().uuidString,
                                                                  "routeID": project.path])["ok"] as? Bool, true)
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
}
