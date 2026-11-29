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

/// Appends timestamped Markdown entries to today's Obsidian-compatible daily note file.
final class DailyNoteWriter {
    private let settings: DailyNoteSettingsProviding
    private let fileManager: FileManager

    init(settings: DailyNoteSettingsProviding, fileManager: FileManager = .default) {
        self.settings = settings
        self.fileManager = fileManager
    }

    func saveCapture(text: String, now: Date = Date()) throws {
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
                let updated = try Self.appendingRecord(trimmed, to: expected, now: now)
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

    static func appendingRecord(_ text: String, to expected: String, now: Date) throws -> String {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)

        // An open Markdown fence would swallow the appended entry. Never modify user source implicitly.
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
        guard fence == nil else {
            throw DailyNoteWriterError.unclosedCodeFence
        }

        let newline = expected.contains("\r\n") ? "\r\n" : "\n"
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "HH:mm"
        let timestampHeader = "- `\(formatter.string(from: now))`"

        let normalizedBody = trimmed
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
        let lines = normalizedBody.components(separatedBy: "\n")

        var formattedLines: [String] = []
        if let firstLine = lines.first {
            if startsWithMarkdownBlock(firstLine) {
                formattedLines.append(timestampHeader)
                for line in lines {
                    formattedLines.append(line.isEmpty ? "" : "  " + line)
                }
            } else {
                formattedLines.append("\(timestampHeader) \(firstLine)")
                for line in lines.dropFirst() {
                    formattedLines.append(line.isEmpty ? "" : "  " + line)
                }
            }
        }
        let formattedEntry = formattedLines.joined(separator: newline) + newline

        let separator: String
        if expected.isEmpty {
            separator = ""
        } else if expected.hasSuffix(newline + newline) {
            separator = ""
        } else if endsWithBulletListItem(expected) {
            separator = expected.hasSuffix(newline) ? "" : newline
        } else {
            separator = expected.hasSuffix(newline) ? newline : newline + newline
        }

        return expected + separator + formattedEntry
    }

    private static func startsWithMarkdownBlock(_ line: String) -> Bool {
        let trimmed = line.trimmingCharacters(in: .whitespaces)
        if trimmed.hasPrefix("```") || trimmed.hasPrefix("~~~") {
            return true
        }
        let blockPrefixes = ["# ", "## ", "### ", "#### ", "##### ", "###### ", "> ", "- ", "* ", "+ "]
        if blockPrefixes.contains(where: { trimmed.hasPrefix($0) }) || trimmed == ">" {
            return true
        }
        return trimmed.range(of: #"^\d+[.)] "#, options: .regularExpression) != nil
    }

    private static func endsWithBulletListItem(_ content: String) -> Bool {
        let normalized = content
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
        let lines = normalized.components(separatedBy: "\n")
        var index = lines.count - 1
        while index >= 0 && lines[index].trimmingCharacters(in: .whitespaces).isEmpty {
            index -= 1
        }
        guard index >= 0 else { return false }

        while index >= 0 {
            let line = lines[index]
            if line.hasPrefix("  ") || line.hasPrefix("\t") {
                index -= 1
                continue
            }
            if line.trimmingCharacters(in: .whitespaces).isEmpty {
                index -= 1
                continue
            }
            return line.hasPrefix("- ")
        }
        return false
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
