import AppKit
import Combine
import Carbon
import SwiftUI

final class CapturePanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }
}

final class CapturePanelController: NSObject, NSWindowDelegate {
    static let defaultPanelStyleMask: NSWindow.StyleMask = [
        .fullSizeContentView,
        .resizable
    ]

    static let defaultPanelCollectionBehavior: NSWindow.CollectionBehavior = [
        .moveToActiveSpace,
        .fullScreenAuxiliary,
        .canJoinAllApplications,
        .transient,
        .ignoresCycle
    ]

    private let settings: AppSettings
    private let writer: DailyNoteWriter
    private lazy var clipboardImageWriter = ClipboardImageWriter(settings: settings)

    private let viewModel: CaptureViewModel
    private let minimumPanelSize = NSSize(width: 360, height: 340)
    private var panel: CapturePanel?
    private var localKeyMonitor: Any?
    private var previousFrontmostApplication: NSRunningApplication?
    private var cancellables: Set<AnyCancellable> = []

    init(settings: AppSettings, writer: DailyNoteWriter, viewModel: CaptureViewModel = CaptureViewModel()) {
        self.settings = settings
        self.writer = writer
        self.viewModel = viewModel
        super.init()
        if let initialSection = settings.section(at: settings.lastUsedSectionIndex) ?? settings.sections.first {
            self.viewModel.selectedSection = initialSection
        }
        bindPinnedBehavior()
        bindDraftState()
        bindSectionState()
        bindThemeAppearance()
        bindLanguageState()
        bindDayChange()
    }

    deinit {
        if let localKeyMonitor {
            NSEvent.removeMonitor(localKeyMonitor)
        }
    }

    func toggle() {
        if panel?.isVisible == true {
            hide()
        } else {
            show()
        }
    }

    func presentFromGlobalHotKey() {
        viewModel.currentDate = Date()
        if let panel, panel.isVisible {
            bringPanelToFront(panel)
            NotificationCenter.default.post(name: .traceFocusInput, object: nil)
            return
        }

        show()
    }

    func show() {
        rememberFrontmostApplicationBeforeShowing()
        viewModel.currentDate = Date()
        if viewModel.text.isEmpty {
            viewModel.text = settings.draftText
        }
        let panel = panel ?? buildPanel()
        self.panel = panel
        panel.appearance = NSAppearance(named: settings.appThemePreset == .dark ? .darkAqua : .aqua)
        applySavedFrameIfNeeded(on: panel)

        bringPanelToFront(panel)
        NotificationCenter.default.post(name: .traceFocusInput, object: nil)
    }

    func hide(restoreDelay: TimeInterval = 0, restoreFocus: Bool = true) {
        guard let panel else { return }
        settings.savePanelFrame(panel.frame)
        settings.draftText = viewModel.text
        viewModel.pinned = false
        viewModel.previewImagePath = nil
        panel.orderOut(nil)
        if restoreFocus {
            restorePreviousFrontmostApplicationIfNeeded(after: restoreDelay)
        } else {
            previousFrontmostApplication = nil
        }
    }

