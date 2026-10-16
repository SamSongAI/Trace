import Combine
import XCTest
@testable import Trace

final class MemoLibraryModelTests: XCTestCase {
    func testMainWindowDraftPersistsIndependentlyOfQuickCapture() throws {
        let context = try makeContext()
        defer { context.cleanUp() }
        context.settings.draftText = "快捷捕获草稿"
        let model = MemoLibraryModel(settings: context.settings)
        model.selection = .tag("产品/体验")
        model.draft = "主窗口草稿"
        model.selection = .tag("阅读")
        XCTAssertEqual(model.draftTag, "产品/体验")
        let restored = MemoLibraryModel(settings: context.settings)
        XCTAssertEqual(restored.draft, "主窗口草稿")
        XCTAssertEqual(restored.draftTag, "产品/体验")
        XCTAssertEqual(context.settings.draftText, "快捷捕获草稿")
    }

    func testMainWindowSavesDailyMarkdownWithoutChangingQuickCaptureThreadMode() throws {
        let context = try makeContext()
        defer { context.cleanUp() }
        context.settings.noteWriteMode = .thread
        let model = MemoLibraryModel(settings: context.settings)
        model.selection = .tag("产品/体验")
        model.draft = "使用同一份本地数据"
        try waitForReload(model) { XCTAssertTrue(model.save()) }
        XCTAssertEqual(context.settings.noteWriteMode, .thread)
        XCTAssertEqual(model.records.count, 1)
        XCTAssertTrue(model.records[0].tags.contains("产品/体验"))
        XCTAssertTrue(model.records[0].fileURL.path.contains("/Daily/"))
        XCTAssertTrue(model.draft.isEmpty)
        XCTAssertEqual(model.records[0].fileURL.pathExtension, "md")
        XCTAssertEqual(context.settings.libraryDraftText, "")
        XCTAssertFalse(model.save(), "Empty or repeated submission must not duplicate a record")
    }

    func testExistingClassificationTagWritesToItsOriginalSection() throws {
        let context = try makeContext()
        defer { context.cleanUp() }
        let model = MemoLibraryModel(settings: context.settings)
        model.selection = .tag("Memo")
        model.draft = "继续使用原来的分类"
        try waitForReload(model) { XCTAssertTrue(model.save()) }
        let url = try XCTUnwrap(model.lastSavedURL)
        let content = try String(contentsOf: url, encoding: .utf8)
        XCTAssertTrue(content.hasPrefix("# Memo\n"))
        XCTAssertFalse(content.contains("# Note"))
        XCTAssertEqual(model.filteredRecords.first?.text, "继续使用原来的分类")
    }

    func testFailedSaveKeepsMainWindowDraftAndDoesNotCreateMissingLibrary() throws {
        let context = try makeContext()
        defer { context.cleanUp() }
        let model = MemoLibraryModel(settings: context.settings)
        model.draft = "保存失败也不能丢失"
        let missing = context.root.appendingPathComponent("不存在的库").path
        context.settings.vaultPath = missing
        XCTAssertFalse(model.save())
        XCTAssertFalse(model.isSaving)
        XCTAssertNotNil(model.saveError)
        XCTAssertEqual(context.settings.libraryDraftText, "保存失败也不能丢失")
        XCTAssertFalse(FileManager.default.fileExists(atPath: missing))
    }

    func testQuickCaptureRefreshesMainWindowAndSearchFindsItsText() throws {
        let context = try makeContext()
        defer { context.cleanUp() }
        let model = MemoLibraryModel(settings: context.settings)
        try waitForReload(model) { model.reload() }
        let capture = CaptureViewModel()
        let controller = CapturePanelController(settings: context.settings, writer: DailyNoteWriter(settings: context.settings), viewModel: capture)
        capture.text = "快捷面板保存后同步 #设计"
        try waitForReload(model) { controller.saveCurrentNote() }
        model.query = "快捷 设计"
        XCTAssertEqual(model.filteredRecords.count, 1)
        model.selection = .tag("设计")
        XCTAssertEqual(model.filteredRecords.count, 1)
        model.query = "不匹配"
        XCTAssertTrue(model.filteredRecords.isEmpty)
    }

    private func waitForReload(_ model: MemoLibraryModel, action: () -> Void) throws {
        let loaded = expectation(description: "Markdown index loaded")
        var completed = false
        let subscription = model.$isLoading.dropFirst().sink { loading in
            guard !loading, !completed else { return }
            completed = true
            DispatchQueue.main.async { loaded.fulfill() }
        }
        action()
        wait(for: [loaded], timeout: 8)
        withExtendedLifetime(subscription) {}
    }

    private struct Context {
        let settings: AppSettings
        let root: URL
        let suite: String
        func cleanUp() {
            try? FileManager.default.removeItem(at: root)
            UserDefaults.standard.removePersistentDomain(forName: suite)
        }
    }

    private func makeContext() throws -> Context {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let suite = "Trace.LibraryTests.\(UUID().uuidString)"
        let settings = AppSettings(defaults: try XCTUnwrap(UserDefaults(suiteName: suite)))
        settings.vaultPath = root.path
        settings.dailyFileDateFormat = "yyyy-MM-dd"
        settings.dailyEntryThemePreset = .plainTextTimestamp
        settings.sectionTitles = ["Note", "Memo", "Link", "Task"]
        return Context(settings: settings, root: root, suite: suite)
    }
}
