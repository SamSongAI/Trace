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
    private var catalogGeneration = 0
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
        restoreNavigation()
    }

    func persistNavigation() {
        guard settings.hasValidVaultPath else { return }
        var states = settings.libraryNavigationStates
        let paths = expandedFolders.map { $0.standardizedFileURL.resolvingSymlinksInPath().path }
        let data = try? JSONEncoder().encode(paths.sorted())
        states[rootDirectoryID] = ["document": openedDocument?.path ?? "",
            "route": selection == .inbox(inboxURL) ? "inbox" : "all", "mode": documentViewMode,
            "expanded": data.flatMap { String(data: $0, encoding: .utf8) } ?? "[]"]
        if states != settings.libraryNavigationStates { settings.libraryNavigationStates = states }
    }

    private func restoreNavigation() {
        guard settings.hasValidVaultPath, let state = settings.libraryNavigationStates[rootDirectoryID] else { return }
        if let path = state["document"], !path.isEmpty {
            let url = URL(fileURLWithPath: path).standardizedFileURL.resolvingSymlinksInPath()
            if url.isInside(rootURL), FileManager.default.fileExists(atPath: url.path) {
                openDocument(url)
                setDocumentView(state["mode"] ?? "records")
            }
        } else if state["route"] == "inbox" { navigate(to: .inbox(inboxURL)) }
        if let data = state["expanded"]?.data(using: .utf8), let paths = try? JSONDecoder().decode([String].self, from: data) {
            expandedFolders = Set(paths.compactMap { path in
                let url = URL(fileURLWithPath: path).standardizedFileURL.resolvingSymlinksInPath()
                var directory: ObjCBool = false
                return url.isInside(rootURL) && FileManager.default.fileExists(atPath: url.path, isDirectory: &directory) && directory.boolValue ? url : nil
            })
        }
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
        let generation = catalogGeneration
        queue.async { [weak self] in
            guard let self else { return }
            let snapshot = self.scanner.scan(configuration)
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                self.isLoading = false
                if generation == self.catalogGeneration, configuration == MemoLibraryConfiguration(settings: self.settings), self.settings.hasValidVaultPath {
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
        restoreNavigation()
    }

    func navigate(to filter: MemoFilter) {
        if case .project(let directory) = filter {
            let target = defaultDocumentURL(in: directory)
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

    func openDocument(_ sourceURL: URL, discardingDraft: Bool = false, allowingMissing: Bool = false) {
        let url = sourceURL.standardizedFileURL.resolvingSymlinksInPath()
        do {
            guard url.isInside(rootURL), url.pathExtension.lowercased() == "md" else { throw LibraryEditError.unsupported }
            let exists = FileManager.default.fileExists(atPath: url.path)
            guard exists || (allowingMissing && url == defaultDocumentURL(in: url.deletingLastPathComponent()) && FileManager.default.fileExists(atPath: url.deletingLastPathComponent().path)) else { throw CocoaError(.fileReadNoSuchFile) }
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
            if url == defaultDocumentURL(in: url.deletingLastPathComponent()), drafts[captureKey] == nil,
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
        let configuration = MemoLibraryConfiguration(settings: settings)
        let kind: MemoFileKind
        if url.isInside(inboxURL) { kind = .daily }
        else if let thread = configuration.threads.first(where: { $0.url.standardizedFileURL.resolvingSymlinksInPath() == url }) { kind = .thread(thread.name) }
        else { kind = .thread(url.deletingPathExtension().lastPathComponent) }
        let projection = MarkdownMemoReader().projection(in: text, fileURL: url, kind: kind,
            fallbackDate: .distantPast, sectionTitles: Set(settings.sectionTitles + NoteSection.defaultTitles + NoteSection.legacyDefaultTitles))
        documentRecords = projection.records.sorted { $0.date == $1.date ? $0.sourceOrder > $1.sourceOrder : $0.date > $1.date }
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

    func deleteRecord(_ record: MemoRecord) throws {
        if settings.libraryWorkspaceDrafts[record.fileURL.path] != nil { throw LibraryEditError.sourceDraftPending }
        _ = try RecordTrash.delete(record, root: rootURL)
        catalogGeneration += 1
        records.removeAll { $0.id == record.id }
        refreshOpenedDocument(); updateFilter(); selectedRecord = nil; saveError = nil
        NotificationCenter.default.post(name: .traceNotesChanged, object: nil)
    }

    func restoreRecord(_ id: String) throws {
        if let entry = try RecordTrash.entries(root: rootURL).first(where: { $0.id == id }), settings.libraryWorkspaceDrafts[entry.path] != nil { throw LibraryEditError.sourceDraftPending }
        try RecordTrash.restore(id, root: rootURL)
        catalogGeneration += 1
        refreshOpenedDocument(); updateFilter(); saveError = nil
        NotificationCenter.default.post(name: .traceNotesChanged, object: nil)
    }

    var rootDirectoryID: String { rootURL.standardizedFileURL.resolvingSymlinksInPath().path }

    var managementParentID: String {
        let parent = openedDocument?.deletingLastPathComponent() ?? (selectionProject ?? rootURL)
        return parent.isInside(inboxURL) ? rootDirectoryID : parent.standardizedFileURL.resolvingSymlinksInPath().path
    }

    private var selectionProject: URL? { if case .project(let url) = selection { return url }; return nil }

    func defaultDocumentURL(in directory: URL) -> URL {
        let directory = directory.standardizedFileURL.resolvingSymlinksInPath()
        let value = settings.libraryProjectDefaults[directory.path] ?? "记录.md"
        let name = (try? LibraryEntryManager.name(value, document: true)) ?? "记录.md"
        return directory.appendingPathComponent(name)
    }

    /// Include configured-root aliases so previously stored Pi scopes are not silently orphaned.
    var scopeDirectories: [URL] {
        var result: Set<URL> = [rootURL, rootURL.standardizedFileURL.resolvingSymlinksInPath(), workingDirectory]
        let canonical = rootURL.standardizedFileURL.resolvingSymlinksInPath()
        func add(_ folder: LibraryFolder) {
            result.insert(folder.url)
            let suffix = folder.url.path.dropFirst(canonical.path.count)
            result.insert(URL(fileURLWithPath: rootURL.path + suffix, isDirectory: true))
            folder.children.forEach(add)
        }
        folders.forEach(add)
        return Array(result)
    }

    @discardableResult
    func createDocument(parentID: String, name: String) throws -> URL {
        let parent = try managedParent(parentID)
        let url = parent.appendingPathComponent(try LibraryEntryManager.name(name, document: true))
        guard !url.isInside(inboxURL) else { throw EntryError.dailyManaged }
        let created = try LibraryEntryManager.createDocument(parentID: parent.path, name: name, root: rootURL)
        catalogDidChange()
        expandedFolders.insert(parent)
        openDocument(created)
        guard openedDocument == created else { throw EntryError.missing }
        return created
    }

    @discardableResult
    func createFolder(parentID: String, name: String) throws -> URL {
        let parent = try managedParent(parentID)
        let target = parent.appendingPathComponent(try LibraryEntryManager.name(name, document: false), isDirectory: true)
        guard !target.isInside(inboxURL) else { throw EntryError.dailyManaged }
        let created = try LibraryEntryManager.createFolder(parentID: parent.path, name: name, root: rootURL)
        expandedFolders.formUnion([parent, created])
        catalogDidChange()
        return created
    }

    func entryRenamePlan(id: String, name: String) throws -> LibraryEntryManager.RenamePlan {
        let virtual = openedDocument.flatMap { url in
            !documentDiskExists && url == defaultDocumentURL(in: url.deletingLastPathComponent()) ? url : nil
        }
        let plan = try LibraryEntryManager.renamePlan(id: id, name: name, root: rootURL, virtualDefault: virtual)
        guard !plan.old.isInside(inboxURL), !inboxURL.isInside(plan.old) else { throw EntryError.dailyManaged }
        return plan
    }

    func renameEntry(_ plan: LibraryEntryManager.RenamePlan) throws {
        persistCurrentCaptureDraft()
        let oldRecords = records + documentRecords
        var defaults = settings.libraryProjectDefaults
        let wasDefault = !plan.isDirectory && defaultDocumentURL(in: plan.old.deletingLastPathComponent()) == plan.old
        var movedDefaults: [String: String] = [:]
        for (key, value) in defaults {
            movedDefaults[LibraryEntryManager.relocated(URL(fileURLWithPath: key), from: plan.old, to: plan.new).path] = value
        }
        defaults = movedDefaults
        if wasDefault { defaults[plan.new.deletingLastPathComponent().path] = plan.new.lastPathComponent }

        // Plan all draft paths before touching disk; a stale target draft must never be overwritten.
        let oldDrafts = settings.libraryWorkspaceDrafts
        var relocatedDrafts: [String: String] = [:]
        for (key, value) in oldDrafts {
            let target = relocatedDraftKey(key, from: plan.old, to: plan.new)
            if let previous = relocatedDrafts[target], previous != value { throw EntryError.draftExists }
            relocatedDrafts[target] = value
        }
        // Forecast the thread routes and record identities before committing any filesystem changes.
        var threads = settings.threadConfigs
        let oldConfiguration = MemoLibraryConfiguration(settings: settings)
        for index in threads.indices {
            let original = threads[index].targetFile
            let target = original.hasPrefix("/") ? URL(fileURLWithPath: original) : rootURL.appendingPathComponent(original)
            let moved = LibraryEntryManager.relocated(target, from: plan.old, to: plan.new)
            if moved != target {
                if original.hasPrefix("/") { threads[index].targetFile = moved.path }
                else { threads[index].targetFile = String(moved.path.dropFirst(rootDirectoryID.count + 1)) }
            }
        }
        func kind(_ target: URL) -> MemoFileKind {
            if target.isInside(inboxURL) { return .daily }
            if let thread = oldConfiguration.threads.first(where: {
                LibraryEntryManager.relocated($0.url, from: plan.old, to: plan.new).standardizedFileURL.resolvingSymlinksInPath() == target
            }) { return .thread(thread.name) }
            return .thread(target.deletingPathExtension().lastPathComponent)
        }
        var projections: [URL: [MemoRecord]] = [:]
        for source in Set(oldRecords.map(\.fileURL)) where source.isInside(plan.old) {
            let target = LibraryEntryManager.relocated(source, from: plan.old, to: plan.new)
            if let text = try? String(contentsOf: source, encoding: .utf8) {
                projections[target] = MarkdownMemoReader().projection(in: text, fileURL: target, kind: kind(target), fallbackDate: .distantPast,
                    sectionTitles: oldConfiguration.sectionTitles).records
            }
        }
        for record in oldRecords where record.fileURL.isInside(plan.old) {
            let target = LibraryEntryManager.relocated(record.fileURL, from: plan.old, to: plan.new)
            if let replacement = projections[target]?.first(where: { $0.sourceOrder == record.sourceOrder && $0.date == record.date && $0.text == record.text }),
               let value = oldDrafts["edit|" + record.id] {
                let targetKey = "edit|" + replacement.id
                if let previous = relocatedDrafts[targetKey], previous != value { throw EntryError.draftExists }
                relocatedDrafts.removeValue(forKey: relocatedDraftKey("edit|" + record.id, from: plan.old, to: plan.new))
                relocatedDrafts[targetKey] = value
            }
        }
        try LibraryEntryManager.apply(plan)
        settings.libraryProjectDefaults = defaults
        settings.threadConfigs = threads
        settings.libraryWorkspaceDrafts = relocatedDrafts
        let oldSelected = selectedRecord
        isChangingLibrary = true
        if let url = openedDocument, url.isInside(plan.old) {
            openedDocument = LibraryEntryManager.relocated(url, from: plan.old, to: plan.new)
            if plan.wasVirtual { documentDiskExists = true; documentSnapshotExists = true }
        }
        if case .project(let directory) = selection, directory.isInside(plan.old) {
            selection = .project(LibraryEntryManager.relocated(directory, from: plan.old, to: plan.new))
        }
        expandedFolders = Set(expandedFolders.map { LibraryEntryManager.relocated($0, from: plan.old, to: plan.new) })
        isChangingLibrary = false
        var updatedRecords = records.filter { !$0.fileURL.isInside(plan.old) }
        for projection in projections.values { updatedRecords += projection }
        records = updatedRecords.sorted { $0.date == $1.date ? $0.sourceOrder > $1.sourceOrder : $0.date > $1.date }
        if let url = openedDocument { updateDocumentProjection(documentDiskSnapshot, at: url) }
        if let oldSelected, oldSelected.fileURL.isInside(plan.old) {
            let target = LibraryEntryManager.relocated(oldSelected.fileURL, from: plan.old, to: plan.new)
            selectedRecord = (documentRecords + records).first { $0.fileURL == target && $0.sourceOrder == oldSelected.sourceOrder && $0.text == oldSelected.text }
        }
        documentSearchIndex = documentSearchIndex.reduce(into: [:]) { result, entry in
            let target = LibraryEntryManager.relocated(entry.key, from: plan.old, to: plan.new)
            let text = (try? String(contentsOf: target, encoding: .utf8)) ?? ""
            result[target] = MemoRecord.normalized(target.lastPathComponent + "\n" + text)
        }
        saveError = nil
        updateFilter()
        catalogDidChange()
    }

    private func relocatedDraftKey(_ key: String, from old: URL, to new: URL) -> String {
        // Only path-bearing suffixes are remapped; sibling names with a shared prefix are unaffected.
        let roots = [draftRoot + "|", "capture|" + draftRoot + "|", "document-base|", "edit|", ""]
        let canonicalRoot = rootURL.standardizedFileURL.resolvingSymlinksInPath()
        let oldAlias = rootURL.path + old.path.dropFirst(canonicalRoot.path.count)
        for prefix in roots where key.hasPrefix(prefix) {
            let suffix = String(key.dropFirst(prefix.count))
            for source in [old.path, oldAlias] {
                if suffix == source || suffix.hasPrefix(source + "/") || (prefix == "edit|" && suffix.hasPrefix(source + "#")) {
                    return prefix + new.path + suffix.dropFirst(source.count)
                }
            }
        }
        return key
    }

    private func managedParent(_ id: String) throws -> URL {
        guard settings.hasValidVaultPath else { throw EntryError.invalidLocation }
        let parent = try LibraryEntryManager.parent(id, root: rootURL)
        guard !parent.isInside(inboxURL) else { throw EntryError.dailyManaged }
        return parent
    }

    private func catalogDidChange() {
        catalogGeneration += 1
        let catalog = LibraryWorkspace.folders(at: rootURL, excluding: inboxURL)
        folders = catalog.folders; documents = catalog.files
        if isLoading { needsReload = true } else { reload() }
    }

    func createProject(name: String) {
        do {
            let url = try createFolder(parentID: rootDirectoryID, name: name)
            navigate(to: .project(url))
        } catch { saveError = error.localizedDescription }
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
