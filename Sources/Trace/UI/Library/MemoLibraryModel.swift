import AppKit
import Combine
import Foundation

/// The main window and quick capture have independent drafts, and share the Markdown files.
final class MemoLibraryModel: ObservableObject {
    @Published private(set) var records: [MemoRecord] = []
    @Published private(set) var filteredRecords: [MemoRecord] = []
    @Published private(set) var tagTree: [MemoTagNode] = []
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
    @Published private(set) var documentViewMode = "records"
    @Published private(set) var documentRecords: [MemoRecord] = []
    @Published private(set) var documentBody = ""
    @Published var documentText = "" {
        didSet {
            if !isChangingLibrary, let url = openedDocument {
                var drafts = settings.libraryWorkspaceDrafts
                drafts[url.path] = documentText == documentSnapshot ? nil : documentText
                drafts[documentBaselineKey(url)] = documentText == documentSnapshot ? nil : documentSnapshot
                settings.libraryWorkspaceDrafts = drafts
            }
        }
    }
    private var documentSnapshot = ""
    private var documentSnapshotExists = true
    private var documentDiskSnapshot = ""
    private var documentDiskExists = true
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
            guard !isChangingLibrary else { return }
            if openedDocument == nil { settings.libraryDraftText = draft }
            var drafts = settings.libraryWorkspaceDrafts
            drafts[currentDraftKey] = draft
            settings.libraryWorkspaceDrafts = drafts
        }
    }
    @Published var draftTag: String? {
        didSet { settings.libraryDraftTag = draftTag }
    }
    @Published private(set) var isSaving = false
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
            records = []; filteredRecords = []; tagTree = []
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
                        self.tagTree = MemoTagNode.tree(counts: snapshot.tagCounts)
                    }
                    let warning = snapshot.warnings.isEmpty ? nil : snapshot.warnings.joined(separator: "；")
                    if self.warning != warning { self.warning = warning }
                    if !self.hasLoaded { self.hasLoaded = true }
                    self.refreshOpenedDocument()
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
            // A selected file is a record container; source editing is a separate draft.
            let destination: URL
            if let document = openedDocument {
                guard !hasDocumentChanges, !documentConflict else { throw LibraryEditError.sourceDraftPending }
                guard document.isInside(rootURL) else { throw LibraryEditError.unsupported }
                let updated = try LibraryFileEditor.appendRecord(content, at: document,
                    expected: documentDiskSnapshot, expectedExists: documentDiskExists, now: now)
                destination = document
                documentDiskSnapshot = updated; documentDiskExists = true
                documentSnapshot = updated; documentSnapshotExists = true
                documentText = updated
                documentConflict = false
                updateDocumentProjection(updated, at: document)
                updateFilter()
            } else if case .project(let directory) = selection {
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
            if openedDocument == nil {
                switch selection {
                case .project, .inbox: break
                default: selection = savedTag.map(MemoFilter.tag) ?? .all
                }
            }
            draftTag = selection.tag
            saveError = nil
            NotificationCenter.default.post(name: .traceNotesChanged, object: nil)
            return true
        } catch {
            if case LibraryEditError.changed = error, openedDocument != nil { documentConflict = true }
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

    private func updateFilter() {
        // Search is global to the current library, independent of the browsed project.
        let matches: [MemoRecord]
        if query.isEmpty, openedDocument != nil { matches = documentRecords }
        else { matches = records.filter { $0.matches(query: query, filter: query.isEmpty ? selection : .all) } }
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

    private var currentDraftKey: String {
        if let url = openedDocument { return documentCaptureKey(url) }
        return draftKey(selection)
    }

    private func documentCaptureKey(_ url: URL) -> String { "capture|" + draftRoot + "|" + url.path }

    private func persistCurrentCaptureDraft() {
        var drafts = settings.libraryWorkspaceDrafts
        drafts[currentDraftKey] = draft
        settings.libraryWorkspaceDrafts = drafts
    }

    private func draftKey(_ filter: MemoFilter) -> String {
        if case .project(let url) = filter { return draftRoot + "|" + url.path }
        return draftRoot + "|inbox"
    }

    private func resetLibrary() {
        var drafts = settings.libraryWorkspaceDrafts
        drafts[currentDraftKey] = draft
        settings.libraryWorkspaceDrafts = drafts
        isChangingLibrary = true
        draftRoot = settings.vaultPath
        selection = .all
        draft = drafts[draftKey(.all)] ?? ""
        draftTag = nil
        openedDocument = nil; documentConflict = false; documentRecords = []; documentBody = ""; documentViewMode = "records"; selectedRecord = nil; expandedFolders = []
        folders = []; documents = []; records = []; filteredRecords = []; documentResults = []; documentSearchIndex = [:]
        tagTree = []; warning = nil
        query = ""; hasLoaded = false
        isChangingLibrary = false
    }

    func navigate(to filter: MemoFilter) {
        if case .project(let directory) = filter {
            let target = directory.appendingPathComponent("记录.md")
            openDocument(target, allowingMissing: true)
            if openedDocument == target {
                isChangingLibrary = true
                selection = filter
                isChangingLibrary = false
                expandedFolders.insert(directory)
            }
            return
        }
        persistCurrentCaptureDraft()
        let drafts = settings.libraryWorkspaceDrafts
        isChangingLibrary = true
        openedDocument = nil
        documentConflict = false; documentRecords = []; documentBody = ""; documentViewMode = "records"
        selectedRecord = nil
        selection = filter
        draft = drafts[draftKey(filter)] ?? ""
        draftTag = filter.tag
        isChangingLibrary = false
        query = ""
        updateFilter()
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

    func openDocument(_ url: URL, discardingDraft: Bool = false, allowingMissing: Bool = false) {
        do {
            guard url.isInside(rootURL), url.pathExtension.lowercased() == "md" else { throw LibraryEditError.unsupported }
            let exists = FileManager.default.fileExists(atPath: url.path)
            guard exists || (allowingMissing && url.lastPathComponent == "记录.md" && FileManager.default.fileExists(atPath: url.deletingLastPathComponent().path)) else { throw CocoaError(.fileReadNoSuchFile) }
            let text = exists ? try String(contentsOf: url, encoding: .utf8) : ""
            persistCurrentCaptureDraft()
            if discardingDraft {
                var drafts = settings.libraryWorkspaceDrafts
                drafts.removeValue(forKey: url.path)
                drafts.removeValue(forKey: documentBaselineKey(url))
                settings.libraryWorkspaceDrafts = drafts
            }
            var drafts = settings.libraryWorkspaceDrafts
            let captureKey = documentCaptureKey(url)
            if url.lastPathComponent == "记录.md", drafts[captureKey] == nil,
               let legacy = drafts.removeValue(forKey: draftRoot + "|" + url.deletingLastPathComponent().path) {
                drafts[captureKey] = legacy
                settings.libraryWorkspaceDrafts = drafts
            }
            let savedDraft = drafts[url.path]
            isChangingLibrary = true
            selectedRecord = nil
            openedDocument = url
            func reveal(_ folder: LibraryFolder) {
                guard url.isInside(folder.url) else { return }
                expandedFolders.insert(folder.url)
                folder.children.forEach(reveal)
            }
            folders.forEach(reveal)
            documentViewMode = "records"
            documentSnapshot = drafts[documentBaselineKey(url)] ?? savedDraft ?? text
            documentSnapshotExists = exists
            documentDiskSnapshot = text; documentDiskExists = exists
            documentText = savedDraft ?? text
            draft = drafts[documentCaptureKey(url)] ?? ""
            draftTag = nil
            documentConflict = savedDraft != nil && documentSnapshot != text
            isChangingLibrary = false
            query = ""
            updateDocumentProjection(text, at: url)
            updateFilter()
            saveError = documentConflict ? LibraryEditError.changed.localizedDescription : nil
        } catch { isChangingLibrary = false; saveError = "打开失败：\(error.localizedDescription)" }
    }

    func setDocumentView(_ mode: String) {
        guard openedDocument != nil, ["records", "source"].contains(mode) else { return }
        documentViewMode = mode
    }

    private func updateDocumentProjection(_ text: String, at url: URL) {
        let kind: MemoFileKind = url.isInside(inboxURL) ? .daily : .thread(url.deletingPathExtension().lastPathComponent)
        let projection = MarkdownMemoReader().projection(in: text, fileURL: url, kind: kind,
            fallbackDate: .distantPast, sectionTitles: Set(settings.sectionTitles + NoteSection.defaultTitles + NoteSection.legacyDefaultTitles))
        documentRecords = projection.records.sorted { $0.date == $1.date ? $0.sourceOrder < $1.sourceOrder : $0.date > $1.date }
        documentBody = projection.documentBody
    }

    private func refreshOpenedDocument() {
        guard let url = openedDocument else { return }
        do {
            let exists = FileManager.default.fileExists(atPath: url.path)
            let text = exists ? try String(contentsOf: url, encoding: .utf8) : ""
            guard text != documentDiskSnapshot || exists != documentDiskExists else { return }
            let dirty = hasDocumentChanges
            documentDiskSnapshot = text; documentDiskExists = exists
            updateDocumentProjection(text, at: url)
            if dirty || documentViewMode == "source" {
                // React retains the visible source buffer while this file stays selected.
                // Do not advance its save baseline behind that buffer after an external edit.
                documentConflict = true
                saveError = LibraryEditError.changed.localizedDescription
            }
            else {
                documentSnapshot = text; documentSnapshotExists = exists
                documentText = text
                documentConflict = false
            }
        } catch { saveError = "无法刷新文档：\(error.localizedDescription)" }
    }

    @discardableResult
    func saveOpenDocument() -> Bool {
        guard let url = openedDocument else { return false }
        do {
            try LibraryFileEditor.saveDocument(documentText, at: url, expected: documentSnapshot, expectedExists: documentSnapshotExists)
            documentSnapshot = documentText; documentSnapshotExists = true
            documentDiskSnapshot = documentText; documentDiskExists = true
            updateDocumentProjection(documentText, at: url)
            updateFilter()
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
        let mode = documentViewMode
        openDocument(url, discardingDraft: true, allowingMissing: !documentDiskExists)
        documentViewMode = mode
    }

    private func documentBaselineKey(_ url: URL) -> String { "document-base|" + url.path }

    @discardableResult
    func edit(_ record: MemoRecord, text: String) -> Bool {
        do {
            if openedDocument == record.fileURL, hasDocumentChanges { throw LibraryEditError.sourceDraftPending }
            try LibraryFileEditor.replace(record, with: text)
            refreshOpenedDocument()
            updateFilter()
            saveError = nil
            selectedRecord = nil
            NotificationCenter.default.post(name: .traceNotesChanged, object: nil)
            return true
        } catch { saveError = error.localizedDescription; return false }
    }

    func createProject(name: String) {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty, name != ".", name != "..", !name.hasPrefix("."), !name.contains("/"), !name.contains(":"), !name.contains("\\"), settings.hasValidVaultPath else { return }
        let url = rootURL.appendingPathComponent(name, isDirectory: true).standardizedFileURL.resolvingSymlinksInPath()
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
