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
    @Published var query = "" { didSet { updateFilter() } }
    @Published var selection: MemoFilter = .all {
        didSet {
            updateFilter()
            if draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { draftTag = selection.tag }
        }
    }
    @Published var draft: String {
        didSet { settings.libraryDraftText = draft }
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
        draft = settings.libraryDraftText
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
        if isLoading { needsReload = true; return }
        guard settings.hasValidVaultPath else {
            records = []; filteredRecords = []; tagCounts = [:]; tagTree = []; untaggedCount = 0; fileCount = 0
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
            // Main-window capture always uses daily Markdown; never change the quick-capture mode.
            let writer = DailyNoteWriter(settings: LibraryWriteSettings(settings: settings))
            let destination = try writer.dailyNoteFileURL(for: now)
            try writer.save(text: content, to: section, now: now)
            lastSavedURL = destination
            let savedTag = draftTag
            draft = ""
            selection = savedTag.map(MemoFilter.tag) ?? .all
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
        let writer = ClipboardImageWriter(settings: settings)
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
        filteredRecords = records.filter { $0.matches(query: query, filter: selection) }
    }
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