    func buildPanel() -> CapturePanel {
        let initialFrame = NSRect(x: 0, y: 0, width: 440, height: 520)
        let panel = CapturePanel(
            contentRect: initialFrame,
            styleMask: Self.defaultPanelStyleMask,
            backing: .buffered,
            defer: false
        )

        panel.titleVisibility = .hidden
        panel.titlebarAppearsTransparent = true
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.isMovableByWindowBackground = true
        panel.isFloatingPanel = true
        panel.contentMinSize = minimumPanelSize
        panel.level = .floating
        // Keep the capture panel in the user's current Space instead of surfacing on the desktop.
        panel.collectionBehavior = Self.defaultPanelCollectionBehavior
        panel.hidesOnDeactivate = !viewModel.pinned
        panel.delegate = self

        panel.standardWindowButton(.closeButton)?.isHidden = true
        panel.standardWindowButton(.miniaturizeButton)?.isHidden = true
        panel.standardWindowButton(.zoomButton)?.isHidden = true

        let rootView = CaptureView(
            viewModel: viewModel,
            settings: settings,
            onClose: { [weak self] in self?.hide() },
            onOpenMempool: { NotificationCenter.default.post(name: .traceOpenMempool, object: nil) },
            onOpenSettings: { NotificationCenter.default.post(name: .traceOpenSettings, object: nil) },
            onPasteImages: { [weak self] images in
                self?.markdownForPastedImages(images) ?? []
            },
            onRemoveImage: { [weak self] path in
                self?.removeOrphanedPastedImage(at: path)
            }
        )

        let hostingView = NSHostingView(rootView: rootView)
        hostingView.wantsLayer = true
        hostingView.layer?.backgroundColor = NSColor.clear.cgColor
        panel.contentView = hostingView
        setupLocalKeyMonitor()

        return panel
    }

    private func bringPanelToFront(_ panel: NSPanel) {
        NSApp.activate(ignoringOtherApps: true)
        panel.orderFrontRegardless()
        panel.makeKeyAndOrderFront(nil)
    }

