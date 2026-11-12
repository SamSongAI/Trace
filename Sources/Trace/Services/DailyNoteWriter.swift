import Foundation

protocol DailyNoteSettingsProviding {
    var vaultPath: String { get }
}

enum DailyNoteWriterError: LocalizedError, Equatable {
    case invalidVaultPath
    case invalidTargetFolderPath
    var errorDescription: String? {
        switch self {
        case .invalidVaultPath: return L10n.vaultNotConfigured
        case .invalidTargetFolderPath: return L10n.invalidTargetFolder
        }
    }
}

/// The inbox has one destination and the same record format as project documents.
final class DailyNoteWriter {
    private let settings: DailyNoteSettingsProviding
    private let fileManager: FileManager
    init(settings: DailyNoteSettingsProviding, fileManager: FileManager = .default) {
        self.settings = settings
        self.fileManager = fileManager
    }

    func saveCapture(text: String, now: Date = Date()) throws {
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        let target = try dailyNoteFileURL(for: now)
        try fileManager.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
        let exists = fileManager.fileExists(atPath: target.path)
        let previous = exists ? try String(contentsOf: target, encoding: .utf8) : ""
        try LibraryFileEditor.appendRecord(text, at: target, expected: previous, expectedExists: exists, now: now)
    }

    func dailyNoteFileURL(for date: Date = Date()) throws -> URL {
        let path = settings.vaultPath.trimmingCharacters(in: .whitespacesAndNewlines)
        var directory: ObjCBool = false
        guard !path.isEmpty, fileManager.fileExists(atPath: path, isDirectory: &directory),
              directory.boolValue, fileManager.isWritableFile(atPath: path) else {
            throw DailyNoteWriterError.invalidVaultPath
        }
        let root = URL(fileURLWithPath: path, isDirectory: true)
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd"
        let target = root.appendingPathComponent("Daily", isDirectory: true)
            .appendingPathComponent(formatter.string(from: date) + ".md")
        guard target.isWritableTargetInside(root) else { throw DailyNoteWriterError.invalidTargetFolderPath }
        return target
    }
}

// Resolving a nonexistent leaf alone can leave an existing symlink ancestor unresolved.
extension URL {
    func isWritableTargetInside(_ root: URL) -> Bool {
        var ancestor = standardizedFileURL
        while !FileManager.default.fileExists(atPath: ancestor.path) {
            let parent = ancestor.deletingLastPathComponent()
            guard parent.path != ancestor.path else { return false }
            ancestor = parent
        }
        return ancestor.isInside(root) && standardizedFileURL.path.hasPrefix(root.standardizedFileURL.path + "/")
    }
}
