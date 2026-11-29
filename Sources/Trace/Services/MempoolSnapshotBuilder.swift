import CryptoKit
import Foundation

struct MempoolTx: Codable, Equatable {
    let id: String
    let time: String?
    let section: String
    let text: String
    let chars: Int
    let images: [String]
    let hasCode: Bool
}

struct MempoolSectionStat: Codable, Equatable {
    let section: String
    var count: Int
    var chars: Int
}

struct MempoolBlock: Codable, Equatable {
    let date: String
    let weekday: String
    let filePath: String
    let relativePath: String
    let txCount: Int
    let charCount: Int
    let dominantSection: String
    let sections: [MempoolSectionStat]
    let summary: String?
    let txs: [MempoolTx]
    var isMempool: Bool?
    var height: Int?
    var daysAgo: Int?
}

struct MempoolStats: Codable, Equatable {
    let totalBlocks: Int
    let totalTxs: Int
    let totalChars: Int
    let avgCharsPerBlock: Int
    let currentStreakDays: Int
    let activeDaysThisMonth: Int
    let daysInThisMonth: Int
    let sectionTotals: [MempoolSectionStat]
}

struct MempoolSnapshot: Codable, Equatable {
    let sourceDir: String
    let generatedAt: String
    let mempool: MempoolBlock
    let blocks: [MempoolBlock]
    let stats: MempoolStats
}

/// Strictly read-only parser that projects Obsidian/Trace Daily Markdown files into a Mempool snapshot.
enum MempoolSnapshotBuilder {
    private static let ignoredDirectories: Set<String> = [
        ".obsidian", ".git", ".claude", ".qoder", ".agent", ".agents",
        ".gstack", ".trae", ".vscode", ".windsurf", ".trace",
        "assets", "attachments", "附件", "node_modules"
    ]

    private static let weekdayZH = ["星期日", "星期一", "星期二", "星期三", "星期四", "星期五", "星期六"]

