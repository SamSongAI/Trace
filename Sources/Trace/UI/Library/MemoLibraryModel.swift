import AppKit
import Combine
import Foundation

/// The main window and quick capture have independent drafts, and share the Markdown files.
final class MemoLibraryModel: ObservableObject {
    @Published private(set) var records: [MemoRecord] = []
    @Published private(set) var filteredRecords: [MemoRecord] = []
    @Published private(set) var tagCounts: [String: Int] = [:]
    @Published private(set) var tagTree: [MemoTagNode] = []
    @Published private(set) var untaggedCount = 0
    @Published private(set) var fileCount = 0
    @Published private(set) var isLoading = false
    @Published private(set) var hasLoaded = false
    @Published private(set) var warning: String?
    @Published private(set) var folders: [LibraryFolder] = []
    @Published private(set) var documents: [URL] = []
    @Published private(set) var documentResults: [URL] = []
    private var documentSearchIndex: [URL: String] = [:]
    @Published var expandedFolders: Set<URL> = []
    @Published private(set) var selectedRecord: MemoRecord?
    @Published private(set) var openedDocument: URL?
    @Published private(set) var documentConflict = false
    @Published var documentText = "" {
        didSet {
            if let url = openedDocument {
                var drafts = settings.libraryWorkspaceDrafts
                drafts[url.path] = documentText == documentSnapshot ? nil : documentText
                drafts[documentBaselineKey(url)] = documentText == documentSnapshot ? nil : documentSnapshot
                settings.libraryWorkspaceDrafts = drafts
            }
        }
    }
    private var documentSnapshot = ""
    private var draftRoot: String
    private var isChangingLibrary = false
    @Published var query = "" { didSet { updateFilter() } }
    @Published var selection: MemoFilter = .all {
        didSet {
            guard !isChangingLibrary else { return }
            if draftKey(oldValue) != draftKey(selection) {
                var drafts = settings.libraryWorkspaceDrafts
                drafts[draftKey(oldValue)] = draft
                settings.libraryWorkspaceDrafts = drafts
                draft = drafts[draftKey(selection)] ?? ""
                draftTag = selection.tag
            }
            updateFilter()
            if draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { draftTag = selection.tag }
        }
    }
    @Published var draft: String {
        didSet {
            settings.libraryDraftText = draft
            var drafts = settings.libraryWorkspaceDrafts
            drafts[draftKey(selection)] = draft
            settings.libraryWorkspaceDrafts = drafts
        }
    }
    @Published var draftTag: String? {
        didSet { settings.libraryDraftTag = draftTag }
    }
    @Published private(set) var isSaving = false
    @Published var saveMessage: String?
    @Published var saveError: String?
    @Published private(set) var lastSavedURL: URL?

    private let settings: AppSettings
    private let scanner = MemoLibraryScanner()
    private let queue = DispatchQueue(label: "com.trace.memo-index", qos: .userInitiated)
    private var cancellables = Set<AnyCancellable>()
    private var timer: Timer?
    private var needsReload = false
    var isVisible = false

