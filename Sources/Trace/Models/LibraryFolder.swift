import Foundation

extension URL {
    func isInside(_ directory: URL) -> Bool {
        let root = directory.standardizedFileURL.resolvingSymlinksInPath().path
        let candidate = standardizedFileURL.resolvingSymlinksInPath().path
        return candidate == root || candidate.hasPrefix(root + "/")
    }
}

struct LibraryFolder: Identifiable, Equatable {
    let url: URL
    var files: [URL]
    var children: [LibraryFolder]
    var id: URL { url }
    var name: String { url.lastPathComponent }

    func containing(_ file: URL) -> LibraryFolder? {
        guard file.isInside(url) else { return nil }
        return children.compactMap { $0.containing(file) }.first ?? self
    }
}

enum LibraryWorkspace {
    static func folders(at root: URL, excluding daily: URL) -> (folders: [LibraryFolder], files: [URL]) {
        let dailyDirectory = daily.standardizedFileURL.resolvingSymlinksInPath()
        func read(_ directory: URL) -> (folders: [LibraryFolder], files: [URL]) {
            let urls = (try? FileManager.default.contentsOfDirectory(at: directory,
                includingPropertiesForKeys: [.isDirectoryKey, .isSymbolicLinkKey], options: [.skipsHiddenFiles])) ?? []
            var folders: [LibraryFolder] = []
            var files: [URL] = []
            for url in urls.sorted(by: { $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending }) {
                guard let values = try? url.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey]), values.isSymbolicLink != true else { continue }
                if values.isDirectory == true {
                    guard url.standardizedFileURL != dailyDirectory,
                          !["assets", "attachments", "附件", "node_modules"].contains(url.lastPathComponent.lowercased()) else { continue }
                    let contents = read(url)
                    folders.append(LibraryFolder(url: url.standardizedFileURL.resolvingSymlinksInPath(), files: contents.files, children: contents.folders))
                } else if url.pathExtension.lowercased() == "md" { files.append(url.standardizedFileURL.resolvingSymlinksInPath()) }
            }
            return (folders, files)
        }
        return read(root.standardizedFileURL.resolvingSymlinksInPath())
    }
}
