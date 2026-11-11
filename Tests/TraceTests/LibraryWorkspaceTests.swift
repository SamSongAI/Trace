import Combine
import CryptoKit
import XCTest
@testable import Trace

final class LibraryWorkspaceTests: XCTestCase {
    private var root: URL!
    private var settings: AppSettings!
    private var suite: String!

    override func setUpWithError() throws {
        root = FileManager.default.temporaryDirectory.resolvingSymlinksInPath().appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        suite = "Trace.WorkspaceTests.\(UUID().uuidString)"
        settings = AppSettings(defaults: UserDefaults(suiteName: suite)!)
        settings.vaultPath = root.path
        settings.dailyFileDateFormat = "yyyy-MM-dd"
        settings.dailyEntryThemePreset = .plainTextTimestamp
    }

    override func tearDownWithError() throws {
        try FileManager.default.removeItem(at: root)
        UserDefaults.standard.removePersistentDomain(forName: suite)
    }

    func testProjectAndInboxDraftsRemainIndependentAndSaveToTheirOwnFiles() throws {
        let project = root.appendingPathComponent("项目")
        try FileManager.default.createDirectory(at: project, withIntermediateDirectories: true)
        let model = MemoLibraryModel(settings: settings)
        model.draft = "随手记草稿"
        model.navigate(to: .project(project))
        XCTAssertEqual(model.draft, "")
        model.draft = "项目中的想法"
        XCTAssertTrue(model.save())
        XCTAssertEqual(model.lastSavedURL, project.appendingPathComponent("记录.md"))
        XCTAssertEqual(model.selection, .project(project))
        model.navigate(to: .all)
        XCTAssertEqual(model.draft, "随手记草稿")
        XCTAssertTrue(model.save())
        XCTAssertTrue(model.lastSavedURL!.isInside(model.inboxURL))
    }

    func testCatalogKeepsDocumentsSeparateFromTraceRecordsAndSkipsSymlinks() throws {
        let model = MemoLibraryModel(settings: settings)
        model.createProject(name: "项目")
        model.draft = "可识别记录"
        XCTAssertTrue(model.save())
        let project = root.appendingPathComponent("项目")
        let document = project.appendingPathComponent("产品方向.md")
        try "# 产品方向\n\n普通长文档，不是捕获记录。".write(to: document, atomically: true, encoding: .utf8)
        try FileManager.default.createSymbolicLink(at: root.appendingPathComponent("别名"), withDestinationURL: project)
        let scanner = MemoLibraryScanner()
        let configuration = MemoLibraryConfiguration(settings: settings)
        let snapshot = scanner.scan(configuration)
        XCTAssertEqual(snapshot.records.map(\.text), ["可识别记录"])
        XCTAssertEqual(snapshot.folders.map(\.name), ["项目"])
        XCTAssertTrue(snapshot.folders[0].files.contains(document))
        XCTAssertTrue(snapshot.documentSearchIndex[document]?.contains("普通长文档") == true)
        XCTAssertEqual(scanner.scan(configuration).documentSearchIndex, snapshot.documentSearchIndex)
    }

    func testRecordSelectionRevealsOriginWithoutChangingAllRecordsFilter() throws {
        let project = root.appendingPathComponent("项目")
        try FileManager.default.createDirectory(at: project, withIntermediateDirectories: true)
        let model = MemoLibraryModel(settings: settings)
        model.navigate(to: .project(project)); model.draft = "选择来源"; XCTAssertTrue(model.save())
        model.navigate(to: .all)
        let loaded = expectation(description: "catalog")
        var completed = false
        let subscription = model.$isLoading.dropFirst().sink { loading in
            if !loading && !completed { completed = true; loaded.fulfill() }
        }
        model.reload()
        wait(for: [loaded], timeout: 8)
        withExtendedLifetime(subscription) {}
        model.selectRecord(try XCTUnwrap(model.records.first))
        XCTAssertEqual(model.selection, .all)
        XCTAssertTrue(model.expandedFolders.contains(project))
        XCTAssertTrue(model.isRecordOrigin(try XCTUnwrap(model.folders.first)))
    }

    func testProjectFilterUsesPathComponentsNotSharedPrefixes() {
        let record = MemoRecord(text: "内容", date: Date(), fileURL: root.appendingPathComponent("项目二/记录.md"), tags: [])
        XCTAssertFalse(record.matches(query: "", filter: .project(root.appendingPathComponent("项目"))))
    }

