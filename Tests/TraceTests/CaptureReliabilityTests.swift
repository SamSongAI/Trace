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
        let obstruction = URL(fileURLWithPath: context.settings.vaultPath).appendingPathComponent("Daily")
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

    func testPinnedSaveShowsToastAndResetClearsPreviewOverlay() throws {
        let context = try makeContext()
        context.viewModel.pinned = true
        context.viewModel.previewImagePath = "/tmp/fake.png"
        context.viewModel.text = "固定模式连续记录"
        context.controller.saveCurrentNote()

        XCTAssertNil(context.viewModel.previewImagePath)
        XCTAssertEqual(context.viewModel.toastMessage, "已保存到「Note」")
    }

    func testRecallLastSentTextRestoresOnlyWhenEmpty() throws {
        let context = try makeContext()
        XCTAssertFalse(context.controller.recallLastSentTextIfEmpty())

        context.viewModel.text = "刚发送的闪念"
        context.controller.saveCurrentNote()
        XCTAssertEqual(context.viewModel.text, "")
        XCTAssertEqual(context.viewModel.lastSentText, "刚发送的闪念")

        let finished = expectation(description: "Save completion resets isSending")
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
            finished.fulfill()
        }
        wait(for: [finished], timeout: 2)

        context.viewModel.text = "已有未发草稿"
        XCTAssertFalse(context.controller.recallLastSentTextIfEmpty())
        XCTAssertEqual(context.viewModel.text, "已有未发草稿")

        context.viewModel.text = ""
        XCTAssertTrue(context.controller.recallLastSentTextIfEmpty())
        XCTAssertEqual(context.viewModel.text, "刚发送的闪念")
    }

    func testRemoveOrphanedPastedImageDeletesOnlyTracePNGInsideVault() throws {
        let context = try makeContext()
        let assetsDir = URL(fileURLWithPath: context.settings.vaultPath)
            .appendingPathComponent("Daily/assets/2026-11-29", isDirectory: true)
        try FileManager.default.createDirectory(at: assetsDir, withIntermediateDirectories: true)

        let tracePng = assetsDir.appendingPathComponent("trace-20261129-120000-000.png")
        let nonTracePng = assetsDir.appendingPathComponent("manual.png")
        try Data([0x89, 0x50, 0x4E, 0x47]).write(to: tracePng)
        try Data([0x89, 0x50, 0x4E, 0x47]).write(to: nonTracePng)

        let outsidePng = FileManager.default.temporaryDirectory.appendingPathComponent("trace-outside-\(UUID().uuidString).png")
        try Data([0x89, 0x50, 0x4E, 0x47]).write(to: outsidePng)
        defer { try? FileManager.default.removeItem(at: outsidePng) }

        context.controller.removeOrphanedPastedImage(at: nonTracePng.path)
        context.controller.removeOrphanedPastedImage(at: outsidePng.path)
        XCTAssertTrue(FileManager.default.fileExists(atPath: nonTracePng.path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: outsidePng.path))

        context.controller.removeOrphanedPastedImage(at: tracePng.path)
        XCTAssertFalse(FileManager.default.fileExists(atPath: tracePng.path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: nonTracePng.path))

        try FileManager.default.removeItem(at: nonTracePng)
        let orphanOnlyDir = URL(fileURLWithPath: context.settings.vaultPath)
            .appendingPathComponent("Daily/assets/2026-11-30", isDirectory: true)
        try FileManager.default.createDirectory(at: orphanOnlyDir, withIntermediateDirectories: true)
        let lonelyPng = orphanOnlyDir.appendingPathComponent("trace-20261130-000000-000.png")
        try Data([0x89, 0x50, 0x4E, 0x47]).write(to: lonelyPng)
        context.controller.removeOrphanedPastedImage(at: lonelyPng.path)
        XCTAssertFalse(FileManager.default.fileExists(atPath: orphanOnlyDir.path))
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
        let writer = DailyNoteWriter(settings: settings)
        let viewModel = CaptureViewModel()
        let controller = CapturePanelController(settings: settings, writer: writer, viewModel: viewModel)
        return Context(defaults: defaults, settings: settings, writer: writer, viewModel: viewModel, controller: controller)
    }

    private struct Context {
        let defaults: UserDefaults
        let settings: AppSettings
        let writer: DailyNoteWriter
        let viewModel: CaptureViewModel
        let controller: CapturePanelController
    }
}
