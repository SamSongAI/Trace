import XCTest
@testable import Trace

final class MarkdownMemoReaderTests: XCTestCase {
    private let date = Date(timeIntervalSince1970: 1_792_123_200)
    private let url = URL(fileURLWithPath: "/tmp/legacy.md")

    func testAllLegacyStylesReadInAnyFolderAndKeepIdentityAfterPrepend() throws {
        let text = "第一条 #产品/设计\n保留第二行"
        for style in LegacyMarkdownFixture.allCases {
            for kind in [MemoFileKind.daily, .document("旧文件")] {
                let first = read("# Note\n\n" + style.daily(text), kind: kind)
                XCTAssertEqual(first.count, 1)
                XCTAssertEqual(first.first?.text, text)
                let updated = read("# Note\n\n" + style.daily("第二条", stamp: "2026-10-16 10:02") + style.daily(text), kind: kind)
                XCTAssertEqual(updated.count, 2)
                XCTAssertEqual(updated.first(where: { $0.text == text })?.id, first.first?.id)
                let document = read("# 研究\n\n" + style.document("# 正文标题\n一段想法 #设计") + style.document("新记录", stamp: "2026-10-16 10:01"), kind: kind)
                XCTAssertEqual(document.count, 2)
                XCTAssertTrue(document.contains { $0.text == "# 正文标题\n一段想法 #设计" })
            }
        }
    }

    func testLegacyContinuationRemainsOneRecord() {
        for style in LegacyMarkdownFixture.allCases {
            let content = style.daily("最初的想法\n2026-10-16 10:00\n---\n后续补充", stamp: "2026-10-16 10:01")
            let records = read(content)
            XCTAssertEqual(records.count, 1)
            XCTAssertTrue(records.first?.text.contains("后续补充") == true)
        }
    }

    func testNestedCodeAndBodyHeadingsRemainInTheirRecord() {
        let body = "# 正文标题\n思考\n```swift\nlet color = \"#FFFFFF\"\n```\n正文 #产品"
        for style in LegacyMarkdownFixture.allCases {
            for kind in [MemoFileKind.daily, .document("研究")] {
                let daily = read(style.daily(body) + style.daily("后一条", stamp: "2026-10-16 10:02"), kind: kind)
                XCTAssertEqual(daily.count, 2)
                XCTAssertTrue(daily.contains { $0.text == body })
                let document = read(style.document(body) + style.document("后一条", stamp: "2026-10-16 10:02"), kind: kind)
                XCTAssertEqual(document.count, 2)
                XCTAssertTrue(document.contains { $0.text == body })
            }
        }
        let code = "```\nlet value = 1\n```\n代码之后的文字"
        XCTAssertEqual(read(LegacyMarkdownFixture.plain.document(code), kind: .document("研究")).first?.text, code)
    }

    func testTagRecognitionIgnoresCodeColorsIssuesAndURLFragments() {
        let text = "# Markdown 标题\n想法 #产品/设计 #阅读 #阅读 #123 #FFFFFF #abc\n`#不是标签` https://example.com/page#anchor [链接](https://example.com/#fragment)\n```swift\n#代码\n```"
        XCTAssertEqual(Set(MemoTags.extract(from: text)), ["产品/设计", "阅读"])
        let memo = MemoRecord(text: "SwiftUI 中文输入体验", date: date, fileURL: url, tags: ["产品/设计"])
        XCTAssertTrue(memo.matches(query: "swiftui 输入 产品", filter: .all))
        XCTAssertFalse(memo.matches(query: "SwiftUI 不存在", filter: .all))
    }

    func testScannerRefreshesChangesDeletesAndKeepsSameMinuteOrder() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: root.appendingPathComponent("Daily"), withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let file = root.appendingPathComponent("Daily/旧文件.md")
        let original = LegacyMarkdownFixture.fenced.document("第一条")
        try original.write(to: file, atomically: true, encoding: .utf8)
        let scanner = MemoLibraryScanner()
        let config = MemoLibraryConfiguration(rootDirectory: root)
        XCTAssertEqual(scanner.scan(config).records.count, 1)
        XCTAssertEqual(try String(contentsOf: file, encoding: .utf8), original)
        try (original + LegacyMarkdownFixture.plain.document("第二条")).write(to: file, atomically: true, encoding: .utf8)
        XCTAssertEqual(scanner.scan(config).records.map(\.text), ["第二条", "第一条"])
        try FileManager.default.removeItem(at: file)
        XCTAssertTrue(scanner.scan(config).records.isEmpty)
        let archive = root.appendingPathComponent("历史归档")
        try FileManager.default.createDirectory(at: archive, withIntermediateDirectories: true)
        for (index, style) in LegacyMarkdownFixture.allCases.enumerated() {
            try style.daily("旧记录\(index)").write(to: archive.appendingPathComponent("\(index).md"), atomically: true, encoding: .utf8)
        }
        XCTAssertEqual(scanner.scan(config).records.count, 3)
    }

    func testOrdinaryProseAndCodeDoNotBecomeTimestampedRecords() {
        let prose = "# 一篇普通文章\n\n这里没有捕获日期。"
        let projection = MarkdownMemoReader().projection(in: prose, fileURL: url, kind: .document("文章"), fallbackDate: date)
        XCTAssertTrue(projection.records.isEmpty)
        XCTAssertTrue(projection.documentBody.contains("这里没有捕获日期"))
        XCTAssertTrue(read("```swift\nlet date = \"2026-10-16 10:00\"\n```\n").isEmpty)
    }

    private func read(_ markdown: String, kind: MemoFileKind = .daily) -> [MemoRecord] {
        MarkdownMemoReader().projection(in: markdown, fileURL: url, kind: kind, fallbackDate: date).records
    }
}