    func testEditingPreservesTimestampAndOtherRecordsInEveryExistingStyle() throws {
        for style in DailyEntryThemePreset.allCases {
            settings.dailyEntryThemePreset = style
            let writer = DailyNoteWriter(settings: settings)
            let now = Date(timeIntervalSince1970: 1_800_000_000 + Double(style.rawValue.count) * 86400)
            try writer.save(text: "第一条\n保留结构", to: .note, now: now)
            try writer.save(text: "第二条不变", to: .note, now: now.addingTimeInterval(60))
            let url = try writer.dailyNoteFileURL(for: now)
            let original = try String(contentsOf: url, encoding: .utf8)
            let record = try XCTUnwrap(MarkdownMemoReader().records(in: original, fileURL: url, kind: .daily, fallbackDate: now).first(where: { $0.text.contains("第一条") }))
            try LibraryFileEditor.replace(record, with: "修改后的内容")
            let records = MarkdownMemoReader().records(in: try String(contentsOf: url, encoding: .utf8), fileURL: url, kind: .daily, fallbackDate: now)
            XCTAssertEqual(records.first(where: { $0.text == "修改后的内容" })?.date, record.date)
            XCTAssertTrue(records.contains(where: { $0.text == "第二条不变" }))
        }
    }

    func testConcurrentExternalEditIsNeverOverwritten() throws {
        let url = root.appendingPathComponent("文档.md")
        try "原始版本".write(to: url, atomically: true, encoding: .utf8)
        let model = MemoLibraryModel(settings: settings)
        model.openDocument(url); model.documentText = "我的草稿"
        try "外部修改".write(to: url, atomically: true, encoding: .utf8)
        XCTAssertFalse(model.saveOpenDocument())
        XCTAssertEqual(model.documentText, "我的草稿")
        XCTAssertEqual(try String(contentsOf: url, encoding: .utf8), "外部修改")
    }

    func testRestoredDocumentDraftRetainsItsOriginalConflictBaseline() throws {
        let url = root.appendingPathComponent("文档.md")
        try "原始版本".write(to: url, atomically: true, encoding: .utf8)
        let first = MemoLibraryModel(settings: settings)
        first.openDocument(url)
        first.documentText = "未保存的草稿"
        first.navigate(to: .all)
        try "外部新版本".write(to: url, atomically: true, encoding: .utf8)

        let restored = MemoLibraryModel(settings: settings)
        restored.openDocument(url)
        XCTAssertTrue(restored.documentConflict)
        XCTAssertFalse(restored.saveOpenDocument())
        XCTAssertEqual(restored.documentText, "未保存的草稿")
        XCTAssertEqual(try String(contentsOf: url, encoding: .utf8), "外部新版本")

        restored.discardDocumentDraft()
        XCTAssertEqual(restored.documentText, "外部新版本")
        XCTAssertFalse(restored.documentConflict)
        XCTAssertFalse(restored.hasDocumentChanges)
    }

    func testSingleLineQuoteRemainsQuotedWhenEditedToMultipleLines() throws {
        settings.dailyEntryThemePreset = .markdownQuote
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let writer = DailyNoteWriter(settings: settings)
        try writer.save(text: "单行引用", to: .note, now: now)
        let url = try writer.dailyNoteFileURL(for: now)
        let original = try String(contentsOf: url, encoding: .utf8)
        let record = try XCTUnwrap(MarkdownMemoReader().records(in: original, fileURL: url, kind: .daily, fallbackDate: now).first)
        try LibraryFileEditor.replace(record, with: "第一行\n第二行")
        let updated = try String(contentsOf: url, encoding: .utf8)
        XCTAssertTrue(updated.contains("> 第一行\n> 第二行"))
        let records = MarkdownMemoReader().records(in: updated, fileURL: url, kind: .daily, fallbackDate: now)
        XCTAssertEqual(records.count, 1)
        XCTAssertEqual(records[0].text, "第一行\n第二行")
        XCTAssertEqual(records[0].date, record.date)
    }

