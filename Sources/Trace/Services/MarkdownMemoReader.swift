import Foundation

enum MemoFileKind: Equatable {
    case daily
    case thread(String)
}

/// A read-only projection of Markdown. Rebuilding this projection never rewrites a note.
struct MarkdownMemoReader {
    func records(in markdown: String, fileURL: URL, kind: MemoFileKind, fallbackDate: Date) -> [MemoRecord] {
        var lines = markdown.replacingOccurrences(of: "\r\n", with: "\n").components(separatedBy: "\n")
        if lines.first == "---", let end = lines.dropFirst().firstIndex(of: "---") {
            lines.removeFirst(end + 1)
        }
        var section: String?
        if case .thread(let name) = kind { section = name }
        var block: [String] = []
        var fence: (character: Character, length: Int)?
        var headingDate: Date?
        var result: [MemoRecord] = []
        var occurrences: [String: Int] = [:]

        func emit() {
            var body = trim(block)
            block = []
            guard !body.isEmpty else { return }
            if let first = body.first, let last = body.last,
               first == "```", last == "```",
               (headingDate != nil || body.dropLast().last.flatMap(timestamp) != nil) {
                body = trim(Array(body.dropFirst().dropLast()))
            }
            if body.allSatisfy({ $0.isEmpty || $0.hasPrefix(">") }) {
                body = body.map(unquote)
                body = trim(body)
            }
            let trailingDate = body.last.flatMap(timestamp)
            if trailingDate != nil { body.removeLast(); body = trim(body) }
            let text = body.joined(separator: "\n")
            guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
            var tags = MemoTags.extract(from: text)
            if let section, !section.isEmpty { tags.append(section) }
            let date = headingDate ?? trailingDate ?? fallbackDate
            let key = "\(date.timeIntervalSince1970)\n\(section ?? "")\n\(text)"
            let occurrence = occurrences[key, default: 0]
            occurrences[key] = occurrence + 1
            result.append(MemoRecord(text: text, date: date, fileURL: fileURL,
                                     sourceName: fileURL.lastPathComponent, tags: tags, occurrence: occurrence))
        }

        for (index, line) in lines.enumerated() {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if let active = fence {
                block.append(line)
                if trimmed.allSatisfy({ $0 == active.character }), trimmed.count >= active.length {
                    fence = nil
                    if case .daily = kind, trim(Array(block.dropLast())).last.flatMap(timestamp) != nil { emit() }
                }
                continue
            }
            if trimmed.hasPrefix("```") || trimmed.hasPrefix("~~~") {
                let character = trimmed.first!
                fence = (character, trimmed.prefix(while: { $0 == character }).count)
                block.append(line)
                continue
            }
            if case .thread = kind, line.hasPrefix("## "), let date = timestamp(String(line.dropFirst(3))) {
                emit()
                headingDate = date
                continue
            }
            if line.hasPrefix("# "), trim(block).isEmpty {
                if case .daily = kind {
                    emit()
                    section = String(line.dropFirst(2)).trimmingCharacters(in: .whitespaces)
                    continue
                } else if headingDate == nil {
                    continue
                }
            }
            block.append(line)
            if case .daily = kind, timestamp(unquote(line)) != nil {
                let next = lines.dropFirst(index + 1).first(where: { !unquote($0).trimmingCharacters(in: .whitespaces).isEmpty }).map(unquote) ?? ""
                if next != "---" { emit() }
            }
        }
        emit()
        return result
    }

    private func trim(_ lines: [String]) -> [String] {
        Array(lines.drop(while: { $0.trimmingCharacters(in: .whitespaces).isEmpty })
            .reversed().drop(while: { $0.trimmingCharacters(in: .whitespaces).isEmpty }).reversed())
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
