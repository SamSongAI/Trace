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

    func testSelectionPersistsBeforeSaving() throws {
        let context = try makeContext()
        context.viewModel.selectedSection = .link
        XCTAssertEqual(context.settings.defaultSection, .link)

        let thread = try XCTUnwrap(context.settings.threadConfigs.last)
        context.viewModel.selectedThread = thread
        XCTAssertEqual(context.settings.defaultThread?.id, thread.id)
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

    func testChatShortcutCannotWriteHiddenNoteDraft() throws {
        let context = try makeContext()
        context.viewModel.text = "仍在笔记面板里的草稿"
        context.viewModel.isAgentPresented = true
        context.controller.saveCurrentNote()

        XCTAssertEqual(context.viewModel.text, "仍在笔记面板里的草稿")
        XCTAssertFalse(context.viewModel.isSending)
        XCTAssertFalse(FileManager.default.fileExists(atPath: try context.writer.dailyNoteFileURL().path))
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

    func testSavedThreadFeedbackPointsToTheWrittenFile() throws {
        let context = try makeContext()
        let thread = ThreadConfig(name: "体验检查", targetFile: "Review/Thread.md")
        context.settings.noteWriteMode = .thread
        context.settings.threadConfigs = [thread]
        context.viewModel.selectedThread = thread
        context.viewModel.text = "线程保存位置检查"
        context.controller.saveCurrentNote()

        let expected = try ThreadWriter(settings: context.settings).threadFileURL(for: thread)
        XCTAssertEqual(context.viewModel.lastSavedURL, expected)
        XCTAssertTrue(try String(contentsOf: expected, encoding: .utf8).contains("线程保存位置检查"))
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