    init(settings: AppSettings) {
        self.settings = settings
        draftRoot = settings.vaultPath
        let inboxKey = settings.vaultPath + "|inbox"
        draft = settings.libraryWorkspaceDrafts[inboxKey] ?? settings.libraryDraftText
        draftTag = settings.libraryDraftTag
        settings.$vaultPath.combineLatest(settings.$dailyFolderName, settings.$dailyFileDateFormat, settings.$threadConfigs)
            .dropFirst()
            .debounce(for: .milliseconds(200), scheduler: DispatchQueue.main)
            .sink { [weak self] _ in self?.reload() }
            .store(in: &cancellables)
        NotificationCenter.default.publisher(for: .traceNotesChanged)
            .sink { [weak self] _ in self?.reload() }
            .store(in: &cancellables)
        NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)
            .sink { [weak self] _ in
                if self?.isVisible == true { self?.reload() }
            }.store(in: &cancellables)
    }

    deinit { timer?.invalidate() }

    func start() {
        isVisible = true
        reload()
        if timer == nil {
            timer = Timer.scheduledTimer(withTimeInterval: 4, repeats: true) { [weak self] _ in
                if self?.isVisible == true { self?.reload() }
            }
        }
    }

    func reload() {
        if draftRoot != settings.vaultPath { resetLibrary() }
        if isLoading { needsReload = true; return }
        guard settings.hasValidVaultPath else {
            records = []; filteredRecords = []; tagCounts = [:]; tagTree = []; untaggedCount = 0; fileCount = 0
            folders = []; documents = []; selectedRecord = nil; documentResults = []; documentSearchIndex = [:]
            hasLoaded = true
            return
        }
        isLoading = true
        let configuration = MemoLibraryConfiguration(settings: settings)
        queue.async { [weak self] in
            guard let self else { return }
            let snapshot = self.scanner.scan(configuration)
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                self.isLoading = false
                if configuration == MemoLibraryConfiguration(settings: self.settings), self.settings.hasValidVaultPath {
                    if self.folders != snapshot.folders { self.folders = snapshot.folders }
                    if self.documents != snapshot.documents { self.documents = snapshot.documents }
                    self.documentSearchIndex = snapshot.documentSearchIndex
                    if self.records != snapshot.records {
                        self.records = snapshot.records
                        self.tagCounts = snapshot.tagCounts
                        self.tagTree = MemoTagNode.tree(counts: self.tagCounts)
                        self.untaggedCount = snapshot.records.filter { $0.tags.isEmpty }.count
                        self.updateFilter()
                    }
                    if self.fileCount != snapshot.fileCount { self.fileCount = snapshot.fileCount }
                    let warning = snapshot.warnings.isEmpty ? nil : snapshot.warnings.joined(separator: "；")
                    if self.warning != warning { self.warning = warning }
                    if !self.hasLoaded { self.hasLoaded = true }
                    self.updateFilter()
                }
                if self.needsReload {
                    self.needsReload = false
                    self.reload()
                }
            }
        }
    }

    @discardableResult
    func save(now: Date = Date()) -> Bool {
        guard !isSaving else { return false }
        let text = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return false }
        guard settings.hasValidVaultPath else {
            saveError = settings.vaultPathValidationIssue?.message ?? "请先选择本地笔记库。"
            return false
        }
        isSaving = true
        defer { isSaving = false }
        do {
            let matchingSection = settings.sections.first { $0.title == draftTag }
            let section = matchingSection ?? settings.sections.first ?? .note
            var content = text
            if let tag = draftTag, matchingSection == nil, !MemoTags.extract(from: text).contains(tag) {
                content += "\n\n#\(tag)"
            }
            // Route by the library selection without changing the quick-capture mode.
            let destination: URL
            if case .project(let directory) = selection {
                guard directory.isInside(rootURL), FileManager.default.fileExists(atPath: directory.path) else { throw LibraryEditError.unsupported }
                let thread = ThreadConfig(name: directory.lastPathComponent, targetFile: directory.appendingPathComponent("记录.md").path)
                let writer = ThreadWriter(settings: settings)
                destination = try writer.threadFileURL(for: thread)
                try writer.save(text: content, to: thread, now: now)
            } else {
                let writer = DailyNoteWriter(settings: LibraryWriteSettings(settings: settings))
                destination = try writer.dailyNoteFileURL(for: now)
                try writer.save(text: content, to: section, now: now)
            }
            lastSavedURL = destination
            let savedTag = draftTag
            draft = ""
            switch selection {
            case .project, .inbox: break
            default:
                selection = savedTag.map(MemoFilter.tag) ?? .all
            }
            draftTag = selection.tag
            saveError = nil
            saveMessage = "已保存到 \(destination.lastPathComponent)"
            NotificationCenter.default.post(name: .traceNotesChanged, object: nil)
            return true
        } catch {
            saveError = "保存失败：\(error.localizedDescription)"
            return false
        }
    }

    func pasteImages(_ images: [NSImage]) -> [String] {
        let directory: URL
        if let document = openedDocument { directory = document.deletingLastPathComponent() }
        else if case .project(let project) = selection { directory = project }
        else { directory = inboxURL }
        return pasteImages(images, relativeTo: directory)
    }

    func pasteImages(_ images: [NSImage], relativeTo directory: URL) -> [String] {
        let writer = ClipboardImageWriter(settings: LibraryImageSettings(vaultPath: directory.path,
            imageAssetsFolderName: settings.imageAssetsFolderName, hasValidVaultPath: settings.hasValidVaultPath))
        var results: [String] = []
        for image in images {
            do { results.append(try writer.saveFromPasteboardImage(image)) }
            catch { saveError = "图片未保存：\(error.localizedDescription)" }
        }
        return results
    }

    var tagSuggestions: [String] {
        guard let range = draft.range(of: #"(?:^|\s)#[\p{L}\p{N}_/-]*$"#, options: .regularExpression) else { return [] }
        let prefix = String(draft[range]).trimmingCharacters(in: .whitespacesAndNewlines).dropFirst()
        return tagCounts.keys.filter {
            !$0.contains(where: \.isWhitespace) && MemoRecord.normalized($0).hasPrefix(MemoRecord.normalized(String(prefix)))
        }.sorted().prefix(6).map { $0 }
    }

    func completeTag(_ tag: String) {
        guard let range = draft.range(of: #"#[\p{L}\p{N}_/-]*$"#, options: .regularExpression) else { return }
        draft.replaceSubrange(range, with: "#\(tag) ")
    }

    private func updateFilter() {
        // Search is global to the current library, independent of the browsed project.
        let matches = records.filter { $0.matches(query: query, filter: query.isEmpty ? selection : .all) }
        if filteredRecords != matches { filteredRecords = matches }
        let terms = MemoRecord.normalized(query).split(whereSeparator: \.isWhitespace)
        let documents = terms.isEmpty ? [] : documentSearchIndex.filter { entry in terms.allSatisfy { entry.value.contains($0) } }.keys.sorted { $0.path.localizedStandardCompare($1.path) == .orderedAscending }
        if documentResults != documents { documentResults = documents }
    }

    var rootURL: URL { URL(fileURLWithPath: settings.vaultPath, isDirectory: true) }
    var inboxURL: URL { MemoLibraryConfiguration(settings: settings).dailyDirectory }
    var workspaceName: String { rootURL.lastPathComponent.isEmpty ? "我的笔记库" : rootURL.lastPathComponent }
    var hasDocumentChanges: Bool { openedDocument != nil && documentText != documentSnapshot }
    var workingDirectory: URL {
        if let openedDocument { return openedDocument.deletingLastPathComponent() }
        if case .project(let directory) = selection { return directory }
        return rootURL
    }

    private func draftKey(_ filter: MemoFilter) -> String {
        if case .project(let url) = filter { return draftRoot + "|" + url.path }
        return draftRoot + "|inbox"
    }

    private func resetLibrary() {
        var drafts = settings.libraryWorkspaceDrafts
        drafts[draftKey(selection)] = draft
        settings.libraryWorkspaceDrafts = drafts
        isChangingLibrary = true
        draftRoot = settings.vaultPath
        selection = .all
        draft = drafts[draftKey(.all)] ?? ""
        draftTag = nil
        openedDocument = nil; documentConflict = false; selectedRecord = nil; expandedFolders = []
        folders = []; documents = []; records = []; filteredRecords = []; documentResults = []; documentSearchIndex = [:]
        tagCounts = [:]; tagTree = []; untaggedCount = 0; fileCount = 0; warning = nil
        query = ""; hasLoaded = false
        isChangingLibrary = false
    }

    func navigate(to filter: MemoFilter) {
        openedDocument = nil
        documentConflict = false
        selectedRecord = nil
        query = ""
        selection = filter
        saveError = nil
    }

    func selectRecord(_ record: MemoRecord) {
        selectedRecord = record
        func reveal(_ folder: LibraryFolder) {
            guard record.fileURL.isInside(folder.url) else { return }
            expandedFolders.insert(folder.url)
            folder.children.forEach(reveal)
        }
        folders.forEach(reveal)
    }

    func isRecordOrigin(_ folder: LibraryFolder) -> Bool {
        guard let selectedRecord else { return false }
        return folders.compactMap { $0.containing(selectedRecord.fileURL) }.first?.url == folder.url
    }

    func openDocument(_ url: URL) {
        do {
            let text = try String(contentsOf: url, encoding: .utf8)
            selectedRecord = nil
            openedDocument = url
            let drafts = settings.libraryWorkspaceDrafts
            let savedDraft = drafts[url.path]
            // A persisted draft must keep the version it was based on. Legacy
            // drafts without a baseline are treated conservatively on save.
            documentSnapshot = drafts[documentBaselineKey(url)] ?? savedDraft ?? text
            documentText = savedDraft ?? text
            documentConflict = savedDraft != nil && documentSnapshot != text
            query = ""
            saveError = documentConflict ? LibraryEditError.changed.localizedDescription : nil
        } catch { saveError = "打开失败：\(error.localizedDescription)" }
    }

    @discardableResult
    func saveOpenDocument() -> Bool {
        guard let url = openedDocument else { return false }
        do {
            try LibraryFileEditor.saveDocument(documentText, at: url, expected: documentSnapshot)
            documentSnapshot = documentText
            var drafts = settings.libraryWorkspaceDrafts
            drafts.removeValue(forKey: url.path)
            drafts.removeValue(forKey: documentBaselineKey(url))
            settings.libraryWorkspaceDrafts = drafts
            documentConflict = false
            saveError = nil
            NotificationCenter.default.post(name: .traceNotesChanged, object: nil)
            return true
        } catch {
            if case LibraryEditError.changed = error { documentConflict = true }
            saveError = error.localizedDescription
            return false
        }
    }

    func discardDocumentDraft() {
        guard let url = openedDocument else { return }
        var drafts = settings.libraryWorkspaceDrafts
        drafts.removeValue(forKey: url.path)
        drafts.removeValue(forKey: documentBaselineKey(url))
        settings.libraryWorkspaceDrafts = drafts
        openDocument(url)
    }

    private func documentBaselineKey(_ url: URL) -> String { "document-base|" + url.path }

    @discardableResult
    func edit(_ record: MemoRecord, text: String) -> Bool {
        do {
            try LibraryFileEditor.replace(record, with: text)
            saveError = nil
            selectedRecord = nil
            NotificationCenter.default.post(name: .traceNotesChanged, object: nil)
            return true
        } catch { saveError = error.localizedDescription; return false }
    }

    func createProject(name: String) {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty, name != ".", name != "..", !name.hasPrefix("."), !name.contains("/"), !name.contains(":"), !name.contains("\\"), settings.hasValidVaultPath else { return }
        let url = rootURL.appendingPathComponent(name, isDirectory: true)
        do {
            guard !FileManager.default.fileExists(atPath: url.path) else { throw CocoaError(.fileWriteFileExists) }
            try FileManager.default.createDirectory(at: url, withIntermediateDirectories: false)
            expandedFolders.insert(url)
            navigate(to: .project(url))
            reload()
        } catch { saveError = "创建项目失败：\(error.localizedDescription)" }
    }
}

private struct LibraryImageSettings: ClipboardImageWritingSettingsProviding {
    let vaultPath: String
    let dailyFolderName = ""
    let imageAssetsFolderName: String
    let hasValidVaultPath: Bool
}

private struct LibraryWriteSettings: DailyNoteSettingsProviding {
    let vaultPath: String
    let dailyFolderName: String
    let dailyFileDateFormat: String
    let dailyEntryThemePreset: DailyEntryThemePreset
    let markdownEntrySeparatorStyle: MarkdownEntrySeparatorStyle
    let sectionTitles: [String]
    let noteWriteMode = NoteWriteMode.dimension

    init(settings: AppSettings) {
        vaultPath = settings.vaultPath
        dailyFolderName = settings.dailyFolderName
        dailyFileDateFormat = settings.dailyFileDateFormat
        dailyEntryThemePreset = settings.dailyEntryThemePreset
        markdownEntrySeparatorStyle = settings.markdownEntrySeparatorStyle
        sectionTitles = settings.sectionTitles
    }

    func title(for section: NoteSection) -> String {
        sectionTitles.indices.contains(section.index) ? sectionTitles[section.index] : section.title
    }
    func header(for section: NoteSection) -> String { "# \(title(for: section))" }
}