    func testFailedReloadKeepsThePersistedDocumentDraft() throws {
        let url = root.appendingPathComponent("待恢复.md")
        try "磁盘内容".write(to: url, atomically: true, encoding: .utf8)
        let model = MemoLibraryModel(settings: settings)
        model.openDocument(url)
        model.documentText = "不能丢失的草稿"
        try FileManager.default.removeItem(at: url)
        model.discardDocumentDraft()
        XCTAssertEqual(model.documentText, "不能丢失的草稿")
        XCTAssertEqual(settings.libraryWorkspaceDrafts[url.path], "不能丢失的草稿")
        XCTAssertNotNil(model.saveError)
    }

    func testPiContextDeduplicatesOnlyIdenticalSourceAndText() {
        let model = LibraryPiModel()
        let url = root.appendingPathComponent("文档.md")
        let excerpt = LibraryContext(text: "选段", fileURL: url, date: Date())
        model.add(excerpt); model.add(excerpt)
        model.add(LibraryContext(text: "另一段", fileURL: url, date: Date()))
        XCTAssertEqual(model.context.count, 2)
    }

    func testPiRestoresSelectedConversationAndFlushesDraftsOnScopeSwitch() throws {
        let storage = root.appendingPathComponent(".pi-history")
        let project = root.appendingPathComponent("项目")
        let other = root.appendingPathComponent("另一个项目")
        try FileManager.default.createDirectory(at: project, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: other, withIntermediateDirectories: true)
        let model = LibraryPiModel(storageDirectory: storage)
        model.switchScope(to: project)
        let first = try XCTUnwrap(model.currentID)
        model.draft = "第一段未发送草稿"
        model.add(LibraryContext(text: "引用选段", fileURL: project.appendingPathComponent("文档.md"), date: Date()))
        model.newConversation()
        model.draft = "第二段未发送草稿"
        model.selectConversation(first)
        model.switchScope(to: other)
        model.switchScope(to: project)
        XCTAssertEqual(model.currentID, first)
        XCTAssertEqual(model.draft, "第一段未发送草稿")
        XCTAssertEqual(model.context.map(\.text), ["引用选段"])

        let restored = LibraryPiModel(storageDirectory: storage)
        restored.switchScope(to: project)
        XCTAssertEqual(restored.currentID, first)
        XCTAssertEqual(restored.draft, "第一段未发送草稿")
    }

    func testPiLoadsLegacyConversationArchive() throws {
        let storage = root.appendingPathComponent(".legacy-pi-history")
        try FileManager.default.createDirectory(at: storage, withIntermediateDirectories: true)
        var conversation = LibraryPiModel.Conversation()
        conversation.draft = "旧版本的未发送草稿"
        let key = SHA256.hash(data: Data(root.path.utf8)).map { String(format: "%02x", $0) }.joined()
        try JSONEncoder().encode([conversation]).write(to: storage.appendingPathComponent(key + ".json"))
        let model = LibraryPiModel(storageDirectory: storage)
        model.switchScope(to: root)
        XCTAssertEqual(model.currentID, conversation.id)
        XCTAssertEqual(model.draft, "旧版本的未发送草稿")
    }

    func testPiStreamUsesAuthoritativeFinalTextAndReportsProviderFailure() {
        let model = LibraryPiModel()
        model.messages = [LibraryPiMessage(role: "assistant", text: "")]
        model.receive(["type": "message_update", "assistantMessageEvent": ["type": "text_delta", "delta": "中文选段"]])
        XCTAssertEqual(model.messages.last?.text, "中文选段")
        model.receive(["type": "message_end", "message": ["role": "assistant", "content": [["type": "text", "text": "完整回复"]]]])
        XCTAssertEqual(model.messages.last?.text, "完整回复")
        model.receive(["type": "message_end", "message": ["role": "assistant", "stopReason": "error", "errorMessage": "认证失败"]])
        XCTAssertEqual(model.error, "认证失败")
    }

    func testOpeningUnchangedDocumentDoesNotCreateAStaleDraft() throws {
        let url = root.appendingPathComponent("文档.md")
        try "初始内容".write(to: url, atomically: true, encoding: .utf8)
        let model = MemoLibraryModel(settings: settings)
        model.openDocument(url)
        model.navigate(to: .all)
        try "外部更新".write(to: url, atomically: true, encoding: .utf8)
        model.openDocument(url)
        XCTAssertEqual(model.documentText, "外部更新")
        XCTAssertFalse(model.hasDocumentChanges)
    }
}
