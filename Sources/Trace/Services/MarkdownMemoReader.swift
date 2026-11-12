import Foundation

enum MemoFileKind: Equatable {
    case daily
    case document(String)
}

struct MarkdownMemoProjection {
    let records: [MemoRecord]
    let documentBody: String
}

/// A read-only projection of Markdown. Rebuilding this projection never rewrites a note.
struct MarkdownMemoReader {
    func records(in markdown: String, fileURL: URL, kind: MemoFileKind, fallbackDate: Date,
                 sectionTitles: Set<String> = Set(["Note", "Memo", "Clip", "Link", "Task", "Project"])) -> [MemoRecord] {
        projection(in: markdown, fileURL: fileURL, kind: kind, fallbackDate: fallbackDate,
                   sectionTitles: sectionTitles, timestampedOnly: false).records
    }

    /// Ordinary documents retain all non-record content instead of receiving fabricated capture dates.
    func projection(in markdown: String, fileURL: URL, kind: MemoFileKind, fallbackDate: Date,
                    sectionTitles: Set<String> = Set(["Note", "Memo", "Clip", "Link", "Task", "Project"]),
                    timestampedOnly: Bool = true) -> MarkdownMemoProjection {
        var lines = markdown.replacingOccurrences(of: "\r\n", with: "\n").components(separatedBy: "\n")
        var frontmatter: [String] = []
        if lines.first == "---", let end = lines.dropFirst().firstIndex(of: "---") {
            frontmatter = Array(lines.prefix(end + 1))
            lines.removeFirst(end + 1)
        }
        let isDaily: Bool = { if case .daily = kind { return true }; return false }()
        var consumed = Set<Int>()
        var blockIndices: [Int] = []
        var blockStorageWrapper = false
        var headingIndex: Int?
        var section: String?
        if case .document(let name) = kind { section = name }
        var block: [String] = []
        var fence: (character: Character, length: Int, storageWrapper: Bool)?
        var headingDate: Date?
        var result: [MemoRecord] = []
        var occurrences: [String: Int] = [:]

        func emit() {
            var body = trim(block)
            let sourceBlock = body.joined(separator: "\n")
            let sourceIndices = blockIndices
            let storageWrapper = blockStorageWrapper
            block = []
            blockIndices = []
            blockStorageWrapper = false
            guard !body.isEmpty else { return }
            if let first = body.first, let last = body.last,
               first == "```", last == "```",
               (headingDate != nil || (!timestampedOnly || storageWrapper) && body.dropLast().last.flatMap(timestamp) != nil) {
                body = trim(Array(body.dropFirst().dropLast()))
            }
            if body.allSatisfy({ $0.isEmpty || $0.hasPrefix(">") }) {
                body = body.map(unquote)
                body = trim(body)
            }
            let trailingDate = headingDate == nil ? body.last.flatMap(timestamp) : nil
            if trailingDate != nil { body.removeLast(); body = trim(body) }
            let text = body.joined(separator: "\n")
            guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                  !timestampedOnly || headingDate != nil || trailingDate != nil else { return }
            consumed.formUnion(sourceIndices)
            if let headingIndex { consumed.insert(headingIndex) }
            var tags = MemoTags.extract(from: text)
            if let section, !section.isEmpty { tags.append(section) }
            let date = headingDate ?? trailingDate ?? fallbackDate
            let key = "\(date.timeIntervalSince1970)\n\(section ?? "")\n\(text)"
            let occurrence = occurrences[key, default: 0]
            occurrences[key] = occurrence + 1
            let deletionBlock: String
            if let headingIndex, let last = sourceIndices.last, last >= headingIndex {
                deletionBlock = lines[headingIndex...last].joined(separator: "\n")
            } else { deletionBlock = sourceBlock }
            result.append(MemoRecord(text: text, date: date, fileURL: fileURL,
                                     tags: tags, occurrence: occurrence, sourceOrder: result.count,
                                     sourceBlock: sourceBlock, sourceSnapshot: markdown, sourceDeletionBlock: deletionBlock))
        }

        for (index, line) in lines.enumerated() {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if let active = fence {
                block.append(line)
                blockIndices.append(index)
                var canClose = true
                if active.storageWrapper {
                    if headingDate == nil {
                        canClose = block.dropLast().last.flatMap(timestamp) != nil
                    } else {
                        let next = lines.dropFirst(index + 1).first(where: { !$0.trimmingCharacters(in: .whitespaces).isEmpty })
                        canClose = next == nil || (next!.hasPrefix("## ") && timestamp(String(next!.dropFirst(3))) != nil)
                    }
                }
                if canClose, trimmed.allSatisfy({ $0 == active.character }), trimmed.count >= active.length {
                    fence = nil
                    if (isDaily || timestampedOnly), headingDate == nil, trim(Array(block.dropLast())).last.flatMap(timestamp) != nil { emit(); headingIndex = nil }
                }
                continue
            }
            if trimmed.hasPrefix("```") || trimmed.hasPrefix("~~~") {
                let character = trimmed.first!
                let wrapper = trimmed == "```" && trim(block).isEmpty && isStorageWrapper(after: index, lines: lines, kind: kind, headingDate: headingDate)
                fence = (character, trimmed.prefix(while: { $0 == character }).count, wrapper)
                if wrapper { blockStorageWrapper = true }
                block.append(line)
                blockIndices.append(index)
                continue
            }
            if (!isDaily || timestampedOnly), line.hasPrefix("## "), let date = timestamp(String(line.dropFirst(3))) {
                emit()
                headingDate = date
                headingIndex = index
                continue
            }
            if line.hasPrefix("# "), trim(block).isEmpty, headingDate == nil {
                let title = String(line.dropFirst(2)).trimmingCharacters(in: .whitespaces)
                let followedByBlank = index + 1 < lines.count && lines[index + 1].trimmingCharacters(in: .whitespaces).isEmpty
                // Old category headers are identified from the file, never user settings.
                // Keep an adjacent body heading as part of its record.
                if sectionTitles.contains(title) || followedByBlank {
                    if isDaily { section = title }
                    continue
                }
            }
            block.append(line)
            blockIndices.append(index)
            if (isDaily || timestampedOnly), headingDate == nil, timestamp(unquote(line)) != nil {
                let next = lines.dropFirst(index + 1).first(where: { !unquote($0).trimmingCharacters(in: .whitespaces).isEmpty }).map(unquote) ?? ""
                if next != "---" { emit(); headingDate = nil; headingIndex = nil }
            }
        }
        emit()
        let remaining = frontmatter + lines.enumerated().compactMap { consumed.contains($0.offset) ? nil : $0.element }
        return MarkdownMemoProjection(records: result, documentBody: remaining.joined(separator: "\n"))
    }

