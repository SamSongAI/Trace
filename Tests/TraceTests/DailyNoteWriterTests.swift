import Foundation
import XCTest
@testable import Trace

final class DailyNoteWriterTests: XCTestCase {
    func testEveryModeAndPresetWritesMarkdownWithoutHTMLOrStylesheets() throws {
        let tempDir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let date = makeDate(year: 2026, month: 10, day: 16, hour: 12, minute: 30)
        let text = "**正文**\n![image](assets/picture.png)\n[链接](https://example.com)"
        let thread = ThreadConfig(name: "主题", targetFile: "主题.md", order: 0)

        for mode in [NoteWriteMode.dimension, .thread] {
            for preset in DailyEntryThemePreset.allCases {
                let directory = tempDir.appendingPathComponent("\(mode.rawValue)-\(preset.rawValue)", isDirectory: true)
                var settings = TestSettings(vaultPath: directory.path, dailyFolderName: "Daily", dailyFileDateFormat: "yyyy-MM-dd")
                settings.noteWriteMode = mode
                settings.dailyEntryThemePreset = preset
                let writer = DailyNoteWriter(settings: settings)

                try writer.save(text: text, to: .note, thread: thread, now: date)

                let fileURL = mode == .dimension
                    ? try writer.dailyNoteFileURL(for: date)
                    : directory.appendingPathComponent("主题.md")
                let content = try String(contentsOf: fileURL, encoding: .utf8)
                XCTAssertEqual(fileURL.pathExtension, "md")
                XCTAssertTrue(content.contains("![image](assets/picture.png)"))
                XCTAssertTrue(content.contains("[链接](https://example.com)"))
                XCTAssertTrue(content.contains(timestamp(from: date)))
                XCTAssertFalse(content.contains("<"))
                let files = FileManager.default.enumerator(at: directory, includingPropertiesForKeys: nil)!
                    .compactMap { $0 as? URL }
                    .filter { !$0.hasDirectoryPath }
                XCTAssertEqual(files.map(\.pathExtension), ["md"])
            }
        }
    }

    func testSaveThrowsWhenVaultPathMissing() {
        let settings = TestSettings(vaultPath: "", dailyFolderName: "Daily", dailyFileDateFormat: "yyyy-MM-dd")
        let writer = DailyNoteWriter(settings: settings)

        XCTAssertThrowsError(try writer.save(text: "hello", to: .note)) { error in
            XCTAssertEqual(error as? DailyNoteWriterError, .invalidVaultPath)
        }
    }

    func testSaveCreatesDailyFileOnlyForTargetSectionAndInsertsEntry() throws {
        let tempDir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let fixedDate = makeDate(year: 2026, month: 2, day: 27, hour: 22, minute: 35)
        var settings = TestSettings(vaultPath: tempDir.path, dailyFolderName: "Daily", dailyFileDateFormat: "yyyy-MM-dd")
        settings.dailyEntryThemePreset = .codeBlockClassic
        let writer = DailyNoteWriter(settings: settings)

        try writer.save(text: "first note", to: .clip, now: fixedDate)

        let fileURL = try writer.dailyNoteFileURL(for: fixedDate)
        let content = try String(contentsOf: fileURL, encoding: .utf8)

        XCTAssertTrue(content.contains("# Clip"))
        XCTAssertFalse(content.contains("# Note"))
        XCTAssertFalse(content.contains("# Link"))
        XCTAssertFalse(content.contains("# Project"))
        XCTAssertFalse(content.contains("# Task"))
        XCTAssertTrue(content.contains("# Clip\n\n```"))

        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd HH:mm"
        let expectedTimestamp = formatter.string(from: fixedDate)
        XCTAssertTrue(content.contains("```\nfirst note\n\(expectedTimestamp)\n```"))
    }

