import XCTest
@testable import Trace

final class MempoolSnapshotBuilderTests: XCTestCase {
    private var root: URL!

    override func setUpWithError() throws {
        root = FileManager.default.temporaryDirectory.appendingPathComponent("MempoolTests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try FileManager.default.removeItem(at: root)
    }

    func testRecognizesSupportedDateFilenames() {
        XCTAssertNotNil(MempoolSnapshotBuilder.parseDate(from: root.appendingPathComponent("2026-11-29.md"), relativePath: "2026-11-29.md"))
        XCTAssertNotNil(MempoolSnapshotBuilder.parseDate(from: root.appendingPathComponent("2026 11月29日 星期日.md"), relativePath: "2026 11月29日 星期日.md"))
        XCTAssertNotNil(MempoolSnapshotBuilder.parseDate(from: root.appendingPathComponent("2026/03/05.md"), relativePath: "2026/03/05.md"))
        XCTAssertNil(MempoolSnapshotBuilder.parseDate(from: root.appendingPathComponent("notes.md"), relativePath: "notes.md"))
        XCTAssertNil(MempoolSnapshotBuilder.parseDate(from: root.appendingPathComponent("2026-02-30.md"), relativePath: "2026-02-30.md"))
    }

    func testParsesDateTimePillBulletLegacyAndFencedCode() throws {
        let mdURL = root.appendingPathComponent("2026 11月29日 星期日.md")
        let markdown = [
            "---",
            "summary: 梳理今日想法",
            "---",
            "",
            "## Note",
            "",
            "`2026-11-29 19:17`",
            "",
            "第一条时间戳胶囊内容。",
            "",
            "第二段。",
            "",
            "---",
            "",
            "`20:27`",
            "仅时间胶囊格式。",
            "",
            "---",
            "",
            "- `20:35` 列表项条目",
            "  缩进续行",
            "",
            "## Trace",
            "",
            "`2026-11-29 21:00`",
            "",
            "```markdown",
            "---",
            "`20:99`",
            "```",
            "",
            "![image](assets/2026-11-29/shot.png)",
            ""
        ].joined(separator: "\n")
        try markdown.write(to: mdURL, atomically: true, encoding: .utf8)

        let today = makeDay(year: 2026, month: 11, day: 29)
        let snap = MempoolSnapshotBuilder.buildSnapshot(in: root, today: today)

        XCTAssertEqual(snap.mempool.summary, "梳理今日想法")
        XCTAssertEqual(snap.mempool.txCount, 4)
        XCTAssertEqual(snap.mempool.dominantSection, "Note")
        XCTAssertEqual(snap.mempool.txs[0].time, "21:00")
        XCTAssertEqual(snap.mempool.txs[0].section, "Trace")
        XCTAssertTrue(snap.mempool.txs[0].hasCode)
        XCTAssertEqual(snap.mempool.txs[0].images, ["assets/2026-11-29/shot.png"])
        XCTAssertEqual(snap.mempool.txs[1].time, "20:35")
        XCTAssertEqual(snap.mempool.txs[1].text, "列表项条目\n缩进续行")
        XCTAssertEqual(snap.mempool.txs[2].time, "20:27")
        XCTAssertEqual(snap.mempool.txs[3].time, "19:17")
        XCTAssertEqual(snap.mempool.txs[3].text, "第一条时间戳胶囊内容。\n\n第二段。")
    }

    func testParsesLegacyH2AndTrailingTimestamps() throws {
        try "## 2026-11-27 10:00\n\n第1天\n".write(
            to: root.appendingPathComponent("2026-11-27.md"), atomically: true, encoding: .utf8
        )
        try "# Note\n\n第2天\n2026-11-28 18:15\n\n> 引用消息\n>\n> 2026-11-28 19:00\n".write(
            to: root.appendingPathComponent("2026-11-28.md"), atomically: true, encoding: .utf8
        )
        try "## Note\n\n`2026-11-29 09:00`\n\n今天\n".write(
            to: root.appendingPathComponent("2026-11-29.md"), atomically: true, encoding: .utf8
        )

        let snap = MempoolSnapshotBuilder.buildSnapshot(in: root, today: makeDay(year: 2026, month: 11, day: 29))
        XCTAssertEqual(snap.blocks.count, 2)
        XCTAssertEqual(snap.blocks[0].height, 2)
        XCTAssertEqual(snap.blocks[0].txCount, 2)
        XCTAssertEqual(snap.blocks[0].txs[0].text, "引用消息")
        XCTAssertEqual(snap.blocks[0].txs[1].text, "第2天")
        XCTAssertEqual(snap.blocks[1].height, 1)
        XCTAssertEqual(snap.mempool.txCount, 1)
        XCTAssertEqual(snap.mempool.txs[0].text, "今天")
    }

    func testSortsMultiSectionEntriesDescendingByTime() throws {
        let mdURL = root.appendingPathComponent("2026 11月30日 星期一.md")
        let markdown = [
            "## GP",
            "",
            "`2026-11-30 00:21`",
            "",
            "产品界面思考",
            "",
            "## Note",
            "",
            "`2026-11-30 13:19`",
            "",
            "网站借鉴",
            "",
            "---",
            "",
            "`2026-11-30 00:22`",
            "",
            "对比案例",
            "",
            "## Trading",
            "",
            "`2026-11-30 14:17`",
            "",
            "加仓记录",
            "",
            "---",
            "",
            "`2026-11-30 13:19`",
            "",
            "首次记录",
            ""
        ].joined(separator: "\n")
        try markdown.write(to: mdURL, atomically: true, encoding: .utf8)

        let today = makeDay(year: 2026, month: 11, day: 30)
        let snap = MempoolSnapshotBuilder.buildSnapshot(in: root, today: today)

        XCTAssertEqual(snap.mempool.txs.map(\.time), ["14:17", "13:19", "13:19", "00:22", "00:21"])
        XCTAssertEqual(snap.mempool.txs.map(\.section), ["Trading", "Note", "Trading", "Note", "GP"])
    }

    private func makeDay(year: Int, month: Int, day: Int) -> Date {
        var c = DateComponents()
        c.calendar = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone.current
        c.year = year
        c.month = month
        c.day = day
        c.hour = 12
        return c.date!
    }
}
