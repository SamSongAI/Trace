import XCTest
@testable import Trace

final class MarkdownMemoReaderTests: XCTestCase {
    private let date = Date(timeIntervalSince1970: 1_792_123_200)

    func testReadsAllExistingDailyStylesAndKeepsStableIdentityAfterPrepend() throws {
        for style in DailyEntryThemePreset.allCases {
            let context = try makeContext(style: style)
            defer { context.cleanUp() }
            let writer = DailyNoteWriter(settings: context.settings)
            try writer.save(text: "第一条 #产品/设计\n保留第二行", to: .note, now: date)
            let url = try writer.dailyNoteFileURL(for: date)
            let first = try read(url, kind: .daily)
            XCTAssertEqual(first.count, 1, "\(style)")
            XCTAssertEqual(first.first?.text, "第一条 #产品/设计\n保留第二行")
            XCTAssertEqual(Set(first.first?.tags ?? []), ["Note", "产品/设计"])

            try writer.save(text: "第二条", to: .note, now: date.addingTimeInterval(120))
            let updated = try read(url, kind: .daily)
            XCTAssertEqual(updated.count, 2, "\(style)")
            XCTAssertEqual(updated.first(where: { $0.text.hasPrefix("第一条") })?.id, first.first?.id)
        }
    }

    func testReadsAllThreadStylesWithoutTreatingBodyHeadingsAsRecords() throws {
        for style in DailyEntryThemePreset.allCases {
            let context = try makeContext(style: style)
            defer { context.cleanUp() }
            let writer = ThreadWriter(settings: context.settings)
            let thread = ThreadConfig(name: "研究", targetFile: "Threads/研究.md")
            try writer.save(text: "# 正文标题\n一段想法 #设计", to: thread, now: date)
            try writer.save(text: "新的记录", to: thread, now: date.addingTimeInterval(60))
            let records = try read(writer.threadFileURL(for: thread), kind: .thread("研究"))
            XCTAssertEqual(records.count, 2, "\(style)")
            XCTAssertTrue(records.contains(where: { $0.text == "# 正文标题\n一段想法 #设计" }))
            XCTAssertTrue(records.allSatisfy { $0.tags.contains("研究") })
        }
    }

    func testContinuationStaysInOneRecordInAllDailyStyles() throws {
        for style in DailyEntryThemePreset.allCases {
            let context = try makeContext(style: style)
            defer { context.cleanUp() }
            let writer = DailyNoteWriter(settings: context.settings)
            try writer.save(text: "最初的想法", to: .note, now: date)
            try writer.save(text: "后续补充", to: .note, mode: .appendToLatestEntry, now: date.addingTimeInterval(60))
            let records = try read(writer.dailyNoteFileURL(for: date), kind: .daily)
            XCTAssertEqual(records.count, 1, "\(style)")
            XCTAssertTrue(records.first?.text.contains("后续补充") == true)
        }
    }

    func testCodeHeadingsDoNotCreateTagsOrSplitSections() {
        let markdown = "# Note\n\n```\n# 代码里的标题\n#真实标签\n2026-10-16 10:00\n```\n\n# Memo\n\n下一条\n2026-10-16 11:00\n"
        let records = MarkdownMemoReader().records(in: markdown, fileURL: URL(fileURLWithPath: "/tmp/daily.md"), kind: .daily, fallbackDate: date)
        XCTAssertEqual(records.count, 2)
        XCTAssertEqual(Set(records[0].tags), ["Note", "真实标签"])
        XCTAssertEqual(records[1].tags, ["Memo"])
    }

    func testTagRecognitionIgnoresMarkdownCodeColorsIssuesAndURLFragments() {
        let text = """
        # Markdown 标题
        想法 #产品/设计 #阅读 #阅读 #123 #FFFFFF #abc
        `#不是标签` https://example.com/page#anchor [链接](https://example.com/#fragment)
        ```swift
        #代码
        ```
        """
        XCTAssertEqual(Set(MemoTags.extract(from: text)), ["产品/设计", "阅读"])
    }

    func testSearchCombinesWordsAndParentTagFilterWithoutCountingARecordTwice() {
        let url = URL(fileURLWithPath: "/tmp/记录.md")
        let memo = MemoRecord(text: "SwiftUI 中文输入体验", date: date, fileURL: url, sourceName: "记录.md", tags: ["产品/设计", "产品/研究"])
        XCTAssertTrue(memo.matches(query: "swiftui 输入", filter: .tag("产品")))
        XCTAssertFalse(memo.matches(query: "SwiftUI 不存在", filter: .all))
        XCTAssertFalse(memo.matches(query: "", filter: .untagged))
        let snapshot = MemoLibrarySnapshot(records: [memo])
        XCTAssertEqual(snapshot.tagCounts["产品"], 1)
        XCTAssertEqual(MemoTagNode.tree(counts: snapshot.tagCounts).first?.children.count, 2)
    }

    func testScannerDeduplicatesThreadInsideDailyAndRefreshesChangedAndRemovedFiles() throws {
        let context = try makeContext(style: .plainTextTimestamp)
        defer { context.cleanUp() }
        let writer = ThreadWriter(settings: context.settings)
        let thread = ThreadConfig(name: "研究", targetFile: "Daily/thread.md")
        try writer.save(text: "原始记录", to: thread, now: date)
        let url = try writer.threadFileURL(for: thread)
        let configuration = MemoLibraryConfiguration(dailyDirectory: url.deletingLastPathComponent(), threads: [.init(url: url, name: "研究")])
        let scanner = MemoLibraryScanner()
        let original = try Data(contentsOf: url)
        let before = scanner.scan(configuration)
        XCTAssertEqual(before.fileCount, 1)
        XCTAssertEqual(before.records.count, 1)
        XCTAssertEqual(try Data(contentsOf: url), original)
        try writer.save(text: "另一条新记录", to: thread, now: date.addingTimeInterval(60))
        XCTAssertEqual(scanner.scan(configuration).records.count, 2)
        try FileManager.default.removeItem(at: url)
        XCTAssertTrue(scanner.scan(configuration).records.isEmpty)
    }

    private func read(_ url: URL, kind: MemoFileKind) throws -> [MemoRecord] {
        MarkdownMemoReader().records(in: try String(contentsOf: url, encoding: .utf8), fileURL: url, kind: kind, fallbackDate: date)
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

    private func makeContext(style: DailyEntryThemePreset) throws -> Context {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let suite = "Trace.MemoReaderTests.\(UUID().uuidString)"
        let settings = AppSettings(defaults: try XCTUnwrap(UserDefaults(suiteName: suite)))
        settings.vaultPath = root.path
        settings.dailyFileDateFormat = "yyyy-MM-dd"
        settings.dailyEntryThemePreset = style
        settings.sectionTitles = ["Note", "Memo", "Link", "Task"]
        return Context(settings: settings, root: root, suite: suite)
    }
}
