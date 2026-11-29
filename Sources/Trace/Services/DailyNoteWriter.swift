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
    case fileChangedConcurrently

    var errorDescription: String? {
        switch self {
        case .invalidVaultPath: return L10n.vaultNotConfigured
        case .invalidTargetFolderPath: return L10n.invalidTargetFolder
        case .unclosedCodeFence: return "文档末尾的代码块尚未关闭，请先在 Markdown 文件中补全后再保存。"
        case .fileChangedConcurrently: return "源文件已被外部修改，草稿已保留，请重试保存。"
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

        let expectedExists = fileManager.fileExists(atPath: target.path)
        let expected = expectedExists ? try String(contentsOf: target, encoding: .utf8) : ""
        let updated = try Self.appendingRecord(trimmed, to: expected, now: now)

        try saveDocument(updated, at: target, expected: expected, expectedExists: expectedExists)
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

        // An open Markdown fence would swallow the appended heading. Never modify user source implicitly.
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
        formatter.dateFormat = "yyyy-MM-dd HH:mm"

        let separator = expected.isEmpty
            ? ""
            : (expected.hasSuffix(newline + newline) ? "" : expected.hasSuffix(newline) ? newline : newline + newline)
        let body = trimmed
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\n", with: newline)

        return expected + separator + "## " + formatter.string(from: now) + newline + newline + body + newline
    }

    private func saveDocument(_ text: String, at url: URL, expected: String, expectedExists: Bool) throws {
        let coordinator = NSFileCoordinator(filePresenter: nil)
        var coordinationError: NSError?
        var failure: Error?
        coordinator.coordinate(writingItemAt: url, options: .forMerging, error: &coordinationError) { target in
            do {
                let exists = fileManager.fileExists(atPath: target.path)
                guard exists == expectedExists else {
                    throw DailyNoteWriterError.fileChangedConcurrently
                }
                if exists, try String(contentsOf: target, encoding: .utf8) != expected {
                    throw DailyNoteWriterError.fileChangedConcurrently
                }
                try text.write(to: target, atomically: true, encoding: .utf8)
            } catch {
                failure = error
            }
        }
        if let error = failure ?? coordinationError {
            throw error
        }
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
