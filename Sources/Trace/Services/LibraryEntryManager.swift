import Darwin
import Foundation

/// The three file-tree operations exposed by Trace. No deletion, traversal or implicit overwrite.
enum LibraryEntryManager {
    private static let excluded = Set(["assets", "attachments", "附件", "node_modules"])

    static func parent(_ id: String, root: URL) throws -> URL {
        guard !id.split(separator: "/").contains(where: { $0 == "." || $0 == ".." }) else { throw EntryError.invalidLocation }
        let configured = root.standardizedFileURL
        let root = configured.resolvingSymlinksInPath()
        let supplied = URL(fileURLWithPath: id).standardizedFileURL
        let url = supplied.resolvingSymlinksInPath()
        guard url.isInside(root) else { throw EntryError.invalidLocation }
        let prefix: URL
        if supplied.path == configured.path || supplied.path.hasPrefix(configured.path + "/") { prefix = configured }
        else if supplied.path == root.path || supplied.path.hasPrefix(root.path + "/") { prefix = root }
        else { throw EntryError.invalidLocation }
        let components = Array(supplied.pathComponents.dropFirst(prefix.pathComponents.count))
        guard components.allSatisfy({ !$0.hasPrefix(".") && !excluded.contains($0.lowercased()) }) else { throw EntryError.invalidLocation }
        // The configured root may have an alias; descendants may not be symlink shortcuts.
        var component = root
        for name in components {
            component.appendPathComponent(name)
            if (try component.resourceValues(forKeys: [.isSymbolicLinkKey])).isSymbolicLink == true { throw EntryError.invalidLocation }
        }
        let values = try url.resourceValues(forKeys: [.isDirectoryKey])
        guard values.isDirectory == true else { throw EntryError.invalidLocation }
        return url
    }

    static func name(_ raw: String, document: Bool) throws -> String {
        guard raw.unicodeScalars.allSatisfy({ !CharacterSet.controlCharacters.contains($0) }) else { throw EntryError.invalidName }
        var name = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty, name != ".", name != "..", !name.hasPrefix("."),
              !name.contains("/"), !name.contains("\\"), !name.contains(":"),
              name.unicodeScalars.allSatisfy({ !CharacterSet.controlCharacters.contains($0) }) else { throw EntryError.invalidName }
        if document, !name.lowercased().hasSuffix(".md") { name += ".md" }
        guard name.utf8.count <= 240, !excluded.contains(name.lowercased()) else { throw EntryError.invalidName }
        return name
    }

    static func createDocument(parentID: String, name raw: String, root: URL) throws -> URL {
        let directory = try parent(parentID, root: root)
        let url = directory.appendingPathComponent(try name(raw, document: true))
        do { try Data().write(to: url, options: .withoutOverwriting) }
        catch { if FileManager.default.fileExists(atPath: url.path) { throw EntryError.exists }; throw error }
        return url
    }

    static func createFolder(parentID: String, name raw: String, root: URL) throws -> URL {
        let directory = try parent(parentID, root: root)
        let url = directory.appendingPathComponent(try name(raw, document: false), isDirectory: true)
        guard mkdir(url.path, 0o755) == 0 else {
            if errno == EEXIST { throw EntryError.exists }
            throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
        }
        return url
    }

    struct RenamePlan {
        let old: URL
        let new: URL
        let isDirectory: Bool
        let wasVirtual: Bool
    }

    static func renamePlan(id: String, name raw: String, root configuredRoot: URL, virtualDefault: URL?) throws -> RenamePlan {
        guard !id.split(separator: "/").contains(where: { $0 == "." || $0 == ".." }) else { throw EntryError.invalidLocation }
        let root = configuredRoot.standardizedFileURL.resolvingSymlinksInPath()
        let supplied = URL(fileURLWithPath: id).standardizedFileURL
        _ = try parent(supplied.deletingLastPathComponent().path, root: configuredRoot)
        let old = supplied.resolvingSymlinksInPath()
        guard old != root, old.isInside(root), !old.lastPathComponent.hasPrefix(".") else { throw EntryError.invalidLocation }
        let directory = try parent(old.deletingLastPathComponent().path, root: root)
        if (try? supplied.resourceValues(forKeys: [.isSymbolicLinkKey]))?.isSymbolicLink == true { throw EntryError.invalidLocation }
        var isDirectory: ObjCBool = false
        let exists = FileManager.default.fileExists(atPath: old.path, isDirectory: &isDirectory)
        let virtual = !exists && virtualDefault?.standardizedFileURL.resolvingSymlinksInPath() == old
        guard exists || virtual else { throw EntryError.missing }
        guard isDirectory.boolValue || old.pathExtension.lowercased() == "md" else { throw EntryError.invalidLocation }
        if isDirectory.boolValue { _ = try parent(old.path, root: root) }
        let target = directory.appendingPathComponent(try name(raw, document: !isDirectory.boolValue), isDirectory: isDirectory.boolValue)
        guard old.path != target.path else { throw EntryError.unchanged }
        guard !FileManager.default.fileExists(atPath: target.path) else { throw EntryError.exists }
        return RenamePlan(old: old, new: target, isDirectory: isDirectory.boolValue, wasVirtual: virtual)
    }

    static func apply(_ plan: RenamePlan) throws {
        if plan.wasVirtual {
            guard !FileManager.default.fileExists(atPath: plan.old.path) else { throw EntryError.exists }
            do { try Data().write(to: plan.new, options: .withoutOverwriting) }
            catch { if FileManager.default.fileExists(atPath: plan.new.path) { throw EntryError.exists }; throw error }
        } else if renamex_np(plan.old.path, plan.new.path, UInt32(RENAME_EXCL)) != 0 {
            if errno == EEXIST { throw EntryError.exists }
            throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
        }
    }

    static func relocated(_ url: URL, from old: URL, to new: URL) -> URL {
        let path = url.standardizedFileURL.resolvingSymlinksInPath().path
        let source = old.standardizedFileURL.path
        guard path == source || path.hasPrefix(source + "/") else { return url }
        return URL(fileURLWithPath: new.path + path.dropFirst(source.count), isDirectory: false)
    }
}

enum EntryError: LocalizedError {
    case invalidLocation, invalidName, exists, missing, unchanged, dailyManaged, draftExists
    var errorDescription: String? {
        switch self {
        case .invalidLocation: return "此位置不在可管理的笔记库目录中。"
        case .invalidName: return "名称不能包含路径、隐藏前缀或控制字符，请换一个名称。"
        case .exists: return "同名文件或文件夹已存在，请换一个名称。"
        case .missing: return "原文件已不存在，请刷新后重试。"
        case .unchanged: return "名称没有变化。"
        case .dailyManaged: return "随手记由每日记录单独管理，请在笔记库或项目目录中新建和重命名。"
        case .draftExists: return "新名称已有未处理的草稿。为避免覆盖，请换一个名称。"
        }
    }
}