    private func trim(_ lines: [String]) -> [String] {
        Array(lines.drop(while: { $0.trimmingCharacters(in: .whitespaces).isEmpty })
            .reversed().drop(while: { $0.trimmingCharacters(in: .whitespaces).isEmpty }).reversed())
    }

    private func isStorageWrapper(after index: Int, lines: [String], kind: MemoFileKind, headingDate: Date?) -> Bool {
        if headingDate != nil {
            let body = lines.dropFirst(index + 1).prefix(while: { !$0.hasPrefix("## ") || timestamp(String($0.dropFirst(3))) == nil })
            return body.last(where: { !$0.trimmingCharacters(in: .whitespaces).isEmpty }) == "```"
        }
        for candidate in (index + 1)..<lines.count where timestamp(lines[candidate]) != nil {
            let next = lines.dropFirst(candidate + 1).first(where: { !$0.trimmingCharacters(in: .whitespaces).isEmpty })
            if next == "---" { continue }
            return next == "```"
        }
        return false
    }

    private func unquote(_ line: String) -> String {
        guard line.hasPrefix(">") else { return line }
        let value = String(line.dropFirst())
        return value.hasPrefix(" ") ? String(value.dropFirst()) : value
    }

    private func timestamp(_ value: String) -> Date? {
        guard value.range(of: #"^\d{4}-\d{2}-\d{2} \d{2}:\d{2}$"#, options: .regularExpression) != nil else { return nil }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd HH:mm"
        formatter.isLenient = false
        return formatter.date(from: value)
    }
}
