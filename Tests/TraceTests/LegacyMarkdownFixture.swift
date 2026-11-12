import Foundation

/// Frozen pre-workspace storage shapes, independent of the current writer.
enum LegacyMarkdownFixture: CaseIterable {
    case plain, fenced, quoted

    func daily(_ text: String, stamp: String = "2026-10-16 10:00") -> String {
        let body = text + "\n" + stamp
        switch self {
        case .plain: return body + "\n\n"
        case .fenced: return "```\n" + body + "\n```\n\n"
        case .quoted: return body.components(separatedBy: "\n").map { "> " + $0 }.joined(separator: "\n") + "\n\n"
        }
    }

    func document(_ text: String, stamp: String = "2026-10-16 10:00") -> String {
        let body: String
        switch self {
        case .plain: body = text
        case .fenced: body = "```\n" + text + "\n```"
        case .quoted: body = text.components(separatedBy: "\n").map { "> " + $0 }.joined(separator: "\n")
        }
        return "## " + stamp + "\n\n" + body + "\n\n"
    }
}
