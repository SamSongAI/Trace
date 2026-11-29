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
        defaults.set(root.path, forKey: SettingKeys.vaultPath)
        settings = AppSettings(defaults: defaults)
    }

    override func tearDownWithError() throws {
        defaults.removePersistentDomain(forName: suite)
        try FileManager.default.removeItem(at: root)
    }

    func testDefaultPathAndTimestampedPrependFormat() throws {
        let writer = DailyNoteWriter(settings: settings)
        let firstDate = makeDate(year: 2026, month: 11, day: 29, hour: 14, minute: 30)
        let secondDate = makeDate(year: 2026, month: 11, day: 29, hour: 15, minute: 5)

        try writer.saveCapture(text: "第一条想法 #随想", now: firstDate)
        let file = try writer.dailyNoteFileURL(for: firstDate)

        XCTAssertEqual(file.deletingLastPathComponent().standardizedFileURL,
                       root.appendingPathComponent("Daily", isDirectory: true).standardizedFileURL)
        XCTAssertEqual(file.lastPathComponent, "2026-11-29.md")

        let firstContent = try String(contentsOf: file, encoding: .utf8)
        XCTAssertEqual(firstContent, "`2026-11-29 14:30`\n\n第一条想法 #随想\n")

        try writer.saveCapture(text: "第二条想法", now: secondDate)
        let secondContent = try String(contentsOf: file, encoding: .utf8)
        XCTAssertEqual(secondContent, "`2026-11-29 15:05`\n\n第二条想法\n\n---\n\n`2026-11-29 14:30`\n\n第一条想法 #随想\n")
    }

    func testCustomDailyFolderAndVaultRootPlacement() throws {
        let writer = DailyNoteWriter(settings: settings)
        let date = makeDate(year: 2026, month: 11, day: 29, hour: 9, minute: 15)

        settings.dailyFolderName = "日记"
        XCTAssertEqual(
            try writer.dailyNoteFileURL(for: date).deletingLastPathComponent().standardizedFileURL,
            root.appendingPathComponent("日记", isDirectory: true).standardizedFileURL
        )

        settings.dailyFolderName = "Journal/Daily"
        XCTAssertEqual(
            try writer.dailyNoteFileURL(for: date).deletingLastPathComponent().standardizedFileURL,
            root.appendingPathComponent("Journal/Daily", isDirectory: true).standardizedFileURL
        )

        settings.dailyFolderName = ""
        let rootFile = try writer.dailyNoteFileURL(for: date)
        XCTAssertEqual(rootFile.deletingLastPathComponent().standardizedFileURL, root.standardizedFileURL)
        try writer.saveCapture(text: "根目录日记", now: date)
        XCTAssertTrue(FileManager.default.fileExists(atPath: rootFile.path))
    }

    func testCustomDailyFileDateFormatsIncludingSlashSubdirectories() throws {
        let writer = DailyNoteWriter(settings: settings)
        let date = makeDate(year: 2026, month: 3, day: 5, hour: 8, minute: 0)

        settings.dailyFileDateFormat = .chineseShort
        let chineseShortFile = try writer.dailyNoteFileURL(for: date)
        XCTAssertEqual(chineseShortFile.lastPathComponent, "2026 3月5日.md")

        settings.dailyFileDateFormat = .chineseFull
        let chineseFullFile = try writer.dailyNoteFileURL(for: date)
        XCTAssertTrue(chineseFullFile.lastPathComponent.hasPrefix("2026 3月5日 "))
        XCTAssertTrue(chineseFullFile.lastPathComponent.hasSuffix(".md"))

        settings.dailyFileDateFormat = .slashDate
        let slashFile = try writer.dailyNoteFileURL(for: date)
        XCTAssertTrue(slashFile.path.hasSuffix("/Daily/2026/03/05.md"))
        try writer.saveCapture(text: "按年月目录保存", now: date)
        XCTAssertTrue(FileManager.default.fileExists(atPath: slashFile.path))
    }

    func testPrependingPreservesFrontmatterExistingBytesAndCRLFLineEndings() throws {
        let writer = DailyNoteWriter(settings: settings)
        let date = makeDate(year: 2026, month: 11, day: 29, hour: 10, minute: 0)
        let file = try writer.dailyNoteFileURL(for: date)
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)

        let frontmatter = "---\r\ntags: [daily]\r\n---\r\n\r\n"
        let body = "# 今日\r\n\r\n旧记录\r\n"
        let previous = frontmatter + body
        try previous.write(to: file, atomically: true, encoding: .utf8)

        try writer.saveCapture(text: "第一行\n第二行", now: date)
        let updated = try String(contentsOf: file, encoding: .utf8)

        XCTAssertTrue(updated.hasPrefix(frontmatter))
        XCTAssertTrue(updated.hasSuffix(body))
        XCTAssertEqual(updated, frontmatter + "`2026-11-29 10:00`\r\n\r\n第一行\r\n第二行\r\n\r\n---\r\n\r\n" + body)
    }

    func testMultilineAndBlockInputsPreserveAlignmentWithoutBullets() throws {
        let writer = DailyNoteWriter(settings: settings)
        let firstDate = makeDate(year: 2026, month: 11, day: 29, hour: 19, minute: 17)
        let secondDate = makeDate(year: 2026, month: 11, day: 29, hour: 19, minute: 20)
        let thirdDate = makeDate(year: 2026, month: 11, day: 29, hour: 19, minute: 25)

        try writer.saveCapture(text: "第一段\n\n第二段", now: firstDate)
        try writer.saveCapture(text: "```swift\nlet x = 1\n```", now: secondDate)
        try writer.saveCapture(text: "- 子项一\n- 子项二", now: thirdDate)

        let content = try String(contentsOf: writer.dailyNoteFileURL(for: firstDate), encoding: .utf8)
        let expected = [
            "`2026-11-29 19:25`",
            "",
            "- 子项一",
            "- 子项二",
            "",
            "---",
            "",
            "`2026-11-29 19:20`",
            "",
            "```swift",
            "let x = 1",
            "```",
            "",
            "---",
            "",
            "`2026-11-29 19:17`",
            "",
            "第一段",
            "",
            "第二段",
            ""
        ].joined(separator: "\n")
        XCTAssertEqual(content, expected)

        let withLeadingDivider = "---\n\n`19:00`\n旧记录\n"
        let prepended = try DailyNoteWriter.insertingRecord("新记录", to: withLeadingDivider, now: thirdDate)
        XCTAssertEqual(prepended, "`2026-11-29 19:25`\n\n新记录\n\n---\n\n`19:00`\n旧记录\n")

        let twoEntriesWithLeadingDivider = "---\n\n`19:00`\n\n旧记录1\n\n---\n\n`18:00`\n\n旧记录2\n"
        let notMisreadAsFrontmatter = try DailyNoteWriter.insertingRecord("最新记录", to: twoEntriesWithLeadingDivider, now: thirdDate)
        XCTAssertEqual(
            notMisreadAsFrontmatter,
            "`2026-11-29 19:25`\n\n最新记录\n\n---\n\n`19:00`\n\n旧记录1\n\n---\n\n`18:00`\n\n旧记录2\n"
        )
    }

    func testUnsafeFoldersMissingRootAndEscapingSymlinkAreRejected() throws {
        let writer = DailyNoteWriter(settings: settings)

        settings.dailyFolderName = "../outside"
        XCTAssertThrowsError(try writer.saveCapture(text: "禁止越界")) { error in
            XCTAssertEqual(error as? DailyNoteWriterError, .invalidTargetFolderPath)
        }

        settings.dailyFolderName = "/tmp/outside"
        XCTAssertThrowsError(try writer.saveCapture(text: "禁止绝对路径")) { error in
            XCTAssertEqual(error as? DailyNoteWriterError, .invalidTargetFolderPath)
        }

        settings.dailyFolderName = "Daily"
        settings.vaultPath = root.appendingPathComponent("missing").path
        XCTAssertThrowsError(try writer.saveCapture(text: "不能自动建库")) { error in
            XCTAssertEqual(error as? DailyNoteWriterError, .invalidVaultPath)
        }
        XCTAssertFalse(FileManager.default.fileExists(atPath: settings.vaultPath))

        settings.vaultPath = root.path
        let outside = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: outside, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: outside) }

        try FileManager.default.createSymbolicLink(at: root.appendingPathComponent("Daily"), withDestinationURL: outside)
        XCTAssertThrowsError(try writer.saveCapture(text: "不能越界写入软链")) { error in
            XCTAssertEqual(error as? DailyNoteWriterError, .invalidTargetFolderPath)
        }
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: outside.path).count, 0)
    }

    func testUnclosedCodeFenceIsRejectedWithoutModifyingFile() throws {
        let writer = DailyNoteWriter(settings: settings)
        let file = try writer.dailyNoteFileURL()
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        let original = "```swift\n未闭合代码块"
        try original.write(to: file, atomically: true, encoding: .utf8)

        XCTAssertThrowsError(try writer.saveCapture(text: "不能吞进代码块")) { error in
            XCTAssertEqual(error as? DailyNoteWriterError, .unclosedCodeFence)
        }
        XCTAssertEqual(try String(contentsOf: file, encoding: .utf8), original)
    }

    func testSectionInsertCreatesAndPrependsReverseChronologicallyUnderH2Heading() throws {
        let writer = DailyNoteWriter(settings: settings)
        let noteSection = NoteSection(index: 0, title: "Note")
        let traceSection = NoteSection(index: 1, title: "Trace")

        let t1 = makeDate(year: 2026, month: 11, day: 29, hour: 14, minute: 30)
        let t2 = makeDate(year: 2026, month: 11, day: 29, hour: 15, minute: 5)
        let t3 = makeDate(year: 2026, month: 11, day: 29, hour: 16, minute: 0)

        try writer.saveCapture(text: "第一条 Note", to: noteSection, now: t1)
        try writer.saveCapture(text: "第一条 Trace", to: traceSection, now: t2)
        try writer.saveCapture(text: "第二条 Note", to: noteSection, now: t3)

        let content = try String(contentsOf: writer.dailyNoteFileURL(for: t1), encoding: .utf8)
        let expected = [
            "## Note",
            "",
            "`2026-11-29 16:00`",
            "",
            "第二条 Note",
            "",
            "---",
            "",
            "`2026-11-29 14:30`",
            "",
            "第一条 Note",
            "",
            "## Trace",
            "",
            "`2026-11-29 15:05`",
            "",
            "第一条 Trace",
            ""
        ].joined(separator: "\n")
        XCTAssertEqual(content, expected)
    }

    func testSectionInsertHandlesEmptySectionCodeFenceAndCRLF() throws {
        let writer = DailyNoteWriter(settings: settings)
        let noteSection = NoteSection(index: 0, title: "Note")
        let date = makeDate(year: 2026, month: 11, day: 29, hour: 18, minute: 45)
        let laterDate = makeDate(year: 2026, month: 11, day: 29, hour: 19, minute: 10)
        let file = try writer.dailyNoteFileURL(for: date)
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)

        let existing = "```markdown\r\n## Note\r\n```\r\n\r\n## Note\r\n\r\n## Link\r\n\r\n`10:00`\r\n已有链接\r\n"
        try existing.write(to: file, atomically: true, encoding: .utf8)

        try writer.saveCapture(text: "真正写入这里", to: noteSection, now: date)
        let updated = try String(contentsOf: file, encoding: .utf8)
        let expected = "```markdown\r\n## Note\r\n```\r\n\r\n## Note\r\n\r\n`2026-11-29 18:45`\r\n\r\n真正写入这里\r\n\r\n## Link\r\n\r\n`10:00`\r\n已有链接\r\n"
        XCTAssertEqual(updated, expected)

        try writer.saveCapture(text: "最新一条", to: noteSection, now: laterDate)
        let updatedTwice = try String(contentsOf: file, encoding: .utf8)
        let expectedTwice = "```markdown\r\n## Note\r\n```\r\n\r\n## Note\r\n\r\n`2026-11-29 19:10`\r\n\r\n最新一条\r\n\r\n---\r\n\r\n`2026-11-29 18:45`\r\n\r\n真正写入这里\r\n\r\n## Link\r\n\r\n`10:00`\r\n已有链接\r\n"
        XCTAssertEqual(updatedTwice, expectedTwice)

        let withLeadingDividerCRLF = "## Note\r\n\r\n---\r\n\r\n`2026-11-29 18:45`\r\n\r\n已有\r\n"
        let insertedNoDoubleDivider = try DailyNoteWriter.insertingRecord("新条", to: withLeadingDividerCRLF, section: noteSection, now: laterDate)
        XCTAssertEqual(
            insertedNoDoubleDivider,
            "## Note\r\n\r\n`2026-11-29 19:10`\r\n\r\n新条\r\n\r\n---\r\n\r\n`2026-11-29 18:45`\r\n\r\n已有\r\n"
        )

        let unclosed = "## Note\n\n```swift\nlet a = 1\n\n## Trace\n"
        XCTAssertThrowsError(try DailyNoteWriter.insertingRecord("不能写进未闭合代码块", to: unclosed, section: noteSection, now: date)) { error in
            XCTAssertEqual(error as? DailyNoteWriterError, .unclosedCodeFence)
        }
    }

    func testAppSettingsSectionManagementAndLastUsedClamping() {
        let localSuite = "Trace.SectionSettings." + UUID().uuidString
        let localDefaults = UserDefaults(suiteName: localSuite)!
        defer { localDefaults.removePersistentDomain(forName: localSuite) }

        let localSettings = AppSettings(defaults: localDefaults)
        XCTAssertEqual(localSettings.sectionTitles, NoteSection.defaultTitles)

        localSettings.addSection(title: "灵感")
        XCTAssertEqual(localSettings.sectionTitles.count, 5)
        localSettings.lastUsedSectionIndex = 4
        localSettings.moveSection(at: 4, by: -1)
        XCTAssertEqual(localSettings.sectionTitles[3], "灵感")
        XCTAssertEqual(localSettings.lastUsedSectionIndex, 3)

        localSettings.removeSection(at: 4)
        XCTAssertEqual(localSettings.sectionTitles.count, 4)

        let reloaded = AppSettings(defaults: localDefaults)
        XCTAssertEqual(reloaded.sectionTitles[3], "灵感")
        XCTAssertEqual(reloaded.lastUsedSectionIndex, 3)
    }

    private func makeDate(year: Int, month: Int, day: Int, hour: Int, minute: Int) -> Date {
        var components = DateComponents()
        components.calendar = Calendar(identifier: .gregorian)
        components.timeZone = TimeZone.current
        components.year = year
        components.month = month
        components.day = day
        components.hour = hour
        components.minute = minute
        components.second = 0
        return components.date!
    }
}
