import XCTest
@testable import Trace

final class CaptureReliabilityTests: XCTestCase {
    func testDraftPersistsWithoutClosingPanel() throws {
        let context = try makeContext()
        context.viewModel.text = "还没保存的想法"

        XCTAssertEqual(context.settings.draftText, "还没保存的想法")
        context.viewModel.text = ""
        XCTAssertEqual(context.settings.draftText, "")
    }

    func testControllerInitializationPreservesPreviousDraft() throws {
        let context = try makeContext()
        context.settings.draftText = "上一次的草稿"
        let controller = CapturePanelController(settings: context.settings, writer: context.writer)

        withExtendedLifetime(controller) {
            XCTAssertEqual(context.settings.draftText, "上一次的草稿")
        }
    }

    func testFailedSaveKeepsTextAndReleasesSendingState() throws {
        let context = try makeContext()
        context.settings.vaultPath = ""
        context.viewModel.text = "保存失败后继续编辑"
        context.controller.saveCurrentNote()

        XCTAssertEqual(context.viewModel.text, "保存失败后继续编辑")
        XCTAssertEqual(context.settings.draftText, "保存失败后继续编辑")
        XCTAssertFalse(context.viewModel.isSending)
    }

    func testLegacyAgentModeStillCapturesToInbox() throws {
        let context = try makeContext()
        context.settings.noteWriteMode = .agent
        context.viewModel.text = "旧 Agent 模式也能记录"
        context.controller.saveCurrentNote()
        XCTAssertEqual(context.viewModel.text, "")
        XCTAssertTrue(try String(contentsOf: context.writer.dailyNoteFileURL(), encoding: .utf8).contains("旧 Agent 模式也能记录"))
        XCTAssertEqual(context.settings.noteWriteMode, .agent)
    }

    func testMissingLibraryDoesNotCreateAMistypedRoot() throws {
        let context = try makeContext()
        let missingPath = context.settings.vaultPath + "/mistyped-library"
        context.settings.vaultPath = missingPath
        context.viewModel.text = "保留在草稿中，先修正保存位置"
        context.controller.saveCurrentNote()

        XCTAssertFalse(FileManager.default.fileExists(atPath: missingPath))
        XCTAssertEqual(context.settings.draftText, "保留在草稿中，先修正保存位置")
        XCTAssertFalse(context.viewModel.isSending)
    }

    func testLegacyThreadSelectionCannotRedirectQuickCapture() throws {
        let context = try makeContext()
        let thread = ThreadConfig(name: "体验检查", targetFile: "Review/Thread.md")
        context.settings.noteWriteMode = .thread
        context.settings.threadConfigs = [thread]
        context.viewModel.text = "快捷捕获固定写入随手记"
        context.controller.saveCurrentNote()
        let expected = try context.writer.dailyNoteFileURL()
        XCTAssertEqual(context.viewModel.lastSavedURL, expected)
        XCTAssertTrue(try String(contentsOf: expected, encoding: .utf8).contains("快捷捕获固定写入随手记"))
        XCTAssertFalse(FileManager.default.fileExists(atPath: try ThreadWriter(settings: context.settings).threadFileURL(for: thread).path))
        XCTAssertEqual(context.settings.noteWriteMode, .thread)
    }

    func testRepeatedSaveDoesNotDuplicateOrClearTheNextDraft() throws {
        let context = try makeContext()
        context.viewModel.text = "第一条已保存内容"
        context.controller.saveCurrentNote()
        XCTAssertEqual(context.viewModel.lastSavedURL, try context.writer.dailyNoteFileURL())
        XCTAssertTrue(context.viewModel.isSending)
        XCTAssertEqual(context.viewModel.text, "")

        context.viewModel.text = "反馈期间的新草稿"
        context.controller.saveCurrentNote()
        let file = try String(contentsOf: context.writer.dailyNoteFileURL(), encoding: .utf8)
        XCTAssertEqual(file.components(separatedBy: "第一条已保存内容").count - 1, 1)
        XCTAssertFalse(file.contains("反馈期间的新草稿"))

        let finished = expectation(description: "Save feedback completes")
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
            XCTAssertFalse(context.viewModel.isSending)
            XCTAssertEqual(context.viewModel.text, "反馈期间的新草稿")
            XCTAssertEqual(context.settings.draftText, "反馈期间的新草稿")
            finished.fulfill()
        }
        wait(for: [finished], timeout: 2)
    }

    func testDiskFailureKeepsDraftAndRetrySavesExactlyOnce() throws {
        let context = try makeContext()
        context.settings.dailyFolderName = "Blocked"
        let obstruction = URL(fileURLWithPath: context.settings.vaultPath).appendingPathComponent("Blocked")
        try "这是测试障碍文件".write(to: obstruction, atomically: true, encoding: .utf8)
        context.viewModel.text = "修复位置后重试保存"
        context.controller.saveCurrentNote()
        XCTAssertEqual(context.settings.draftText, "修复位置后重试保存")
        XCTAssertTrue(context.viewModel.errorMessage != nil)
        XCTAssertFalse(context.viewModel.isSending)
        try FileManager.default.removeItem(at: obstruction)
        context.controller.saveCurrentNote()
        XCTAssertEqual(context.viewModel.text, "")
        XCTAssertNil(context.viewModel.errorMessage)
        let source = try String(contentsOf: context.writer.dailyNoteFileURL(), encoding: .utf8)
        XCTAssertEqual(source.components(separatedBy: "修复位置后重试保存").count - 1, 1)
    }

    private func makeContext() throws -> Context {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let suiteName = "TraceTests.CaptureReliability.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        addTeardownBlock {
            defaults.removePersistentDomain(forName: suiteName)
            try? FileManager.default.removeItem(at: directory)
        }
        let settings = AppSettings(defaults: defaults)
        settings.vaultPath = directory.path
        settings.noteWriteMode = .dimension
        settings.dailyEntryThemePreset = .plainTextTimestamp
        let writer = DailyNoteWriter(settings: settings)
        let viewModel = CaptureViewModel()
        let controller = CapturePanelController(settings: settings, writer: writer, viewModel: viewModel)
        return Context(settings: settings, writer: writer, viewModel: viewModel, controller: controller)
    }

    private struct Context {
        let settings: AppSettings
        let writer: DailyNoteWriter
        let viewModel: CaptureViewModel
        let controller: CapturePanelController
    }
}