    private static let isoDateRegex = try! NSRegularExpression(pattern: #"(\d{4})-(\d{1,2})-(\d{1,2})"#)
    private static let cnDateRegex = try! NSRegularExpression(pattern: #"(\d{4})[\s年]+(\d{1,2})月(\d{1,2})日"#)
    private static let nestedDateRegex = try! NSRegularExpression(pattern: #"^(\d{4})/(\d{1,2})/(\d{1,2})\.md$"#)
    private static let headingRegex = try! NSRegularExpression(pattern: #"^(#{1,2})\s+(.+?)\s*$"#)
    private static let h2TimestampRegex = try! NSRegularExpression(pattern: #"^##\s+(\d{4}-\d{2}-\d{2})\s+(\d{2}:\d{2})\s*$"#)
    private static let pillTimestampRegex = try! NSRegularExpression(pattern: #"^`(?:\d{4}-\d{2}-\d{2}\s+)?(\d{2}:\d{2})`\s*$"#)
    private static let bulletTimestampRegex = try! NSRegularExpression(pattern: #"^-\s+`(?:\d{4}-\d{2}-\d{2}\s+)?(\d{2}:\d{2})`\s*(.*)$"#)
    private static let trailingTimestampRegex = try! NSRegularExpression(pattern: #"^\d{4}-\d{2}-\d{2}\s+(\d{2}:\d{2})$"#)
    private static let imageLinkRegex = try! NSRegularExpression(pattern: #"!\[[^\]]*\]\((?:<([^>]+)>|([^)\s]+))\)"#)
    private static let fenceOpenRegex = try! NSRegularExpression(pattern: #"^\s*(```+|~~~+)"#)

    private static var gregorianCalendar: Calendar {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone.current
        return cal
    }

    static func buildSnapshot(
        in rootDirectory: URL,
        today: Date = Date(),
        fileManager: FileManager = .default
    ) -> MempoolSnapshot {
        let cal = gregorianCalendar
        let todayStart = cal.startOfDay(for: today)
        let root = rootDirectory.standardizedFileURL.resolvingSymlinksInPath()

        var byDate: [Date: MempoolBlock] = [:]

        var isDir: ObjCBool = false
        if fileManager.fileExists(atPath: root.path, isDirectory: &isDir), isDir.boolValue {
            let files = collectMarkdownFiles(under: root, fileManager: fileManager)
            for fileURL in files {
                let relPath = relativePath(of: fileURL, under: root)
                guard let noteDay = parseDate(from: fileURL, relativePath: relPath, calendar: cal) else {
                    continue
                }
                let parsed = parseDailyFile(at: fileURL, relativePath: relPath, noteDay: noteDay, calendar: cal)
                if let existing = byDate[noteDay] {
                    let mergedTxs = existing.txs + parsed.txs
                    byDate[noteDay] = summarizeBlock(
                        noteDay: noteDay,
                        fileURL: fileURL,
                        relativePath: parsed.relativePath,
                        txs: mergedTxs,
                        summary: existing.summary ?? parsed.summary,
                        calendar: cal
                    )
                } else {
                    byDate[noteDay] = parsed
                }
            }
        }

        let todayISO = isoString(for: todayStart, calendar: cal)
        var todayBlock = byDate[todayStart] ?? MempoolBlock(
            date: todayISO,
            weekday: weekdayString(for: todayStart, calendar: cal),
            filePath: "",
            relativePath: "\(todayISO).md",
            txCount: 0,
            charCount: 0,
            dominantSection: "Note",
            sections: [],
            summary: nil,
            txs: [],
            isMempool: true,
            height: nil,
            daysAgo: nil
        )
        todayBlock.isMempool = true

        let pastDatesAsc = byDate.keys.filter { $0 < todayStart }.sorted()
        var heightMap: [Date: Int] = [:]
        for (idx, d) in pastDatesAsc.enumerated() {
            heightMap[d] = idx + 1
        }

        var blocks: [MempoolBlock] = []
        for d in pastDatesAsc.reversed() {
            guard var blk = byDate[d] else { continue }
            blk.height = heightMap[d]
            blk.daysAgo = cal.dateComponents([.day], from: d, to: todayStart).day ?? 0
            blk.isMempool = false
            blocks.append(blk)
        }

        let allNonEmptyDates = byDate
            .filter { $0.value.txCount > 0 }
            .keys
            .sorted(by: >)
        let totalTxs = todayBlock.txCount + blocks.reduce(0) { $0 + $1.txCount }
        let totalChars = todayBlock.charCount + blocks.reduce(0) { $0 + $1.charCount }

        var sectionTotalsMap: [String: MempoolSectionStat] = [:]
        for blk in [todayBlock] + blocks {
            for sec in blk.sections {
                var item = sectionTotalsMap[sec.section] ?? MempoolSectionStat(section: sec.section, count: 0, chars: 0)
                item.count += sec.count
                item.chars += sec.chars
                sectionTotalsMap[sec.section] = item
            }
        }
        let sectionTotals = sectionTotalsMap.values.sorted {
            if $0.count != $1.count { return $0.count > $1.count }
            if $0.chars != $1.chars { return $0.chars > $1.chars }
            return $0.section < $1.section
        }

        let todayComps = cal.dateComponents([.year, .month], from: todayStart)
        let daysInMonth = cal.range(of: .day, in: .month, for: todayStart)?.count ?? 30
        let activeDaysThisMonth = byDate.filter { day, blk in
            let c = cal.dateComponents([.year, .month], from: day)
            return c.year == todayComps.year && c.month == todayComps.month && blk.txCount > 0
        }.count

        let stats = MempoolStats(
            totalBlocks: blocks.count,
            totalTxs: totalTxs,
            totalChars: totalChars,
            avgCharsPerBlock: blocks.isEmpty ? 0 : Int((Double(blocks.reduce(0) { $0 + $1.charCount }) / Double(blocks.count)).rounded()),
            currentStreakDays: computeStreak(sortedDatesDesc: allNonEmptyDates, today: todayStart, calendar: cal),
            activeDaysThisMonth: activeDaysThisMonth,
            daysInThisMonth: daysInMonth,
            sectionTotals: sectionTotals
        )

        return MempoolSnapshot(
            sourceDir: root.path,
            generatedAt: generatedAtString(for: today),
            mempool: todayBlock,
            blocks: blocks,
            stats: stats
        )
    }

    static func parseDate(from fileURL: URL, relativePath: String, calendar: Calendar = gregorianCalendar) -> Date? {
        if let m = firstMatch(nestedDateRegex, in: relativePath),
           let y = intGroup(m, 1, in: relativePath),
           let mo = intGroup(m, 2, in: relativePath),
           let d = intGroup(m, 3, in: relativePath) {
            return safeDate(year: y, month: mo, day: d, calendar: calendar)
        }

        let stem = fileURL.deletingPathExtension().lastPathComponent
        if let m = firstMatch(isoDateRegex, in: stem),
           let y = intGroup(m, 1, in: stem),
           let mo = intGroup(m, 2, in: stem),
           let d = intGroup(m, 3, in: stem) {
            return safeDate(year: y, month: mo, day: d, calendar: calendar)
        }

        if let m = firstMatch(cnDateRegex, in: stem),
           let y = intGroup(m, 1, in: stem),
           let mo = intGroup(m, 2, in: stem),
           let d = intGroup(m, 3, in: stem) {
            return safeDate(year: y, month: mo, day: d, calendar: calendar)
        }

        return nil
    }

    static func parseDailyFile(
        at fileURL: URL,
        relativePath: String,
        noteDay: Date,
        calendar: Calendar = gregorianCalendar
    ) -> MempoolBlock {
        let raw = (try? String(contentsOf: fileURL, encoding: .utf8)) ?? ""
        let (summary, body) = extractFrontmatter(raw)
        let lines = body.components(separatedBy: "\n")

        var txs: [MempoolTx] = []
        var currentSection = "Note"
        var currentH2Time: String?
        var sectionBuf: [String] = []
        var fence: (Character, Int)?

        func flushSegment() {
            guard !sectionBuf.isEmpty else {
                currentH2Time = nil
                return
            }

            if let h2Time = currentH2Time {
                let text = sectionBuf.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
                if !text.isEmpty {
                    txs.append(makeTx(index: txs.count, time: h2Time, section: currentSection, rawText: text, relPath: relativePath))
                }
                sectionBuf.removeAll()
                currentH2Time = nil
                return
            }

            let bulletTxs = parsePillAndBulletSection(
                lines: sectionBuf,
                section: currentSection,
                relPath: relativePath,
                startIndex: txs.count
            )
            if !bulletTxs.isEmpty {
                txs.append(contentsOf: bulletTxs)
            } else {
                let legacyTxs = parseLegacyTrailingSection(
                    lines: sectionBuf,
                    section: currentSection,
                    relPath: relativePath,
                    startIndex: txs.count
                )
                if !legacyTxs.isEmpty {
                    txs.append(contentsOf: legacyTxs)
                } else {
                    let text = sectionBuf.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
                    if !text.isEmpty {
                        txs.append(makeTx(index: txs.count, time: nil, section: currentSection, rawText: text, relPath: relativePath))
                    }
                }
            }
            sectionBuf.removeAll()
        }

        for line in lines {
            let stripped = line.trimmingCharacters(in: .whitespaces)
            if let active = fence {
                sectionBuf.append(line)
                if stripped.count >= active.1, stripped.allSatisfy({ $0 == active.0 }) {
                    fence = nil
                }
                continue
            }

            if !line.hasPrefix("  "), !line.hasPrefix("\t"),
               let fm = firstMatch(fenceOpenRegex, in: line),
               let token = stringGroup(fm, 1, in: line),
               let firstChar = token.first {
                let rest = String(stripped.dropFirst(token.count))
                if !rest.contains(token) {
                    fence = (firstChar, token.count)
                }
                sectionBuf.append(line)
                continue
            }

            if let h2 = firstMatch(h2TimestampRegex, in: line),
               let time = stringGroup(h2, 2, in: line) {
                flushSegment()
                currentH2Time = time
                continue
            }

            if let hm = firstMatch(headingRegex, in: line),
               let title = stringGroup(hm, 2, in: line) {
                flushSegment()
                let cleanedTitle = title.trimmingCharacters(in: .whitespaces)
                currentSection = cleanedTitle.isEmpty ? "Note" : cleanedTitle
                continue
            }

            sectionBuf.append(line)
        }

        flushSegment()
        return summarizeBlock(
            noteDay: noteDay,
            fileURL: fileURL,
            relativePath: relativePath,
            txs: txs,
            summary: summary,
            calendar: calendar
        )
    }

    // MARK: - Section Entry Parsers

    private enum EntryMode {
        case pill
        case bullet
    }

    private static func parsePillAndBulletSection(
        lines: [String],
        section: String,
        relPath: String,
        startIndex: Int
    ) -> [MempoolTx] {
        var txs: [MempoolTx] = []
        var currentTime: String?
        var currentMode: EntryMode?
        var currentLines: [String] = []
        var fence: (Character, Int)?

        func flush() {
            guard let time = currentTime else { return }
            var trimmedLines = currentLines
            while let last = trimmedLines.last?.trimmingCharacters(in: .whitespaces), last.isEmpty || last == "---" {
                trimmedLines.removeLast()
            }
            while let first = trimmedLines.first?.trimmingCharacters(in: .whitespaces), first.isEmpty {
                trimmedLines.removeFirst()
            }
            let body = trimmedLines.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
            if !body.isEmpty {
                txs.append(makeTx(index: startIndex + txs.count, time: time, section: section, rawText: body, relPath: relPath))
            }
            currentTime = nil
            currentMode = nil
            currentLines.removeAll()
        }

        for line in lines {
            if let active = fence {
                let textLine = currentMode == .bullet ? dedentContinuation(line) : line
                currentLines.append(textLine)
                let stripped = textLine.trimmingCharacters(in: .whitespaces)
                if stripped.count >= active.1, stripped.allSatisfy({ $0 == active.0 }) {
                    fence = nil
                }
                continue
            }

            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if let pm = firstMatch(pillTimestampRegex, in: trimmed),
               let time = stringGroup(pm, 1, in: trimmed) {
                flush()
                currentTime = time
                currentMode = .pill
                currentLines = []
                continue
            }

            if let bm = firstMatch(bulletTimestampRegex, in: line),
               let time = stringGroup(bm, 1, in: line) {
                flush()
                currentTime = time
                currentMode = .bullet
                let firstPart = stringGroup(bm, 2, in: line) ?? ""
                currentLines = firstPart.isEmpty ? [] : [firstPart]
                continue
            }

            guard currentTime != nil else { continue }

            if currentMode == .bullet {
                if line.isEmpty || line.hasPrefix("  ") || line.hasPrefix("\t") {
                    let dedented = line.isEmpty ? "" : dedentContinuation(line)
                    currentLines.append(dedented)
                    trackOpenFenceIfNeeded(in: dedented, fence: &fence)
                } else {
                    flush()
                }
            } else {
                currentLines.append(line)
                trackOpenFenceIfNeeded(in: line, fence: &fence)
            }
        }

        flush()
        return txs
    }

    private static func parseLegacyTrailingSection(
        lines: [String],
        section: String,
        relPath: String,
        startIndex: Int
    ) -> [MempoolTx] {
        var txs: [MempoolTx] = []
        var buf: [String] = []
        var fence: (Character, Int)?

        for line in lines {
            let stripped = line.trimmingCharacters(in: .whitespaces)
            if let active = fence {
                if stripped.count >= active.1, stripped.allSatisfy({ $0 == active.0 }) {
                    var fenceTime: String?
                    if let lastLine = buf.last?.trimmingCharacters(in: .whitespaces),
                       let ts = firstMatch(trailingTimestampRegex, in: lastLine),
                       let t = stringGroup(ts, 1, in: lastLine) {
                        fenceTime = t
                        buf.removeLast()
                    }
                    buf.append(line)
                    let body = buf.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
                    if let fenceTime, !body.isEmpty {
                        txs.append(makeTx(index: startIndex + txs.count, time: fenceTime, section: section, rawText: body, relPath: relPath))
                        buf.removeAll()
                    }
                    fence = nil
                    continue
                }
                buf.append(line)
                continue
            }

            if let fm = firstMatch(fenceOpenRegex, in: line),
               let token = stringGroup(fm, 1, in: line),
               let firstChar = token.first {
                let rest = String(stripped.dropFirst(token.count))
                if !rest.contains(token) || stripped.count == token.count {
                    fence = (firstChar, token.count)
                    buf.append(line)
                    continue
                }
            }

            if let ts = firstMatch(trailingTimestampRegex, in: stripped),
               let time = stringGroup(ts, 1, in: stripped) {
                let body = buf.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
                if !body.isEmpty {
                    txs.append(makeTx(index: startIndex + txs.count, time: time, section: section, rawText: body, relPath: relPath))
                }
                buf.removeAll()
                continue
            }

            if stripped.hasPrefix(">") {
                let afterQuote = String(stripped.dropFirst()).trimmingCharacters(in: .whitespaces)
                if let qts = firstMatch(trailingTimestampRegex, in: afterQuote),
                   let time = stringGroup(qts, 1, in: afterQuote) {
                    let cleanedLines: [String] = buf.map { rawLine in
                        let bs = rawLine.trimmingCharacters(in: .whitespaces)
                        if bs == ">" { return "" }
                        if bs.hasPrefix("> ") { return String(bs.dropFirst(2)) }
                        if bs.hasPrefix(">") { return String(bs.dropFirst()) }
                        return rawLine
                    }
                    let body = cleanedLines.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
                    if !body.isEmpty {
                        txs.append(makeTx(index: startIndex + txs.count, time: time, section: section, rawText: body, relPath: relPath))
                    }
                    buf.removeAll()
                    continue
                }
            }

            buf.append(line)
        }

        let leftover = buf.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
        if !leftover.isEmpty && !txs.isEmpty {
            txs.append(makeTx(index: startIndex + txs.count, time: nil, section: section, rawText: leftover, relPath: relPath))
        }

        return txs
    }

    // MARK: - Helpers

    private static func collectMarkdownFiles(under root: URL, fileManager: FileManager) -> [URL] {
        var results: [URL] = []

        func walk(_ directory: URL) {
            guard let items = try? fileManager.contentsOfDirectory(
                at: directory,
                includingPropertiesForKeys: [.isDirectoryKey, .isRegularFileKey],
                options: []
            ) else { return }

            let sorted = items.sorted { $0.lastPathComponent < $1.lastPathComponent }
            for url in sorted {
                let name = url.lastPathComponent
                let values = try? url.resourceValues(forKeys: [.isDirectoryKey, .isRegularFileKey])
                if values?.isDirectory == true {
                    if ignoredDirectories.contains(name) || name.hasPrefix(".") {
                        continue
                    }
                    walk(url)
                } else if values?.isRegularFile == true, name.hasSuffix(".md") {
                    results.append(url)
                }
            }
        }

        walk(root)
        return results
    }

    private static func relativePath(of fileURL: URL, under root: URL) -> String {
        let rootPath = root.standardizedFileURL.resolvingSymlinksInPath().path
        let filePath = fileURL.standardizedFileURL.resolvingSymlinksInPath().path
        if filePath.hasPrefix(rootPath + "/") {
            return String(filePath.dropFirst(rootPath.count + 1))
        }
        return fileURL.lastPathComponent
    }

    private static func extractFrontmatter(_ text: String) -> (summary: String?, body: String) {
        let normalized = text
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
        let lines = normalized.components(separatedBy: "\n")
        guard let first = lines.first, first.trimmingCharacters(in: .whitespaces) == "---" else {
            return (nil, normalized)
        }

        var summary: String?
        var endIndex: Int?
        for i in 1..<lines.count {
            let stripped = lines[i].trimmingCharacters(in: .whitespaces)
            if stripped == "---" || stripped == "..." {
                endIndex = i
                break
            }
            if stripped.lowercased().hasPrefix("summary:") {
                let value = String(stripped.dropFirst("summary:".count))
                    .trimmingCharacters(in: .whitespaces)
                    .trimmingCharacters(in: CharacterSet(charactersIn: "\"'"))
                if !value.isEmpty {
                    summary = value
                }
            }
        }

        guard let endIndex else {
            return (nil, normalized)
        }
        let body = lines[(endIndex + 1)...].joined(separator: "\n")
        return (summary, body)
    }

    private static func makeTx(index: Int, time: String?, section: String, rawText: String, relPath: String) -> MempoolTx {
        let cleaned = rawText.trimmingCharacters(in: .whitespacesAndNewlines)
        let images = extractImages(from: cleaned)
        let hasCode = cleaned.contains("```") || cleaned.contains("~~~")
        let seed = "\(relPath):\(index):\(time ?? ""):\(String(cleaned.prefix(40)))"
        let digest = SHA256.hash(data: Data(seed.utf8)).prefix(6).map { String(format: "%02x", $0) }.joined()
        return MempoolTx(
            id: digest,
            time: time,
            section: section,
            text: cleaned,
            chars: cleaned.count,
            images: images,
            hasCode: hasCode
        )
    }

    private static func summarizeBlock(
        noteDay: Date,
        fileURL: URL,
        relativePath: String,
        txs: [MempoolTx],
        summary: String?,
        calendar: Calendar
    ) -> MempoolBlock {
        var counts: [String: MempoolSectionStat] = [:]
        for tx in txs {
            var stat = counts[tx.section] ?? MempoolSectionStat(section: tx.section, count: 0, chars: 0)
            stat.count += 1
            stat.chars += tx.chars
            counts[tx.section] = stat
        }

        let sectionsSorted = counts.values.sorted {
            if $0.count != $1.count { return $0.count > $1.count }
            if $0.chars != $1.chars { return $0.chars > $1.chars }
            return $0.section < $1.section
        }

        let dominant = sectionsSorted.first?.section ?? "Note"
        let totalChars = txs.reduce(0) { $0 + $1.chars }

        return MempoolBlock(
            date: isoString(for: noteDay, calendar: calendar),
            weekday: weekdayString(for: noteDay, calendar: calendar),
            filePath: fileURL.path,
            relativePath: relativePath,
            txCount: txs.count,
            charCount: totalChars,
            dominantSection: dominant,
            sections: sectionsSorted,
            summary: summary,
            txs: txs,
            isMempool: nil,
            height: nil,
            daysAgo: nil
        )
    }

    private static func computeStreak(sortedDatesDesc: [Date], today: Date, calendar: Calendar) -> Int {
        guard !sortedDatesDesc.isEmpty else { return 0 }
        let dateSet = Set(sortedDatesDesc)
        guard let yesterday = calendar.date(byAdding: .day, value: -1, to: today) else { return 0 }
        var cursor = dateSet.contains(today) ? today : yesterday
        var streak = 0
        while dateSet.contains(cursor) {
            streak += 1
            guard let prev = calendar.date(byAdding: .day, value: -1, to: cursor) else { break }
            cursor = prev
        }
        return streak
    }

    private static func extractImages(from text: String) -> [String] {
        let range = NSRange(text.startIndex..., in: text)
        return imageLinkRegex.matches(in: text, options: [], range: range).compactMap { match in
            let raw = stringGroup(match, 1, in: text) ?? stringGroup(match, 2, in: text)
            let trimmed = raw?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            return trimmed.isEmpty ? nil : trimmed
        }
    }

    private static func dedentContinuation(_ line: String) -> String {
        if line.hasPrefix("  ") { return String(line.dropFirst(2)) }
        if line.hasPrefix("\t") { return String(line.dropFirst()) }
        return line
    }

    private static func trackOpenFenceIfNeeded(in line: String, fence: inout (Character, Int)?) {
        let stripped = line.trimmingCharacters(in: .whitespaces)
        guard let fm = firstMatch(fenceOpenRegex, in: line),
              let token = stringGroup(fm, 1, in: line),
              let firstChar = token.first else {
            return
        }
        let rest = String(stripped.dropFirst(token.count))
        if !rest.contains(token) {
            fence = (firstChar, token.count)
        }
    }

    private static func safeDate(year: Int, month: Int, day: Int, calendar: Calendar) -> Date? {
        var comps = DateComponents()
        comps.calendar = calendar
        comps.timeZone = calendar.timeZone
        comps.year = year
        comps.month = month
        comps.day = day
        guard let date = calendar.date(from: comps) else { return nil }
        let roundTrip = calendar.dateComponents([.year, .month, .day], from: date)
        guard roundTrip.year == year, roundTrip.month == month, roundTrip.day == day else {
            return nil
        }
        return calendar.startOfDay(for: date)
    }

    private static func isoString(for date: Date, calendar: Calendar) -> String {
        let c = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", c.year ?? 1970, c.month ?? 1, c.day ?? 1)
    }

    private static func weekdayString(for date: Date, calendar: Calendar) -> String {
        let idx = calendar.component(.weekday, from: date) - 1
        return weekdayZH.indices.contains(idx) ? weekdayZH[idx] : ""
    }

    private static func generatedAtString(for date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd'T'HH:mm:ss"
        return formatter.string(from: date)
    }

    private static func firstMatch(_ regex: NSRegularExpression, in string: String) -> NSTextCheckingResult? {
        let range = NSRange(string.startIndex..., in: string)
        return regex.firstMatch(in: string, options: [], range: range)
    }

    private static func stringGroup(_ match: NSTextCheckingResult, _ index: Int, in string: String) -> String? {
        let nsRange = match.range(at: index)
        guard nsRange.location != NSNotFound, let range = Range(nsRange, in: string) else {
            return nil
        }
        return String(string[range])
    }

    private static func intGroup(_ match: NSTextCheckingResult, _ index: Int, in string: String) -> Int? {
        guard let s = stringGroup(match, index, in: string) else { return nil }
        return Int(s)
    }
}
