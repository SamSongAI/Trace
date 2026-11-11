import Foundation

enum LibraryEditError: LocalizedError {
    case changed, unsupported, empty, unclosedFence, sourceDraftPending
    var errorDescription: String? {
        switch self {
        case .changed: return "源文件已被修改。草稿已保留，请重新打开原文后合并修改。"
        case .unsupported: return "无法可靠定位这条记录，请打开原文编辑。"
        case .empty: return "记录不能为空。"
        case .sourceDraftPending: return "源码有未保存的修改。请先保存或处理源码草稿，再添加记录；输入已保留。"
        case .unclosedFence: return "文档末尾的代码块尚未关闭。请先在源码中补全，记录草稿已保留。"
        }
    }
}

enum LibraryFileEditor {
    static func saveDocument(_ text: String, at url: URL, expected: String, expectedExists: Bool = true) throws {
        let coordinator = NSFileCoordinator(filePresenter: nil)
        var coordinationError: NSError?
        var failure: Error?
        coordinator.coordinate(writingItemAt: url, options: .forMerging, error: &coordinationError) { target in
            do {
                let exists = FileManager.default.fileExists(atPath: target.path)
                guard exists == expectedExists else { throw LibraryEditError.changed }
                if exists, try String(contentsOf: target, encoding: .utf8) != expected { throw LibraryEditError.changed }
                try text.write(to: target, atomically: true, encoding: .utf8)
            } catch { failure = error }
        }
        if let error = failure ?? coordinationError { throw error }
    }

    /// Append a timestamped record without normalizing or moving any existing document bytes.
    @discardableResult
    static func appendRecord(_ text: String, at url: URL, expected: String, expectedExists: Bool, now: Date) throws -> String {
        let updated = try appendingRecord(text, to: expected, now: now)
        try saveDocument(updated, at: url, expected: expected, expectedExists: expectedExists)
        return updated
    }

    static func appendingRecord(_ text: String, to expected: String, now: Date) throws -> String {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { throw LibraryEditError.empty }
        // An open Markdown fence would swallow the appended heading. Never repair user source implicitly.
        var fence: (Character, Int)?
        for line in expected.components(separatedBy: .newlines) {
            let value = line.trimmingCharacters(in: .whitespaces)
            if let active = fence {
                if value.count >= active.1, value.allSatisfy({ $0 == active.0 }) { fence = nil }
            } else if value.hasPrefix("```") || value.hasPrefix("~~~"), let first = value.first {
                fence = (first, value.prefix(while: { $0 == first }).count)
            }
        }
        guard fence == nil else { throw LibraryEditError.unclosedFence }
        let newline = expected.contains("\r\n") ? "\r\n" : "\n"
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd HH:mm"
        let separator = expected.isEmpty ? "" : (expected.hasSuffix(newline + newline) ? "" : expected.hasSuffix(newline) ? newline : newline + newline)
        let body = text.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\n", with: newline)
        let updated = expected + separator + "## " + formatter.string(from: now) + newline + newline + body + newline
        return updated
    }

    static func replace(_ record: MemoRecord, with text: String) throws {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { throw LibraryEditError.empty }
        guard let snapshot = record.sourceSnapshot, let block = record.sourceBlock, !block.isEmpty else { throw LibraryEditError.unsupported }
        var updated = snapshot.replacingOccurrences(of: "\r\n", with: "\n")
        let matches = updated.ranges(of: block)
        // Ambiguous legacy blocks must be edited in the document, never guessed.
        guard matches.count == 1, let range = matches.first else { throw LibraryEditError.unsupported }
        let body: String
        if block.components(separatedBy: "\n").allSatisfy({ $0.isEmpty || $0.hasPrefix(">") }) {
            func quoted(_ value: String) -> String { value.components(separatedBy: "\n").map { $0.isEmpty ? ">" : "> " + $0 }.joined(separator: "\n") }
            let original = quoted(record.text)
            guard let bodyRange = block.range(of: original) else { throw LibraryEditError.unsupported }
            body = block.replacingCharacters(in: bodyRange, with: quoted(text))
        } else {
            guard let bodyRange = block.range(of: record.text) else { throw LibraryEditError.unsupported }
            body = block.replacingCharacters(in: bodyRange, with: text)
        }
        updated.replaceSubrange(range, with: body)
        if snapshot.contains("\r\n") { updated = updated.replacingOccurrences(of: "\n", with: "\r\n") }
        try saveDocument(updated, at: record.fileURL, expected: snapshot)
    }
}

private extension String {
    func ranges(of needle: String) -> [Range<String.Index>] {
        var result: [Range<String.Index>] = []
        var start = startIndex
        while start < endIndex, let range = range(of: needle, range: start..<endIndex) {
            result.append(range)
            start = range.upperBound
        }
        return result
    }
}
