import Foundation

/// A write-ahead recovery journal. Source bytes are removed only after a durable backup exists.
struct TrashedRecord: Codable, Identifiable {
    var id: String
    var path: String
    var text: String
    var date: Date
    var deletedAt: Date
    var before: String
    var after: String
    var status: String
}

enum RecordTrash {
    static func directory(_ root: URL) throws -> URL {
        let url = root.appendingPathComponent(".trace-trash", isDirectory: true)
        guard url.resolvingSymlinksInPath().isInside(root),
              (try? url.resourceValues(forKeys: [.isSymbolicLinkKey]).isSymbolicLink) != true else { throw LibraryEditError.unsupported }
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }
    static func write(_ entry: TrashedRecord, root: URL) throws {
        try JSONEncoder().encode(entry).write(to: directory(root).appendingPathComponent(entry.id + ".json"), options: .atomic)
    }
    static func entries(root: URL) throws -> [TrashedRecord] {
        let location = root.appendingPathComponent(".trace-trash", isDirectory: true)
        guard FileManager.default.fileExists(atPath: location.path) else { return [] }
        let urls = try FileManager.default.contentsOfDirectory(at: directory(root), includingPropertiesForKeys: nil)
        return try urls.filter { $0.pathExtension == "json" }.compactMap { url in
            var entry = try JSONDecoder().decode(TrashedRecord.self, from: Data(contentsOf: url))
            if entry.status == "pending" {
                let current = try? String(contentsOfFile: entry.path, encoding: .utf8)
                if current != entry.after { return nil }
                entry.status = "deleted"
                try write(entry, root: root)
            }
            return entry.status == "deleted" ? entry : nil
        }.sorted { $0.deletedAt > $1.deletedAt }
    }
    static func delete(_ record: MemoRecord, root: URL) throws -> String {
        guard record.fileURL.isInside(root), let before = record.sourceSnapshot, let source = record.sourceDeletionBlock ?? record.sourceBlock, !source.isEmpty else { throw LibraryEditError.unsupported }
        let block = before.contains("\r\n") ? source.replacingOccurrences(of: "\n", with: "\r\n") : source
        guard let range = before.range(of: block), before.range(of: block, range: range.upperBound..<before.endIndex) == nil else { throw LibraryEditError.unsupported }
        var after = before
        after.removeSubrange(range)
        var entry = TrashedRecord(id: UUID().uuidString, path: record.fileURL.standardizedFileURL.resolvingSymlinksInPath().path,
                                  text: record.text, date: record.date, deletedAt: Date(), before: before, after: after, status: "pending")
        try write(entry, root: root)
        do { try LibraryFileEditor.saveDocument(after, at: record.fileURL, expected: before) }
        catch {
            entry.status = "cancelled"
            try? write(entry, root: root)
            throw error
        }
        entry.status = "deleted"
        // Pending journals are reconciled on the next read if this final write fails.
        try? write(entry, root: root)
        return entry.id
    }
    static func restore(_ id: String, root: URL) throws {
        guard var entry = try entries(root: root).first(where: { $0.id == id }) else { return }
        let url = URL(fileURLWithPath: entry.path).standardizedFileURL.resolvingSymlinksInPath()
        guard url.isInside(root), FileManager.default.fileExists(atPath: url.deletingLastPathComponent().path) else { throw LibraryEditError.unsupported }
        let exists = FileManager.default.fileExists(atPath: url.path)
        let current = exists ? try String(contentsOf: url, encoding: .utf8) : ""
        if current == entry.before {
            // A retry after the source write succeeded must not duplicate a record.
        } else if current == entry.after {
            try LibraryFileEditor.saveDocument(entry.before, at: url, expected: current, expectedExists: exists)
        } else {
            // Keep subsequent edits and restore only the deleted content, retaining its creation date.
            let updated = try restoredText(entry, current: current)
            entry.before = updated; entry.after = current
            try write(entry, root: root)
            try LibraryFileEditor.saveDocument(updated, at: url, expected: current, expectedExists: exists)
        }
        entry.status = "restored"
        try write(entry, root: root)
    }
    private static func restoredText(_ entry: TrashedRecord, current: String) throws -> String {
        try LibraryFileEditor.appendingRecord(entry.text, to: current, now: entry.date)
    }
}