    func testSaveRepairsMissingSectionThenInserts() throws {
        let tempDir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let fixedDate = makeDate(year: 2026, month: 2, day: 27, hour: 12, minute: 0)
        var settings = TestSettings(vaultPath: tempDir.path, dailyFolderName: "Daily", dailyFileDateFormat: "yyyy-MM-dd")
        settings.dailyEntryThemePreset = .codeBlockClassic
        let writer = DailyNoteWriter(settings: settings)

        let fileURL = try writer.dailyNoteFileURL(for: fixedDate)
        try FileManager.default.createDirectory(at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        try "# Note\n\n# Clip\n".write(to: fileURL, atomically: true, encoding: .utf8)

        try writer.save(text: "project idea", to: .project, now: fixedDate)

        let content = try String(contentsOf: fileURL, encoding: .utf8)
        XCTAssertTrue(content.contains("# Project"))
        XCTAssertTrue(content.contains("# Project\n\n```"))
        XCTAssertTrue(content.contains("project idea"))
    }

    func testSaveSupportsCustomAddedSection() throws {
        let tempDir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let fixedDate = makeDate(year: 2026, month: 3, day: 7, hour: 9, minute: 15)
        var settings = TestSettings(vaultPath: tempDir.path, dailyFolderName: "Daily", dailyFileDateFormat: "yyyy-MM-dd")
        settings.dailyEntryThemePreset = .codeBlockClassic
        let writer = DailyNoteWriter(settings: settings)
        let customSection = NoteSection(index: 5, title: "Ideas")

        try writer.save(text: "sixth bucket", to: customSection, now: fixedDate)

        let fileURL = try writer.dailyNoteFileURL(for: fixedDate)
        let content = try String(contentsOf: fileURL, encoding: .utf8)

        XCTAssertTrue(content.contains("# Ideas"))
        XCTAssertTrue(content.contains("sixth bucket"))
    }

    func testAppendToLatestEntryKeepsSingleCodeBlock() throws {
        let tempDir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let firstDate = makeDate(year: 2026, month: 3, day: 2, hour: 11, minute: 34)
        let secondDate = makeDate(year: 2026, month: 3, day: 2, hour: 11, minute: 48)
        var settings = TestSettings(vaultPath: tempDir.path, dailyFolderName: "Daily", dailyFileDateFormat: "yyyy-MM-dd")
        settings.dailyEntryThemePreset = .codeBlockClassic
        let writer = DailyNoteWriter(settings: settings)

        try writer.save(text: "first thought", to: .note, now: firstDate)
        try writer.save(text: "second thought", to: .note, mode: .appendToLatestEntry, now: secondDate)

        let fileURL = try writer.dailyNoteFileURL(for: firstDate)
        let content = try String(contentsOf: fileURL, encoding: .utf8)

        let firstTimestamp = timestamp(from: firstDate)
        let secondTimestamp = timestamp(from: secondDate)
        XCTAssertTrue(content.contains("first thought\n\(firstTimestamp)\n---\nsecond thought\n\(secondTimestamp)\n```"))
        XCTAssertEqual(countOccurrences(of: "```", in: content), 2)
    }

    func testAppendToLatestFallsBackToCreateEntryWhenSectionHasNoCodeBlock() throws {
        let tempDir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let date = makeDate(year: 2026, month: 3, day: 2, hour: 12, minute: 0)
        var settings = TestSettings(vaultPath: tempDir.path, dailyFolderName: "Daily", dailyFileDateFormat: "yyyy-MM-dd")
        settings.dailyEntryThemePreset = .codeBlockClassic
        let writer = DailyNoteWriter(settings: settings)

        let fileURL = try writer.dailyNoteFileURL(for: date)
        try FileManager.default.createDirectory(at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        try "# Note\nmanual text only\n\n# Clip\n".write(to: fileURL, atomically: true, encoding: .utf8)

        try writer.save(text: "append fallback", to: .note, mode: .appendToLatestEntry, now: date)

        let content = try String(contentsOf: fileURL, encoding: .utf8)
        XCTAssertTrue(content.contains("```\nappend fallback\n\(timestamp(from: date))\n```"))
    }

    func testMarkdownQuoteWritesPlainTimestampWithoutInlineCSS() throws {
        let tempDir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let date = makeDate(year: 2026, month: 3, day: 3, hour: 23, minute: 25)
        var settings = TestSettings(vaultPath: tempDir.path, dailyFolderName: "Daily", dailyFileDateFormat: "yyyy-MM-dd")
        settings.dailyEntryThemePreset = .markdownQuote
        let writer = DailyNoteWriter(settings: settings)

        try writer.save(text: "quote body", to: .note, now: date)

        let fileURL = try writer.dailyNoteFileURL(for: date)
        let content = try String(contentsOf: fileURL, encoding: .utf8)
        let expectedTimestamp = timestamp(from: date)

        XCTAssertTrue(content.contains("> quote body"))
        XCTAssertTrue(content.contains("> \(expectedTimestamp)"))
        XCTAssertFalse(content.contains("trace-time"))
        XCTAssertFalse(content.contains("[!"))
    }

    func testPlainTextTimestampWritesTextAndTimestampWithoutWrapper() throws {
        let tempDir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let date = makeDate(year: 2026, month: 3, day: 4, hour: 9, minute: 40)
        var settings = TestSettings(vaultPath: tempDir.path, dailyFolderName: "Daily", dailyFileDateFormat: "yyyy-MM-dd")
        settings.dailyEntryThemePreset = .plainTextTimestamp
        let writer = DailyNoteWriter(settings: settings)

        try writer.save(text: "plain body", to: .note, now: date)

        let fileURL = try writer.dailyNoteFileURL(for: date)
        let content = try String(contentsOf: fileURL, encoding: .utf8)

        XCTAssertTrue(content.contains("plain body\n\(timestamp(from: date))"))
        XCTAssertFalse(content.contains("```"))
        XCTAssertFalse(content.contains("> "))
        XCTAssertFalse(content.contains("[!"))
    }

    func testAppendInPlainTextTimestampModeAppendsUnderLatestTimestamp() throws {
        let tempDir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let firstDate = makeDate(year: 2026, month: 3, day: 4, hour: 9, minute: 41)
        let secondDate = makeDate(year: 2026, month: 3, day: 4, hour: 9, minute: 42)
        var settings = TestSettings(vaultPath: tempDir.path, dailyFolderName: "Daily", dailyFileDateFormat: "yyyy-MM-dd")
        settings.dailyEntryThemePreset = .plainTextTimestamp
        settings.markdownEntrySeparatorStyle = .none
        let writer = DailyNoteWriter(settings: settings)

        try writer.save(text: "entry A", to: .note, now: firstDate)
        try writer.save(text: "entry B", to: .note, mode: .appendToLatestEntry, now: secondDate)

        let fileURL = try writer.dailyNoteFileURL(for: firstDate)
        let content = try String(contentsOf: fileURL, encoding: .utf8)

        XCTAssertTrue(content.contains("entry A\n\(timestamp(from: firstDate))\n---\nentry B\n\(timestamp(from: secondDate))"))
        XCTAssertFalse(content.contains("```"))
        XCTAssertFalse(content.contains("[!"))
    }

    func testRepeatedPlainTextAppendKeepsContinuationOrderAndOlderEntries() throws {
        let tempDir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let date = makeDate(year: 2026, month: 10, day: 16, hour: 9, minute: 0)
        var settings = TestSettings(vaultPath: tempDir.path, dailyFolderName: "Daily", dailyFileDateFormat: "yyyy-MM-dd")
        settings.dailyEntryThemePreset = .plainTextTimestamp
        let writer = DailyNoteWriter(settings: settings)
        try writer.save(text: "older note", to: .note, now: date)
        try writer.save(text: "latest note", to: .note, now: date.addingTimeInterval(60))
        try writer.save(text: "first continuation", to: .note, mode: .appendToLatestEntry, now: date.addingTimeInterval(120))
        try writer.save(text: "second continuation", to: .note, mode: .appendToLatestEntry, now: date.addingTimeInterval(180))

        let fileURL = try writer.dailyNoteFileURL(for: date)
        let content = try String(contentsOf: fileURL, encoding: .utf8)
        let expected = "latest note\n\(timestamp(from: date.addingTimeInterval(60)))\n---\nfirst continuation\n\(timestamp(from: date.addingTimeInterval(120)))\n---\nsecond continuation\n\(timestamp(from: date.addingTimeInterval(180)))"
        let continuedEntry = try XCTUnwrap(content.range(of: expected), content)
        let olderEntry = try XCTUnwrap(content.range(of: "older note\n\(timestamp(from: date))"))
        XCTAssertLessThan(continuedEntry.upperBound, olderEntry.lowerBound)
    }

    func testAppendInMarkdownQuoteModeTargetsLatestQuoteBlock() throws {
        let tempDir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let firstDate = makeDate(year: 2026, month: 3, day: 3, hour: 23, minute: 26)
        let secondDate = makeDate(year: 2026, month: 3, day: 3, hour: 23, minute: 27)
        let appendDate = makeDate(year: 2026, month: 3, day: 3, hour: 23, minute: 28)
        var settings = TestSettings(vaultPath: tempDir.path, dailyFolderName: "Daily", dailyFileDateFormat: "yyyy-MM-dd")
        settings.dailyEntryThemePreset = .markdownQuote
        let writer = DailyNoteWriter(settings: settings)

        try writer.save(text: "quote A", to: .note, now: firstDate)
        try writer.save(text: "quote B", to: .note, now: secondDate)
        try writer.save(text: "quote C", to: .note, mode: .appendToLatestEntry, now: appendDate)

        let fileURL = try writer.dailyNoteFileURL(for: firstDate)
        let content = try String(contentsOf: fileURL, encoding: .utf8)

        guard let newestQuoteRange = content.range(of: "> quote B") else {
            return XCTFail("Missing newest quote block")
        }

        guard let olderQuoteRange = content.range(of: "> quote A") else {
            return XCTFail("Missing older quote block")
        }

        guard let appendedRange = content.range(of: "> ---\n> quote C\n>", options: .backwards) else {
            return XCTFail("Missing appended quote chunk")
        }

        XCTAssertTrue(appendedRange.lowerBound > newestQuoteRange.lowerBound)
        XCTAssertTrue(appendedRange.lowerBound < olderQuoteRange.lowerBound)
    }

    func testEntriesAreSeparatedByBlankLineOnly() throws {
        let tempDir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let firstDate = makeDate(year: 2026, month: 3, day: 3, hour: 23, minute: 31)
        let secondDate = makeDate(year: 2026, month: 3, day: 3, hour: 23, minute: 32)
        var settings = TestSettings(vaultPath: tempDir.path, dailyFolderName: "Daily", dailyFileDateFormat: "yyyy-MM-dd")
        settings.dailyEntryThemePreset = .codeBlockClassic
        let writer = DailyNoteWriter(settings: settings)

        try writer.save(text: "entry one", to: .note, now: firstDate)
        try writer.save(text: "entry two", to: .note, now: secondDate)

        let fileURL = try writer.dailyNoteFileURL(for: firstDate)
        let content = try String(contentsOf: fileURL, encoding: .utf8)
        XCTAssertFalse(content.contains("\n---\n"), "Entries should not have horizontal rule separators")
        XCTAssertFalse(content.contains("\n***\n"), "Entries should not have asterisk separators")
    }

    private func makeDate(year: Int, month: Int, day: Int, hour: Int, minute: Int) -> Date {
        var components = DateComponents()
        components.calendar = Calendar(identifier: .gregorian)
        components.timeZone = TimeZone(secondsFromGMT: 0)
        components.year = year
        components.month = month
        components.day = day
        components.hour = hour
        components.minute = minute
        components.second = 0
        return components.date!
    }

    private func timestamp(from date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd HH:mm"
        return formatter.string(from: date)
    }

    private func countOccurrences(of token: String, in content: String) -> Int {
        content.components(separatedBy: token).count - 1
    }
}

private struct TestSettings: DailyNoteSettingsProviding {
    let vaultPath: String
    let dailyFolderName: String
    let dailyFileDateFormat: String
    var noteWriteMode: NoteWriteMode = .dimension
    var imageAssetsFolderName: String = "assets"

    init(vaultPath: String, dailyFolderName: String, dailyFileDateFormat: String) {
        self.vaultPath = vaultPath
        self.dailyFolderName = dailyFolderName
        self.dailyFileDateFormat = dailyFileDateFormat
    }
    var dailyEntryThemePreset: DailyEntryThemePreset = .plainTextTimestamp
    var markdownEntrySeparatorStyle: MarkdownEntrySeparatorStyle = .horizontalRule
    var threadVaultPath: String { vaultPath }

    func title(for section: NoteSection) -> String {
        section.title
    }

    func header(for section: NoteSection) -> String {
        "# \(title(for: section))"
    }
}
