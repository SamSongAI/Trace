import XCTest
@testable import Trace

final class DailyNoteWriterTests: XCTestCase {
    private var root: URL!
    private var settings: AppSettings!
    private var defaults: UserDefaults!
    private var suite: String!

    override func setUpWithError() throws {
        root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        suite = "Trace.WriterTests." + UUID().uuidString
        defaults = UserDefaults(suiteName: suite)!
        defaults.set(root.path, forKey: "trace.vaultPath")
        defaults.set("../outside", forKey: "trace.dailyFolderName")
        defaults.set("yyyy/MM/dd", forKey: "trace.dailyFileDateFormat")
        defaults.set("agent", forKey: "trace.noteWriteMode")
        defaults.set("markdownQuote", forKey: "trace.dailyEntryThemePreset")
        defaults.set(["旧分类"], forKey: "trace.sectionTitles")
        defaults.set("旧标签", forKey: "trace.libraryDraftTag")
        defaults.set("旧库草稿", forKey: "trace.libraryDraftText")
        settings = AppSettings(defaults: defaults)
    }

    override func tearDownWithError() throws {
        defaults.removePersistentDomain(forName: suite)
        try FileManager.default.removeItem(at: root)
    }

    func testLegacySettingsCannotRedirectOrFormatNewCaptures() throws {
        let writer = DailyNoteWriter(settings: settings)
        let date = Date(timeIntervalSince1970: 1_800_000_000)
        try writer.saveCapture(text: "正文 #原文标签", now: date)
        let file = try writer.dailyNoteFileURL(for: date)
        XCTAssertEqual(file.deletingLastPathComponent(), root.appendingPathComponent("Daily", isDirectory: true))
        XCTAssertTrue(file.lastPathComponent.range(of: #"^\d{4}-\d{2}-\d{2}\.md$"#, options: .regularExpression) != nil)
        let content = try String(contentsOf: file, encoding: .utf8)
        XCTAssertTrue(content.hasPrefix("## "))
        XCTAssertFalse(content.contains("旧分类"))
        XCTAssertFalse(content.contains("旧标签"))
        XCTAssertEqual(MarkdownMemoReader().projection(in: content, fileURL: file, kind: .daily, fallbackDate: date).records.first?.text, "正文 #原文标签")
        XCTAssertEqual(defaults.string(forKey: "trace.noteWriteMode"), "agent")
        XCTAssertEqual(MemoLibraryModel(settings: settings).draft, "")
    }

    func testAppendingPreservesLegacyBytesAndNewRecordIsReadable() throws {
        let writer = DailyNoteWriter(settings: settings)
        let date = Date()
        let file = try writer.dailyNoteFileURL(for: date)
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        let previous = "# 自定义分类\n\n```\n旧记录\n2026-10-16 10:00\n```\n"
        try previous.write(to: file, atomically: true, encoding: .utf8)
        try writer.saveCapture(text: "新记录", now: date)
        let updated = try String(contentsOf: file, encoding: .utf8)
        XCTAssertTrue(updated.hasPrefix(previous))
        let records = MarkdownMemoReader().projection(in: updated, fileURL: file, kind: .daily, fallbackDate: date).records
        XCTAssertTrue(records.contains { $0.text == "新记录" })
        XCTAssertTrue(records.contains { $0.text.contains("旧记录") })
    }

    func testMissingRootAndEscapingSymlinkCannotCreateFiles() throws {
        settings.vaultPath = root.appendingPathComponent("missing").path
        XCTAssertThrowsError(try DailyNoteWriter(settings: settings).saveCapture(text: "不能创建库"))
        XCTAssertFalse(FileManager.default.fileExists(atPath: settings.vaultPath))
        settings.vaultPath = root.path
        let outside = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: outside, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: outside) }
        try FileManager.default.createSymbolicLink(at: root.appendingPathComponent("Daily"), withDestinationURL: outside)
        XCTAssertThrowsError(try DailyNoteWriter(settings: settings).saveCapture(text: "不能越界"))
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: outside.path).count, 0)
    }

    func testUnclosedFenceIsNotOverwritten() throws {
        let writer = DailyNoteWriter(settings: settings)
        let file = try writer.dailyNoteFileURL()
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        let original = "```swift\n未完成"
        try original.write(to: file, atomically: true, encoding: .utf8)
        XCTAssertThrowsError(try writer.saveCapture(text: "不能吞进代码块"))
        XCTAssertEqual(try String(contentsOf: file, encoding: .utf8), original)
    }
}
