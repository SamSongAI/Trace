import Foundation

struct NoteSection: Identifiable, Hashable {
    static let minimumCount = 1
    static let maximumCount = 9
    static let defaultTitles = ["Note", "Memo", "Link", "Task"]

    let index: Int
    let title: String

    var id: String { "\(index)-\(title)" }

    var displayIndex: Int {
        index + 1
    }

    var header: String {
        "## \(title)"
    }

    var shortcutLabel: String {
        "⌘\(displayIndex)"
    }

    static func == (lhs: NoteSection, rhs: NoteSection) -> Bool {
        lhs.index == rhs.index
    }

    func hash(into hasher: inout Hasher) {
        hasher.combine(index)
    }

    static func defaultTitle(for index: Int, language: AppLanguage = .defaultValue) -> String {
        L10n.pick(language, zh: "分区 \(index + 1)", en: "Section \(index + 1)")
    }

    static func gridColumnCount(for count: Int) -> Int {
        switch count {
        case ...1:
            return 1
        case 2...4:
            return count
        case 5, 6, 9:
            return 3
        default:
            return 4
        }
    }
}
