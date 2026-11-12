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
        case .inbox(let directory), .project(let directory):
            if !fileURL.isInside(directory) { return false }

        }
        return Self.normalized(query).split(whereSeparator: \.isWhitespace).allSatisfy { searchText.contains($0) }
    }

    static func normalized(_ text: String) -> String {
        text.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: Locale(identifier: "zh_CN"))
    }
}

enum MemoFilter: Hashable {
    case all
    case inbox(URL)
    case project(URL)

    var title: String {
        switch self {
        case .all: return "全部记录"
        case .inbox: return "随手记"
        case .project(let directory): return directory.lastPathComponent
        }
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
