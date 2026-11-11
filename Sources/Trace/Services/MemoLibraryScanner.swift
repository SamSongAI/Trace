import Foundation

struct MemoLibraryConfiguration: Equatable {
    struct ThreadSource: Equatable {
        let url: URL
        let name: String
    }
    let dailyDirectory: URL
    let dateFormat: String
    let threads: [ThreadSource]
    let sectionTitles: Set<String>
    let rootDirectory: URL?

    init(settings: AppSettings) {
        let root = URL(fileURLWithPath: settings.vaultPath, isDirectory: true)
        rootDirectory = root
        let folder = settings.dailyFolderName.trimmingCharacters(in: .whitespacesAndNewlines)
        dailyDirectory = root.appendingPathComponent(folder.isEmpty ? "Daily" : folder, isDirectory: true)
        dateFormat = settings.dailyFileDateFormat
        sectionTitles = Set(settings.sectionTitles + NoteSection.defaultTitles + NoteSection.legacyDefaultTitles)
        let writer = ThreadWriter(settings: settings)
        threads = settings.threadConfigs.compactMap { thread in
            guard let url = try? writer.threadFileURL(for: thread) else { return nil }
            return ThreadSource(url: url, name: thread.name)
        }
    }

    init(dailyDirectory: URL, dateFormat: String = "yyyy-MM-dd", threads: [ThreadSource] = [],
         sectionTitles: Set<String> = Set(NoteSection.defaultTitles + NoteSection.legacyDefaultTitles)) {
        self.dailyDirectory = dailyDirectory
        self.dateFormat = dateFormat
        self.threads = threads
        self.sectionTitles = sectionTitles
        rootDirectory = nil
    }
}

struct MemoLibrarySnapshot {
    var records: [MemoRecord] = []
    var fileCount = 0
    var warnings: [String] = []
    var folders: [LibraryFolder] = []
    var documents: [URL] = []
    var documentSearchIndex: [URL: String] = [:]

    var tagCounts: [String: Int] {
        var counts: [String: Int] = [:]
        for record in records {
            var paths = Set<String>()
            for tag in record.tags {
                let parts = tag.components(separatedBy: "/")
                for length in 1...parts.count { paths.insert(parts.prefix(length).joined(separator: "/")) }
            }
            for path in paths { counts[path, default: 0] += 1 }
        }
        return counts
    }
}

/// Confined to the store's serial queue. File metadata avoids re-parsing unchanged notes.
final class MemoLibraryScanner {
    private struct CachedFile {
        let modified: Date
        let size: Int
        let kind: MemoFileKind
        let records: [MemoRecord]
        let markdown: String
    }
    private var cache: [URL: CachedFile] = [:]
    private var previousConfiguration: MemoLibraryConfiguration?
    private let fileManager: FileManager

    init(fileManager: FileManager = .default) { self.fileManager = fileManager }

    func scan(_ configuration: MemoLibraryConfiguration) -> MemoLibrarySnapshot {
        if configuration != previousConfiguration { cache.removeAll(); previousConfiguration = configuration }
        var snapshot = MemoLibrarySnapshot()
        var sources: [URL: MemoFileKind] = [:]
        var enumerationFailed = false
        if fileManager.fileExists(atPath: configuration.dailyDirectory.path) {
            let enumerator = fileManager.enumerator(at: configuration.dailyDirectory,
                includingPropertiesForKeys: [.isRegularFileKey, .isSymbolicLinkKey],
                options: [.skipsHiddenFiles, .skipsPackageDescendants], errorHandler: { _, _ in
                    enumerationFailed = true
                    return true
                })
            while let url = enumerator?.nextObject() as? URL {
                guard let values = try? url.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey]) else { continue }
                if values.isSymbolicLink == true { enumerator?.skipDescendants(); continue }
                if values.isRegularFile == true, url.pathExtension.lowercased() == "md" {
                    sources[url.standardizedFileURL.resolvingSymlinksInPath()] = .daily
                }
            }
        }
        if enumerationFailed { snapshot.warnings.append("部分每日笔记无法读取，请检查文件访问权限。") }
        for thread in configuration.threads where fileManager.fileExists(atPath: thread.url.path) {
            sources[thread.url.standardizedFileURL.resolvingSymlinksInPath()] = .thread(thread.name)
        }
        var documentSources = Set<URL>()
        if let root = configuration.rootDirectory {
            let catalog = LibraryWorkspace.folders(at: root, excluding: configuration.dailyDirectory)
            snapshot.folders = catalog.folders
            snapshot.documents = catalog.files
            func add(_ folder: LibraryFolder) {
                for file in folder.files { documentSources.insert(file.standardizedFileURL.resolvingSymlinksInPath()) }
                folder.children.forEach(add)
            }
            catalog.folders.forEach(add)
            catalog.files.forEach { documentSources.insert($0.standardizedFileURL.resolvingSymlinksInPath()) }
            for url in documentSources where sources[url] == nil { sources[url] = .thread(url.deletingPathExtension().lastPathComponent) }
        }
        for (url, kind) in sources {
            do {
                let attributes = try fileManager.attributesOfItem(atPath: url.path)
                let modified = attributes[.modificationDate] as? Date ?? .distantPast
                let size = (attributes[.size] as? NSNumber)?.intValue ?? 0
                if let cached = cache[url], cached.modified == modified, cached.size == size, cached.kind == kind {
                    snapshot.records += cached.records
                    if documentSources.contains(url) { snapshot.documentSearchIndex[url] = MemoRecord.normalized(url.lastPathComponent + "\n" + cached.markdown) }
                } else {
                    let markdown = try String(contentsOf: url, encoding: .utf8)
                    if documentSources.contains(url) { snapshot.documentSearchIndex[url] = MemoRecord.normalized(url.lastPathComponent + "\n" + markdown) }
                    // Ordinary documents remain documents, not synthetic captures.
                    if documentSources.contains(url),
                       !configuration.threads.contains(where: { $0.url.standardizedFileURL.resolvingSymlinksInPath() == url }),
                       markdown.range(of: #"(?m)^## \d{4}-\d{2}-\d{2} \d{2}:\d{2}\s*$"#, options: .regularExpression) == nil {
                        cache[url] = CachedFile(modified: modified, size: size, kind: kind, records: [], markdown: markdown)
                        snapshot.fileCount += 1
                        continue
                    }
                    let date = fallbackDate(for: url, configuration: configuration) ?? modified
                    let records = MarkdownMemoReader().records(in: markdown, fileURL: url, kind: kind, fallbackDate: date, sectionTitles: configuration.sectionTitles)
                    cache[url] = CachedFile(modified: modified, size: size, kind: kind, records: records, markdown: markdown)
                    snapshot.records += records
                }
                snapshot.fileCount += 1
            } catch {
                snapshot.warnings.append("无法读取 \(url.lastPathComponent)")
                cache[url] = nil
            }
        }
        cache = cache.filter { sources[$0.key] != nil }
        snapshot.records.sort {
            if $0.date != $1.date { return $0.date > $1.date }
            if $0.fileURL == $1.fileURL { return $0.sourceOrder < $1.sourceOrder }
            return $0.id < $1.id
        }
        return snapshot
    }

    private func fallbackDate(for url: URL, configuration: MemoLibraryConfiguration) -> Date? {
        let root = configuration.dailyDirectory.standardizedFileURL.path + "/"
        guard url.path.hasPrefix(root) else { return nil }
        let name = String(url.deletingPathExtension().path.dropFirst(root.count))
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "zh_CN")
        formatter.dateFormat = configuration.dateFormat
        formatter.isLenient = false
        return formatter.date(from: name)
    }
}
