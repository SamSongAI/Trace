import Foundation

protocol DailyNoteSettingsProviding {
    var vaultPath: String { get }
    var dailyFolderName: String { get }
    var dailyFileDateFormat: DailyFileDateFormat { get }
}

enum DailyNoteWriterError: LocalizedError, Equatable {
    case invalidVaultPath
    case invalidTargetFolderPath
    case unclosedCodeFence

    var errorDescription: String? {
        switch self {
        case .invalidVaultPath: return L10n.vaultNotConfigured
        case .invalidTargetFolderPath: return L10n.invalidTargetFolder
        case .unclosedCodeFence: return "文档末尾的代码块尚未关闭，请先在 Markdown 文件中补全后再保存。"
        }
    }
}

/// Prepends timestamped Markdown entries (newest first) to today's Obsidian-compatible daily note file.
final class DailyNoteWriter {
    private let settings: DailyNoteSettingsProviding
    private let fileManager: FileManager

    init(settings: DailyNoteSettingsProviding, fileManager: FileManager = .default) {
        self.settings = settings
        self.fileManager = fileManager
    }

    func saveCapture(text: String, to section: NoteSection? = nil, now: Date = Date()) throws {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }

        let target = try dailyNoteFileURL(for: now)
        try fileManager.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true)

        let coordinator = NSFileCoordinator(filePresenter: nil)
        var coordinationError: NSError?
        var failure: Error?
        coordinator.coordinate(writingItemAt: target, options: .forMerging, error: &coordinationError) { coordinatedURL in
            do {
                let exists = fileManager.fileExists(atPath: coordinatedURL.path)
                let expected = exists ? try String(contentsOf: coordinatedURL, encoding: .utf8) : ""
                let updated = try Self.insertingRecord(trimmed, to: expected, section: section, now: now)
                try updated.write(to: coordinatedURL, atomically: true, encoding: .utf8)
            } catch {
                failure = error
            }
        }
        if let error = failure ?? coordinationError {
            throw error
        }
    }

    func dailyNoteFileURL(for date: Date = Date()) throws -> URL {
        let path = settings.vaultPath.trimmingCharacters(in: .whitespacesAndNewlines)
        var directory: ObjCBool = false
        guard !path.isEmpty,
              fileManager.fileExists(atPath: path, isDirectory: &directory),
              directory.boolValue,
              fileManager.isWritableFile(atPath: path) else {
            throw DailyNoteWriterError.invalidVaultPath
        }

        let trimmedFolder = settings.dailyFolderName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard Self.isSafeRelativeFolderPath(trimmedFolder) else {
            throw DailyNoteWriterError.invalidTargetFolderPath
        }

        let root = URL(fileURLWithPath: path, isDirectory: true)
        let baseDirectory = trimmedFolder.isEmpty
            ? root
            : root.appendingPathComponent(trimmedFolder, isDirectory: true)
        let target = baseDirectory.appendingPathComponent(
            settings.dailyFileDateFormat.formattedFileName(for: date),
            isDirectory: false
        )

        guard target.isWritableTargetInside(root) else {
            throw DailyNoteWriterError.invalidTargetFolderPath
        }
        return target
    }

    static func isSafeRelativeFolderPath(_ rawPath: String) -> Bool {
        let trimmed = rawPath.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty { return true }
        if trimmed.hasPrefix("/") || trimmed.hasPrefix("~") || trimmed.contains("\\") {
            return false
        }
        return !trimmed.split(separator: "/").contains("..")
    }

    static func insertingRecord(
        _ text: String,
        to expected: String,
        section: NoteSection? = nil,
        now: Date
    ) throws -> String {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let newline = expected.contains("\r\n") ? "\r\n" : "\n"
        let formattedBody = formatEntryLines(trimmed, now: now, newline: newline)
        let lines = scanLineSpans(in: expected)

        guard let section else {
            guard !hasUnclosedCodeFence(in: expected) else {
                throw DailyNoteWriterError.unclosedCodeFence
            }

            var updated = expected
            if let frontmatterEnd = frontmatterClosingLineIndex(in: lines) {
                let firstContentIndex = ((frontmatterEnd + 1)..<lines.count).first { index in
                    !lines[index].text.trimmingCharacters(in: .whitespaces).isEmpty
                }
                if let firstContentIndex {
                    prependEntry(
                        formattedBody,
                        before: firstContentIndex,
                        lines: lines,
                        insertionStart: lines[frontmatterEnd].contentEnd,
                        lead: newline + newline,
                        newline: newline,
                        in: &updated
                    )
                } else {
                    updated.replaceSubrange(
                        lines[frontmatterEnd].contentEnd..<expected.endIndex,
                        with: newline + newline + formattedBody + newline
                    )
                }
                return updated
            }

            if let firstContentIndex = lines.indices.first(where: { index in
                !lines[index].text.trimmingCharacters(in: .whitespaces).isEmpty
            }) {
                prependEntry(
                    formattedBody,
                    before: firstContentIndex,
                    lines: lines,
                    insertionStart: expected.startIndex,
                    lead: "",
                    newline: newline,
                    in: &updated
                )
                return updated
            }

            return formattedBody + newline
        }

        let targetHeader = section.header
        var fence: (Character, Int)?
        var headerIndex: Int?

        for (index, span) in lines.enumerated() {
            let trimmedLine = span.text.trimmingCharacters(in: .whitespaces)
            if let active = fence {
                if trimmedLine.count >= active.1, trimmedLine.allSatisfy({ $0 == active.0 }) {
                    fence = nil
                }
                continue
            }
            if trimmedLine.hasPrefix("```") || trimmedLine.hasPrefix("~~~"), let first = trimmedLine.first {
                fence = (first, trimmedLine.prefix(while: { $0 == first }).count)
                continue
            }
            if trimmedLine == targetHeader {
                headerIndex = index
                break
            }
        }

        guard let headerLineIndex = headerIndex else {
            guard fence == nil else {
                throw DailyNoteWriterError.unclosedCodeFence
            }
            let separator = blankLinePrefix(for: expected, newline: newline)
            return expected + separator + targetHeader + newline + newline + formattedBody + newline
        }

        var nextHeadingIndex = lines.count
        fence = nil
        for index in (headerLineIndex + 1)..<lines.count {
            let trimmedLine = lines[index].text.trimmingCharacters(in: .whitespaces)
            if let active = fence {
                if trimmedLine.count >= active.1, trimmedLine.allSatisfy({ $0 == active.0 }) {
                    fence = nil
                }
                continue
            }
            if trimmedLine.hasPrefix("```") || trimmedLine.hasPrefix("~~~"), let first = trimmedLine.first {
                fence = (first, trimmedLine.prefix(while: { $0 == first }).count)
                continue
            }
            if trimmedLine.hasPrefix("# ") || trimmedLine.hasPrefix("## ") {
                nextHeadingIndex = index
                break
            }
        }

        guard fence == nil else {
            throw DailyNoteWriterError.unclosedCodeFence
        }

        let firstContentIndex = ((headerLineIndex + 1)..<nextHeadingIndex).first { index in
            !lines[index].text.trimmingCharacters(in: .whitespaces).isEmpty
        }

        var updated = expected
        if let firstContentIndex {
            prependEntry(
                formattedBody,
                before: firstContentIndex,
                lines: lines,
                insertionStart: lines[headerLineIndex].contentEnd,
                lead: newline + newline,
                newline: newline,
                in: &updated
            )
        } else {
            let spanStart = lines[headerLineIndex].contentEnd
            let spanEnd = nextHeadingIndex < lines.count ? lines[nextHeadingIndex].start : expected.endIndex
            let trailing = nextHeadingIndex < lines.count ? newline : ""
            updated.replaceSubrange(spanStart..<spanEnd, with: newline + newline + formattedBody + newline + trailing)
        }

        return updated
    }

    private struct LineSpan {
        let start: String.Index
        let contentEnd: String.Index
        let text: String
    }

    private static func scanLineSpans(in content: String) -> [LineSpan] {
        var spans: [LineSpan] = []
        var idx = content.startIndex

        while idx < content.endIndex {
            let lineStart = idx
            while idx < content.endIndex && !isLineBreak(content[idx]) {
                idx = content.index(after: idx)
            }
            let contentEnd = idx
            spans.append(LineSpan(
                start: lineStart,
                contentEnd: contentEnd,
                text: String(content[lineStart..<contentEnd])
            ))
            if idx < content.endIndex {
                idx = content.index(after: idx)
            }
        }
        return spans
    }

    private static func isLineBreak(_ ch: Character) -> Bool {
        ch == "\n" || ch == "\r" || ch == "\r\n"
    }

    private static func blankLinePrefix(for content: String, newline: String) -> String {
        if content.isEmpty || content.hasSuffix(newline + newline) {
            return ""
        }
        return content.hasSuffix(newline) ? newline : newline + newline
    }

    private static func prependEntry(
        _ formattedBody: String,
        before firstContentIndex: Int,
        lines: [LineSpan],
        insertionStart: String.Index,
        lead: String,
        newline: String,
        in updated: inout String
    ) {
        let startsWithDivider = lines[firstContentIndex].text.trimmingCharacters(in: .whitespaces) == "---"
        let tail = startsWithDivider
            ? (newline + newline)
            : (newline + newline + "---" + newline + newline)
        updated.replaceSubrange(insertionStart..<lines[firstContentIndex].start, with: lead + formattedBody + tail)
    }

    private static func frontmatterClosingLineIndex(in lines: [LineSpan]) -> Int? {
        guard lines.count >= 3,
              lines[0].text.trimmingCharacters(in: .whitespaces) == "---",
              !lines[1].text.trimmingCharacters(in: .whitespaces).isEmpty else {
            return nil
        }

        var hasKeyValue = false
        for index in 1..<lines.count {
            let trimmed = lines[index].text.trimmingCharacters(in: .whitespaces)
            if trimmed == "---" || trimmed == "..." {
                return hasKeyValue ? index : nil
            }
            if trimmed.hasPrefix("`") || trimmed.hasPrefix("## ") {
                return nil
            }
            if trimmed.contains(":") {
                hasKeyValue = true
            }
        }
        return nil
    }

    private static func hasUnclosedCodeFence(in expected: String) -> Bool {
        var fence: (Character, Int)?
        for line in expected.components(separatedBy: .newlines) {
            let value = line.trimmingCharacters(in: .whitespaces)
            if let active = fence {
                if value.count >= active.1, value.allSatisfy({ $0 == active.0 }) {
                    fence = nil
                }
            } else if value.hasPrefix("```") || value.hasPrefix("~~~"), let first = value.first {
                fence = (first, value.prefix(while: { $0 == first }).count)
            }
        }
        return fence != nil
    }

    private static func formatEntryLines(_ trimmed: String, now: Date, newline: String) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd HH:mm"
        let timestampLine = "`\(formatter.string(from: now))`"

        let normalizedBody = trimmed
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
        let body = normalizedBody.replacingOccurrences(of: "\n", with: newline)

        return timestampLine + newline + newline + body
    }
}

extension URL {
    func isInside(_ directory: URL) -> Bool {
        let root = directory.standardizedFileURL.resolvingSymlinksInPath().path
        let candidate = standardizedFileURL.resolvingSymlinksInPath().path
        return candidate == root || candidate.hasPrefix(root + "/")
    }

    // Resolving a nonexistent leaf alone can leave an existing symlink ancestor unresolved.
    func isWritableTargetInside(_ root: URL) -> Bool {
        let rootPath = root.standardizedFileURL.path
        let resolvedRootPath = root.standardizedFileURL.resolvingSymlinksInPath().path
        let candidatePath = standardizedFileURL.path
        guard candidatePath.hasPrefix(rootPath + "/") || candidatePath.hasPrefix(resolvedRootPath + "/") else {
            return false
        }

        var ancestor = standardizedFileURL
        while !FileManager.default.fileExists(atPath: ancestor.path) {
            let parent = ancestor.deletingLastPathComponent()
            guard parent.path != ancestor.path else { return false }
            ancestor = parent
        }
        return ancestor.isInside(root)
    }
}