    private func setupLocalKeyMonitor() {
        if let localKeyMonitor {
            NSEvent.removeMonitor(localKeyMonitor)
            self.localKeyMonitor = nil
        }

        localKeyMonitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown]) { [weak self] event -> NSEvent? in
            guard let self,
                  let panel,
                  panel.isVisible,
                  NSApp.keyWindow === panel else {
                return event
            }

            let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
            if flags == .command, event.charactersIgnoringModifiers?.lowercased() == "o" {
                NotificationCenter.default.post(name: .traceOpenMempool, object: nil)
                return nil
            }
            if flags == .command, event.charactersIgnoringModifiers?.lowercased() == "p" {
                viewModel.pinned.toggle()
                return nil
            }
            if flags == .command, event.charactersIgnoringModifiers == "," {
                NotificationCenter.default.post(name: .traceOpenSettings, object: nil)
                return nil
            }
            if flags == .command, event.charactersIgnoringModifiers?.lowercased() == "w" {
                if viewModel.previewImagePath != nil {
                    viewModel.previewImagePath = nil
                    return nil
                }
                if let editor = panel.firstResponder as? NSTextView, editor.hasMarkedText() { return event }
                hide()
                return nil
            }
            if flags == .command,
               let key = event.charactersIgnoringModifiers,
               let section = selectSection(forShortcutKey: key) {
                viewModel.selectedSection = section
                return nil
            }
            if event.keyCode == UInt16(kVK_Escape) {
                if viewModel.previewImagePath != nil {
                    viewModel.previewImagePath = nil
                    return nil
                }
                if let editor = panel.firstResponder as? NSTextView, editor.hasMarkedText() { return event }
                hide()
                return nil
            }

            if (event.keyCode == UInt16(kVK_Return) || event.keyCode == UInt16(kVK_ANSI_KeypadEnter)), flags == .command {
                saveCurrentNote()
                return nil
            }
            if event.keyCode == UInt16(kVK_UpArrow), flags.isEmpty {
                if let editor = panel.firstResponder as? NSTextView, editor.hasMarkedText() { return event }
                if recallLastSentTextIfEmpty() {
                    return nil
                }
            }
            return event
        }
    }

    private func applySavedFrameIfNeeded(on panel: NSPanel) {
        if let savedFrame = settings.savedPanelFrame() {
            panel.setFrame(validatedFrame(savedFrame), display: false)
            return
        }

        if let visibleFrame = NSScreen.main?.visibleFrame ?? NSScreen.screens.first?.visibleFrame {
            panel.setFrame(frameByCentering(panel.frame, in: visibleFrame), display: false)
        } else {
            panel.center()
        }
    }

    private func rememberFrontmostApplicationBeforeShowing() {
        guard let frontmostApplication = NSWorkspace.shared.frontmostApplication else {
            previousFrontmostApplication = nil
            return
        }

        if frontmostApplication.processIdentifier == ProcessInfo.processInfo.processIdentifier {
            previousFrontmostApplication = nil
            return
        }

        previousFrontmostApplication = frontmostApplication
    }

    private func restorePreviousFrontmostApplicationIfNeeded(after delay: TimeInterval = 0) {
        guard let previousFrontmostApplication else { return }
        self.previousFrontmostApplication = nil

        let restore = {
            _ = previousFrontmostApplication.activate(options: [.activateIgnoringOtherApps])
        }

        if delay > 0 {
            DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: restore)
        } else {
            restore()
        }
    }

    private func validatedFrame(_ frame: NSRect) -> NSRect {
        var validatedFrame = frame.standardized
        validatedFrame.size.width = max(validatedFrame.size.width, minimumPanelSize.width)
        validatedFrame.size.height = max(validatedFrame.size.height, minimumPanelSize.height)

        let visibleFrames = NSScreen.screens.map(\.visibleFrame)
        guard !visibleFrames.isEmpty else { return validatedFrame }

        if let bestVisibleFrame = bestVisibleFrame(for: validatedFrame, in: visibleFrames) {
            return frameByClamping(validatedFrame, to: bestVisibleFrame)
        }

        let fallbackVisibleFrame = NSScreen.main?.visibleFrame ?? visibleFrames[0]
        return frameByCentering(validatedFrame, in: fallbackVisibleFrame)
    }

    private func bestVisibleFrame(for frame: NSRect, in visibleFrames: [NSRect]) -> NSRect? {
        var bestVisibleFrame: NSRect?
        var bestIntersectionArea: CGFloat = 0

        for visibleFrame in visibleFrames {
            let area = intersectionArea(frame, visibleFrame)
            if area > bestIntersectionArea {
                bestIntersectionArea = area
                bestVisibleFrame = visibleFrame
            }
        }

        return bestIntersectionArea > 0 ? bestVisibleFrame : nil
    }

    private func frameByClamping(_ frame: NSRect, to bounds: NSRect) -> NSRect {
        var clampedFrame = frame
        clampedFrame.size.width = min(clampedFrame.size.width, bounds.width)
        clampedFrame.size.height = min(clampedFrame.size.height, bounds.height)

        clampedFrame.origin.x = min(max(clampedFrame.origin.x, bounds.minX), bounds.maxX - clampedFrame.width)
        clampedFrame.origin.y = min(max(clampedFrame.origin.y, bounds.minY), bounds.maxY - clampedFrame.height)

        return clampedFrame
    }

    private func frameByCentering(_ frame: NSRect, in bounds: NSRect) -> NSRect {
        var centeredFrame = frame
        centeredFrame.size.width = min(centeredFrame.size.width, bounds.width)
        centeredFrame.size.height = min(centeredFrame.size.height, bounds.height)

        centeredFrame.origin.x = bounds.midX - centeredFrame.width / 2
        centeredFrame.origin.y = bounds.midY - centeredFrame.height / 2

        return centeredFrame
    }

    private func intersectionArea(_ lhs: NSRect, _ rhs: NSRect) -> CGFloat {
        let intersection = lhs.intersection(rhs)
        guard !intersection.isNull else { return 0 }
        return intersection.width * intersection.height
    }

    func saveCurrentNote() {
        guard !viewModel.isSending else { return }
        viewModel.errorMessage = nil

        // Flush any in-progress IME composition before reading text.
        panel?.makeFirstResponder(nil)

        let trimmedText = viewModel.text.trimmingCharacters(in: .whitespacesAndNewlines)

        guard !trimmedText.isEmpty else {
            viewModel.showToast(L10n.emptyNotSaved(settings.appLanguage))
            NotificationCenter.default.post(name: .traceFocusInput, object: nil)
            return
        }

        if let issue = settings.vaultPathValidationIssue {
            viewModel.errorMessage = issue.message(for: settings.appLanguage)
            NotificationCenter.default.post(name: .traceFocusInput, object: nil)
            return
        }

        viewModel.isSending = true
        do {
            let savedAt = Date()
            let destination = try destinationURL(at: savedAt)
            let activeSection = settings.section(at: viewModel.selectedSection.index) ?? settings.sections.first
            try writer.saveCapture(text: trimmedText, to: activeSection, now: savedAt)
            viewModel.lastSavedURL = destination
            viewModel.lastSentText = trimmedText

            // Clear only the text that was just written. Feedback must not clear a later draft.
            viewModel.resetInput()
            if let activeSection {
                viewModel.showToast(L10n.savedToSection(activeSection.title, settings.appLanguage))
            }

            viewModel.beginSendAnimation { [weak self] in
                guard let self else { return }
                if self.viewModel.pinned || !self.viewModel.text.isEmpty {
                    NotificationCenter.default.post(name: .traceFocusInput, object: nil)
                } else {
                    self.hide(restoreDelay: 0.08)
                }
            }
        } catch {
            viewModel.isSending = false
            showError(error.localizedDescription)
        }
    }

    @discardableResult
    func recallLastSentTextIfEmpty() -> Bool {
        guard !viewModel.isSending,
              viewModel.text.isEmpty,
              let previous = viewModel.lastSentText,
              !previous.isEmpty else {
            return false
        }
        viewModel.text = previous
        viewModel.showToast(L10n.recalledLastEntry(settings.appLanguage))
        NotificationCenter.default.post(name: .traceFocusInput, object: nil)
        return true
    }

    func removeOrphanedPastedImage(at path: String, fileManager: FileManager = .default) {
        let trimmedVault = settings.vaultPath.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedVault.isEmpty, settings.hasValidVaultPath else { return }

        let vaultURL = URL(fileURLWithPath: trimmedVault, isDirectory: true)
            .standardizedFileURL.resolvingSymlinksInPath()
        let fileURL = URL(fileURLWithPath: path, isDirectory: false)
            .standardizedFileURL.resolvingSymlinksInPath()

        guard fileURL.isInside(vaultURL),
              fileURL.path != vaultURL.path,
              fileURL.pathExtension.lowercased() == "png",
              fileURL.lastPathComponent.hasPrefix("trace-") else {
            return
        }

        var isDir: ObjCBool = false
        guard fileManager.fileExists(atPath: fileURL.path, isDirectory: &isDir),
              !isDir.boolValue else {
            return
        }

        try? fileManager.removeItem(at: fileURL)

        let parent = fileURL.deletingLastPathComponent().standardizedFileURL.resolvingSymlinksInPath()
        if parent.isInside(vaultURL),
           parent.path != vaultURL.path,
           (try? fileManager.contentsOfDirectory(atPath: parent.path).isEmpty) == true {
            try? fileManager.removeItem(at: parent)
        }
    }

    private func showError(_ message: String) {
        viewModel.errorMessage = message
        NotificationCenter.default.post(name: .traceFocusInput, object: nil)
    }

    private func markdownForPastedImages(_ images: [NSImage]) -> [String] {
        var markdowns: [String] = []
        var lastError: Error?

        for image in images {
            do {
                let markdown = try clipboardImageWriter.saveFromPasteboardImage(image)
                markdowns.append(markdown)
                if let absolutePath = absolutePath(forMarkdownImage: markdown) {
                    viewModel.pastedImagePaths.append(absolutePath)
                    viewModel.pastedImageMarkdowns.append(markdown)
                }
            } catch {
                lastError = error
            }
        }

        if markdowns.isEmpty {
            if let lastError {
                showError(lastError.localizedDescription)
            } else {
                viewModel.showToast(L10n.imagePasteFailed(settings.appLanguage))
            }
        } else {
            let count = markdowns.count
            if count == 1 {
                viewModel.showToast(L10n.imagePastedOne(settings.appLanguage))
            } else {
                viewModel.showToast(L10n.imagePastedMultiple(count, settings.appLanguage))
            }
        }

        return markdowns
    }

    private func absolutePath(forMarkdownImage markdown: String) -> String? {
        guard let openParen = markdown.firstIndex(of: "("),
              let closeParen = markdown.lastIndex(of: ")"),
              openParen < closeParen else { return nil }

        var relativePath = String(markdown[markdown.index(after: openParen)..<closeParen])
        if relativePath.hasPrefix("<"), relativePath.hasSuffix(">"), relativePath.count >= 2 {
            relativePath = String(relativePath.dropFirst().dropLast())
        }

        if let dailyNoteDir = try? writer.dailyNoteFileURL(for: viewModel.currentDate).deletingLastPathComponent() {
            return dailyNoteDir.appendingPathComponent(relativePath, isDirectory: false).standardizedFileURL.path
        }

        let vaultPath = settings.vaultPath.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !vaultPath.isEmpty else { return nil }

        let trimmedDaily = settings.dailyFolderName.trimmingCharacters(in: .whitespacesAndNewlines)
        var url = URL(fileURLWithPath: vaultPath, isDirectory: true)
        if !trimmedDaily.isEmpty {
            url = url.appendingPathComponent(trimmedDaily, isDirectory: true)
        }
        return url.appendingPathComponent(relativePath, isDirectory: false).standardizedFileURL.path
    }

    private func bindPinnedBehavior() {
        viewModel.$pinned
            .receive(on: RunLoop.main)
            .sink { [weak self] pinned in
                self?.panel?.hidesOnDeactivate = !pinned
            }
            .store(in: &cancellables)
    }

    private func bindDraftState() {
        viewModel.$text
            .dropFirst()
            .removeDuplicates()
            .sink { [weak self] text in
                self?.settings.draftText = text
            }
            .store(in: &cancellables)
    }

    private func bindSectionState() {
        viewModel.$selectedSection
            .dropFirst()
            .removeDuplicates()
            .sink { [weak self] section in
                self?.settings.lastUsedSectionIndex = section.index
            }
            .store(in: &cancellables)

        settings.$sectionTitles
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in
                guard let self else { return }
                self.viewModel.syncSelectedSection(with: self.settings.sections)
            }
            .store(in: &cancellables)
    }

    private func selectSection(forShortcutKey key: String) -> NoteSection? {
        guard let number = Int(key), (1...NoteSection.maximumCount).contains(number) else {
            return nil
        }
        return settings.section(at: number - 1)
    }

    private func bindThemeAppearance() {
        settings.$appThemePreset
            .dropFirst()
            .receive(on: RunLoop.main)
            .sink { [weak self] preset in
                self?.panel?.appearance = NSAppearance(named: preset == .dark ? .darkAqua : .aqua)
            }
            .store(in: &cancellables)
    }

    private func bindLanguageState() {
        settings.$appLanguage
            .dropFirst()
            .receive(on: RunLoop.main)
            .sink { [weak self] lang in
                guard let self, self.viewModel.errorMessage != nil else { return }
                self.viewModel.errorMessage = self.settings.vaultPathValidationIssue?.message(for: lang)
            }
            .store(in: &cancellables)
    }

    private func bindDayChange() {
        NotificationCenter.default.publisher(for: .NSCalendarDayChanged)
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in
                self?.viewModel.currentDate = Date()
            }
            .store(in: &cancellables)
    }

    private func destinationURL(at date: Date = Date()) throws -> URL {
        try writer.dailyNoteFileURL(for: date)
    }

    func windowDidMove(_ notification: Notification) {
        guard let panel else { return }
        settings.savePanelFrame(panel.frame)
    }

    func windowDidEndLiveResize(_ notification: Notification) {
        guard let panel else { return }
        panel.invalidateShadow()
        settings.savePanelFrame(panel.frame)
    }
}
