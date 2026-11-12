import Foundation

struct MemoLibraryConfiguration: Equatable {
    let rootDirectory: URL
    var dailyDirectory: URL { rootDirectory.appendingPathComponent("Daily", isDirectory: true) }

    init(settings: AppSettings) {
        rootDirectory = URL(fileURLWithPath: settings.vaultPath, isDirectory: true)
    }

    init(rootDirectory: URL) { self.rootDirectory = rootDirectory }
}

struct MemoLibrarySnapshot {
    var records: [MemoRecord] = []
    var warnings: [String] = []
    var folders: [LibraryFolder] = []
    var documents: [URL] = []
    var documentSearchIndex: [URL: String] = [:]

}

/// Confined to the store's serial queue. File metadata avoids re-parsing unchanged notes.
final class MemoLibraryScanner {
    private struct CachedFile {
        let modified: Date
        let size: Int
        let kind: MemoFileKind
        let records: [MemoRecord]
        let searchText: String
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
        // Every source belongs to the selected library.
        func allowed(_ url: URL) -> Bool {
            url.isInside(configuration.rootDirectory)
        }
        if allowed(configuration.dailyDirectory), fileManager.fileExists(atPath: configuration.dailyDirectory.path) {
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
        var documentSources = Set<URL>()
        do {
            let root = configuration.rootDirectory
            let catalog = LibraryWorkspace.folders(at: root, excluding: configuration.dailyDirectory)
            snapshot.folders = catalog.folders
            snapshot.documents = catalog.files
            func add(_ folder: LibraryFolder) {
                for file in folder.files { documentSources.insert(file.standardizedFileURL.resolvingSymlinksInPath()) }
                folder.children.forEach(add)
            }
            catalog.folders.forEach(add)
            catalog.files.forEach { documentSources.insert($0.standardizedFileURL.resolvingSymlinksInPath()) }
            for url in documentSources where sources[url] == nil { sources[url] = .document(url.deletingPathExtension().lastPathComponent) }
        }
        for (url, kind) in sources {
            guard allowed(url) else { continue }
            do {
                let attributes = try fileManager.attributesOfItem(atPath: url.path)
                let modified = attributes[.modificationDate] as? Date ?? .distantPast
                let size = (attributes[.size] as? NSNumber)?.intValue ?? 0
                if let cached = cache[url], cached.modified == modified, cached.size == size, cached.kind == kind {
                    snapshot.records += cached.records
                    if documentSources.contains(url) { snapshot.documentSearchIndex[url] = cached.searchText }
                } else {
                    let markdown = try String(contentsOf: url, encoding: .utf8)
                    let searchText = documentSources.contains(url) ? MemoRecord.normalized(url.lastPathComponent + "\n" + markdown) : ""
                    if documentSources.contains(url) { snapshot.documentSearchIndex[url] = searchText }
                    let date = modified
                    // A file contributes only explicit timestamped captures, never a synthetic date for prose.
                    // The same parser accepts legacy daily footers and explicit record headings in any file.
                    let records = MarkdownMemoReader().projection(in: markdown, fileURL: url, kind: kind,
                        fallbackDate: date).records
                    cache[url] = CachedFile(modified: modified, size: size, kind: kind, records: records, searchText: searchText)
                    snapshot.records += records
                }
            } catch {
                snapshot.warnings.append("无法读取 \(url.lastPathComponent)")
                cache[url] = nil
            }
        }
        cache = cache.filter { sources[$0.key] != nil }
        snapshot.records.sort {
            if $0.date != $1.date { return $0.date > $1.date }
            if $0.fileURL == $1.fileURL { return $0.sourceOrder > $1.sourceOrder }
            return $0.id < $1.id
        }
        return snapshot
    }

}
