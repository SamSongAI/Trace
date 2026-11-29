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

    func testDefaultPathAndTimestampedAppendFormat() throws {
        let writer = DailyNoteWriter(settings: settings)
        let firstDate = makeDate(year: 2026, month: 11, day: 29, hour: 14, minute: 30)
        let secondDate = makeDate(year: 2026, month: 11, day: 29, hour: 15, minute: 5)

        try writer.saveCapture(text: "第一条想法 #随想", now: firstDate)
        let file = try writer.dailyNoteFileURL(for: firstDate)

        XCTAssertEqual(file.deletingLastPathComponent().standardizedFileURL,
                       root.appendingPathComponent("Daily", isDirectory: true).standardizedFileURL)
        XCTAssertEqual(file.lastPathComponent, "2026-11-29.md")

        let firstContent = try String(contentsOf: file, encoding: .utf8)
        XCTAssertEqual(firstContent, "- `14:30` 第一条想法 #随想\n")

        try writer.saveCapture(text: "第二条想法", now: secondDate)
        let secondContent = try String(contentsOf: file, encoding: .utf8)
        XCTAssertEqual(secondContent, "- `14:30` 第一条想法 #随想\n- `15:05` 第二条想法\n")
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

    func testAppendingPreservesExistingBytesAndCRLFLineEndings() throws {
        let writer = DailyNoteWriter(settings: settings)
        let date = makeDate(year: 2026, month: 11, day: 29, hour: 10, minute: 0)
        let file = try writer.dailyNoteFileURL(for: date)
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)

        let previous = "---\r\ntags: [daily]\r\n---\r\n\r\n# 今日\r\n\r\n旧记录\r\n"
        try previous.write(to: file, atomically: true, encoding: .utf8)

        try writer.saveCapture(text: "第一行\n第二行", now: date)
        let updated = try String(contentsOf: file, encoding: .utf8)

        XCTAssertTrue(updated.hasPrefix(previous))
        XCTAssertEqual(updated, previous + "\r\n- `10:00` 第一行\r\n  第二行\r\n")
    }

    func testMultilineAndBlockInputsIndentCleanlyUnderTimestampBullet() throws {
        let writer = DailyNoteWriter(settings: settings)
        let firstDate = makeDate(year: 2026, month: 11, day: 29, hour: 19, minute: 17)
        let secondDate = makeDate(year: 2026, month: 11, day: 29, hour: 19, minute: 20)
        let thirdDate = makeDate(year: 2026, month: 11, day: 29, hour: 19, minute: 25)
        let fourthDate = makeDate(year: 2026, month: 11, day: 29, hour: 19, minute: 30)

        try writer.saveCapture(text: "第一段\n\n第二段", now: firstDate)
        try writer.saveCapture(text: "```swift\nlet x = 1\n```", now: secondDate)
        try writer.saveCapture(text: "- 子项一\n- 子项二", now: thirdDate)
        try writer.saveCapture(text: "收尾想法", now: fourthDate)

        let content = try String(contentsOf: writer.dailyNoteFileURL(for: firstDate), encoding: .utf8)
        let expected = [
            "- `19:17` 第一段",
            "",
            "  第二段",
            "- `19:20`",
            "  ```swift",
            "  let x = 1",
            "  ```",
            "- `19:25`",
            "  - 子项一",
            "  - 子项二",
            "- `19:30` 收尾想法",
            ""
        ].joined(separator: "\n")
        XCTAssertEqual(content, expected)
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
