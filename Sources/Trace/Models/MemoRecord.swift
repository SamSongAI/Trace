import CryptoKit
import Foundation

struct MemoRecord: Identifiable, Equatable {
    let id: String
    let text: String
    let date: Date
    let fileURL: URL
    let tags: [String]
    let searchText: String
    let sourceOrder: Int
    let sourceBlock: String?
    let sourceDeletionBlock: String?
    let sourceSnapshot: String?

    init(text: String, date: Date, fileURL: URL, tags: [String], occurrence: Int = 0, sourceOrder: Int = 0, sourceBlock: String? = nil, sourceSnapshot: String? = nil, sourceDeletionBlock: String? = nil) {
        self.text = text
        self.date = date
        self.fileURL = fileURL
        self.sourceOrder = sourceOrder
        self.sourceDeletionBlock = sourceDeletionBlock
        self.sourceBlock = sourceBlock
        self.sourceSnapshot = sourceSnapshot
        self.tags = Array(Set(tags)).sorted { $0.localizedStandardCompare($1) == .orderedAscending }
        let fingerprint = "\(date.timeIntervalSince1970)\n\(self.tags.joined(separator: "\n"))\n\(text)"
        let digest = SHA256.hash(data: Data(fingerprint.utf8)).map { String(format: "%02x", $0) }.joined()
        id = "\(fileURL.path)#\(digest)-\(occurrence)"
        searchText = Self.normalized(([text, fileURL.lastPathComponent] + self.tags).joined(separator: "\n"))
    }

    func matches(query: String, filter: MemoFilter) -> Bool {
        switch filter {
        case .all: break
        case .untagged: if !tags.isEmpty { return false }
        case .inbox(let directory), .project(let directory):
            if !fileURL.isInside(directory) { return false }
        case .tag(let tag):
            if !tags.contains(where: { $0 == tag || $0.hasPrefix(tag + "/") }) { return false }
        }
        return Self.normalized(query).split(whereSeparator: \.isWhitespace).allSatisfy { searchText.contains($0) }
    }

    static func normalized(_ text: String) -> String {
        text.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: Locale(identifier: "zh_CN"))
    }
}

enum MemoFilter: Hashable {
    case all
    case untagged
    case tag(String)
    case inbox(URL)
    case project(URL)

    var title: String {
        switch self {
        case .all: return "全部记录"
        case .untagged: return "无标签"
        case .tag(let tag): return tag.replacingOccurrences(of: "/", with: " / ")
        case .inbox: return "随手记"
        case .project(let directory): return directory.lastPathComponent
        }
    }

    var tag: String? {
        if case .tag(let tag) = self { return tag }
        return nil
    }
}

struct MemoTagNode: Identifiable {
    let path: String
    let count: Int
    let children: [MemoTagNode]
    var id: String { path }
    var name: String { path.components(separatedBy: "/").last ?? path }

    static func tree(counts: [String: Int], parent: String = "") -> [MemoTagNode] {
        var descendants: [String: [String]] = [:]
        for path in counts.keys where !path.isEmpty {
            let ancestor = path.components(separatedBy: "/").dropLast().joined(separator: "/")
            descendants[ancestor, default: []].append(path)
        }
        func nodes(under ancestor: String) -> [MemoTagNode] {
            (descendants[ancestor] ?? []).sorted { $0.localizedStandardCompare($1) == .orderedAscending }
                .map { path in MemoTagNode(path: path, count: counts[path] ?? 0, children: nodes(under: path)) }
        }
        return nodes(under: parent)
    }
}

enum MemoTags {
    static func extract(from text: String) -> [String] {
        var result = Set<String>()
        var fence: Character?
        for line in text.components(separatedBy: .newlines) {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.hasPrefix("```") || trimmed.hasPrefix("~~~") {
                let character = trimmed.first!
                fence = fence == character ? nil : (fence ?? character)
                continue
            }
            guard fence == nil, trimmed.range(of: #"^#{1,6}\s"#, options: .regularExpression) == nil else { continue }
            // Inline code and link destinations are content, not classification.
            let prose = line.replacingOccurrences(of: #"`[^`]*`|\]\([^)]*\)"#, with: " ", options: .regularExpression)
            let pattern = #"(?<![\p{L}\p{N}_/\\&])#([\p{L}_][\p{L}\p{N}_-]*(?:/[\p{L}\p{N}_-]+)*)"#
            guard let regex = try? NSRegularExpression(pattern: pattern) else { continue }
            for match in regex.matches(in: prose, range: NSRange(prose.startIndex..., in: prose)) {
                guard let range = Range(match.range(at: 1), in: prose) else { continue }
                let tag = String(prose[range])
                guard tag.count <= 80,
                      tag.range(of: #"^(?:[a-fA-F0-9]{3,4}|[a-fA-F0-9]{6}|[a-fA-F0-9]{8})$"#, options: .regularExpression) == nil else { continue }
                result.insert(tag)
            }
        }
        return result.sorted()
    }
}
