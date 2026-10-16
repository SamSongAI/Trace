import AppKit
import Carbon
import Luminare
import SwiftUI

private typealias SettingsPalette = TraceTheme.SettingsPalette

enum SettingsPage: CaseIterable, Identifiable {
    case general
    case notes
    case shortcuts
    case assistant

    var id: Self { self }

    var title: String {
        switch self {
        case .general: return L10n.settingsGeneral
        case .notes: return L10n.settingsNotes
        case .shortcuts: return L10n.shortcuts
        case .assistant: return L10n.ai
        }
    }

    var summary: String {
        switch self {
        case .general: return L10n.settingsGeneralSummary
        case .notes: return L10n.settingsNotesSummary
        case .shortcuts: return L10n.settingsShortcutsSummary
        case .assistant: return L10n.settingsAISummary
        }
    }

    var icon: String {
        switch self {
        case .general: return "slider.horizontal.3"
        case .notes: return "doc.text"
        case .shortcuts: return "keyboard"
        case .assistant: return "sparkles"
        }
    }
}

final class SettingsNavigation: ObservableObject {
    @Published var selectedPage: SettingsPage = .notes
}

private enum ShortcutTarget {
    case create
    case send
    case append
    case toggleWriteMode

    var name: String {
        switch self {
        case .create: return L10n.shortcutCreate
        case .send: return L10n.shortcutSend
        case .append: return L10n.shortcutAppend
        case .toggleWriteMode: return L10n.shortcutToggleMode
        }
    }

    var category: String? {
        switch self {
        case .create: return L10n.shortcutCategoryGlobal
        case .send, .append: return L10n.shortcutCategoryPanel
        case .toggleWriteMode: return L10n.shortcutCategoryPanel
        }
    }
}

// MARK: - Row

private struct SettingRow<Content: View>: View {
    let label: String
    let hint: String?
    let palette: SettingsPalette
    @ViewBuilder var content: Content

    init(
        label: String,
        hint: String? = nil,
        palette: SettingsPalette,
        @ViewBuilder content: () -> Content
    ) {
        self.label = label
        self.hint = hint
        self.palette = palette
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            VStack(alignment: .leading, spacing: 3) {
                Text(label)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(palette.rowLabel)

                if let hint {
                    Text(hint)
                        .font(.system(size: 11))
                        .foregroundStyle(palette.mutedText)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }

            content
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

// MARK: - Theme Preview

private struct ThemePresetTile: View {
    let preset: AppThemePreset
    let isSelected: Bool
    let action: () -> Void

    private var previewTheme: TraceTheme { preset.theme }
    private var palette: SettingsPalette { previewTheme.settings }

    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 8) {
                    Image(systemName: preset.iconName)
                        .foregroundStyle(palette.accentStrong)
                    Text(preset.title)
                        .foregroundStyle(palette.sectionTitle)
                    Spacer(minLength: 4)
                    Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                        .foregroundStyle(isSelected ? palette.accentStrong : palette.cardBorder)
                }
                .font(.system(size: 13, weight: .semibold))

                HStack(spacing: 5) {
                    ForEach(Array(previewTheme.previewSwatches.enumerated()), id: \.offset) { _, swatch in
                        RoundedRectangle(cornerRadius: 4)
                            .fill(swatch)
                            .frame(height: 18)
                    }
                }
            }
            .padding(14)
            .background(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(palette.cardBackground)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .stroke(isSelected ? palette.accent : palette.cardBorder, lineWidth: isSelected ? 1.5 : 1)
            )
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
        .help(preset.summary)
    }
}

// MARK: - Write Mode Tile (compact)

private struct WriteModeTile: View {
    let mode: NoteWriteMode
    let isSelected: Bool
    let palette: SettingsPalette
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 10) {
                Image(systemName: mode.iconName)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(isSelected ? palette.primaryButtonText : palette.accent)
                    .frame(width: 28, height: 28)
                    .background(
                        RoundedRectangle(cornerRadius: 7, style: .continuous)
                            .fill(isSelected ? palette.accentStrong : palette.chipBackground)
                    )

                VStack(alignment: .leading, spacing: 1) {
                    Text(mode.compactTitle)
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(palette.sectionTitle)

                    Text(mode.destinationTitle)
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(palette.mutedText)
                }

                Spacer(minLength: 4)

                Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                    .font(.system(size: 14, weight: .medium))
                    .foregroundStyle(isSelected ? palette.accentStrong : palette.cardBorder)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
            .background(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(palette.cardBackground)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .stroke(isSelected ? palette.accent : palette.cardBorder, lineWidth: isSelected ? 1.5 : 1)
            )
        }
        .buttonStyle(.plain)
    }
}

// MARK: - Main View

struct SettingsView: View {
    @ObservedObject var settings: AppSettings
    @ObservedObject var navigation: SettingsNavigation
    @State private var recordingTarget: ShortcutTarget?
    @State private var keyRecorderMonitor: Any?
    @State private var shortcutRecorderMessage: String?

    init(settings: AppSettings, navigation: SettingsNavigation = SettingsNavigation()) {
        self.settings = settings
        self.navigation = navigation
    }

    private var palette: SettingsPalette {
        settings.appTheme.settings
    }

    private var modeToggleLabel: String {
        KeyboardShortcut(
            keyCode: settings.modeToggleKeyCode,
            modifiers: settings.modeToggleModifiers
        ).displayLabel
    }

    private var shellBackground: some View {
        palette.shellMiddle.ignoresSafeArea()
    }

    var body: some View {
        HStack(spacing: 0) {
            sidebar
            Rectangle()
                .fill(palette.cardBorder)
                .frame(width: 1)

            VStack(alignment: .leading, spacing: 0) {
                pageHeader

                // Preserve each page's drafts and scroll position while navigating.
                ZStack {
                    ForEach(SettingsPage.allCases) { page in
                        ScrollView {
                            VStack(alignment: .leading, spacing: 22) {
                                pageContent(for: page)
                            }
                            .frame(maxWidth: 760, alignment: .leading)
                            .frame(maxWidth: .infinity)
                            .padding(.horizontal, 28)
                            .padding(.top, 4)
                            .padding(.bottom, 28)
                        }
                        .opacity(navigation.selectedPage == page ? 1 : 0)
                        .allowsHitTesting(navigation.selectedPage == page)
                        .disabled(navigation.selectedPage != page)
                        .accessibilityHidden(navigation.selectedPage != page)
                    }
                }
            }
        }
        .background(shellBackground)
        .preferredColorScheme(settings.appThemePreset == .dark ? .dark : .light)
        .frame(minWidth: 860, minHeight: 620)
        .onChange(of: navigation.selectedPage) { _ in
            stopRecording()
        }
        .onDisappear {
            stopRecording(clearMessage: false)
        }
    }

    private var sidebar: some View {
        VStack(alignment: .leading, spacing: 24) {
            HStack(spacing: 10) {
                Image(systemName: "square.and.pencil")
                    .font(.system(size: 21, weight: .medium))
                Text("Trace")
                    .font(.system(size: 22, weight: .semibold))
            }
            .foregroundStyle(palette.headerTitle)
            .padding(.horizontal, 12)

            VStack(alignment: .leading, spacing: 7) {
                Text(L10n.settingsTooltip)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(palette.mutedText)
                    .padding(.horizontal, 12)
                    .padding(.bottom, 2)

                ForEach(SettingsPage.allCases) { page in
                    TraceSettingsNavigationButton(
                        title: page.title,
                        icon: page.icon,
                        isSelected: navigation.selectedPage == page,
                        palette: palette
                    ) {
                        guard navigation.selectedPage != page else { return }
                        NSApp.keyWindow?.makeFirstResponder(nil)
                        stopRecording()
                        navigation.selectedPage = page
                    }
                }
            }

            Spacer()

            VStack(alignment: .leading, spacing: 6) {
                Text(L10n.localMarkdown)
                    .font(.system(size: 10, weight: .medium))
                Text("Trace v\(BrandAssets.version)")
                    .font(.system(size: 10))
            }
            .foregroundStyle(palette.mutedText)
            .padding(.horizontal, 12)
        }
        .padding(.horizontal, 14)
        .padding(.top, 28)
        .padding(.bottom, 22)
        .frame(width: 180)
        .background(palette.shellPanel)
    }

    private var pageHeader: some View {
        VStack(alignment: .leading, spacing: 7) {
            Text(navigation.selectedPage.title)
                .font(.system(size: 25, weight: .semibold))
                .foregroundStyle(palette.headerTitle)
            Text(navigation.selectedPage.summary)
                .font(.system(size: 12))
                .foregroundStyle(palette.headerSubtitle)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 28)
        .padding(.top, 26)
        .padding(.bottom, 24)
    }

    @ViewBuilder
    private func pageContent(for page: SettingsPage) -> some View {
        switch page {
        case .general:
            languageSection
            themeSection
            systemSection
        case .notes:
            storageSection
            noteStyleSection
            quickSectionsSection
            threadSection
        case .shortcuts:
            shortcutsSection
        case .assistant:
            assistantSection
        }
    }

    @ViewBuilder
    private var languageSection: some View {
        TraceSettingsSection(title: L10n.language, palette: palette) {
            HStack(spacing: 8) {
                ForEach(AppLanguage.allCases) { lang in
                    Button {
                        settings.language = lang
                    } label: {
                        HStack(spacing: 8) {
                            Text(lang.displayName)
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundStyle(palette.sectionTitle)

                            Spacer(minLength: 4)

                            Image(systemName: settings.language == lang ? "checkmark.circle.fill" : "circle")
                                .font(.system(size: 14, weight: .medium))
                                .foregroundStyle(settings.language == lang ? palette.accentStrong : palette.cardBorder)
                        }
                        .padding(.horizontal, 12)
                        .padding(.vertical, 10)
                        .background(
                            RoundedRectangle(cornerRadius: 10, style: .continuous)
                                .fill(palette.cardBackground)
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 10, style: .continuous)
                                .stroke(settings.language == lang ? palette.accent : palette.cardBorder, lineWidth: settings.language == lang ? 1.5 : 1)
                        )
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    @ViewBuilder
    private var themeSection: some View {
        TraceSettingsSection(title: L10n.theme, palette: palette) {
            LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 10) {
                ForEach(AppThemePreset.allCases) { preset in
                    ThemePresetTile(
                        preset: preset,
                        isSelected: settings.appThemePreset == preset
                    ) {
                        settings.appThemePreset = preset
                    }
                }
            }
        }
    }

    @ViewBuilder
    private var storageSection: some View {
        TraceSettingsSection(title: L10n.storage, palette: palette) {
            VStack(spacing: 12) {
                SettingRow(label: L10n.writeMode, palette: palette) {
                    HStack(spacing: 8) {
                        ForEach(NoteWriteMode.allCases.filter { $0 != .agent }) { mode in
                            WriteModeTile(
                                mode: mode,
                                isSelected: settings.noteWriteMode == mode,
                                palette: palette
                            ) {
                                settings.noteWriteMode = mode
                            }
                        }
                    }
                }

                if settings.noteWriteMode == .dimension {
                    SettingRow(label: L10n.vault, hint: L10n.vaultHintDimension, palette: palette) {
                        VStack(alignment: .leading, spacing: 6) {
                            HStack(spacing: 8) {
                                SettingsPathField(path: $settings.vaultPath, palette: palette)

                                Button(L10n.browse) {
                                    chooseFolderPath(binding: $settings.vaultPath)
                                }
                                .buttonStyle(TraceSettingsButtonStyle(.primary, palette: palette))
                            }

                            if let issue = settings.vaultPathValidationIssue {
                                Text(issue.message)
                                    .font(.system(size: 11, weight: .medium))
                                    .foregroundStyle(palette.warningText)
                            }
                        }
                    }

                    HStack(alignment: .top, spacing: 14) {
                        SettingRow(label: L10n.dailyFolder, hint: L10n.dailyFolderHint, palette: palette) {
                            TextField("Daily", text: $settings.dailyFolderName)
                                .textFieldStyle(.plain)
                                .settingsFieldChrome(palette)
                        }

                        SettingRow(label: L10n.imageAssetsFolder, hint: L10n.imageAssetsFolderHint, palette: palette) {
                            TextField("assets", text: $settings.imageAssetsFolderName)
                                .textFieldStyle(.plain)
                                .settingsFieldChrome(palette)
                        }
                    }
                }
            }
        }
    }

    @ViewBuilder
    private var noteStyleSection: some View {
        if settings.noteWriteMode == .dimension {
            TraceSettingsSection(title: L10n.noteAppearance, palette: palette) {
                VStack(alignment: .leading, spacing: 16) {
                    SettingRow(label: L10n.fileNameFormat, palette: palette) {
                        SettingsMenuPicker(
                            title: L10n.fileNameFormat,
                            selection: dailyFileDateFormatBinding,
                            options: DailyFileDateFormat.allCases.map { ($0, $0.title) },
                            palette: palette
                        )
                    }

                    SettingRow(label: L10n.entryFormat, hint: L10n.entryFormatHint, palette: palette) {
                        SettingsMenuPicker(
                            title: L10n.entryFormat,
                            selection: $settings.dailyEntryThemePreset,
                            options: [DailyEntryThemePreset.plainTextTimestamp, .markdownQuote, .codeBlockClassic].map { ($0, $0.title) },
                            palette: palette
                        )

                        EntryStylePreview(preset: settings.dailyEntryThemePreset, palette: palette)
                    }
                }
            }
        }
    }

    @ViewBuilder
    private var quickSectionsSection: some View {
        if settings.noteWriteMode == .dimension {
            TraceSettingsSection(title: L10n.quickSections, palette: palette) {
                VStack(alignment: .leading, spacing: 8) {
                    ForEach(settings.sections) { section in
                        SectionTitleRow(
                            section: section,
                            settings: settings,
                            palette: palette
                        )
                    }

                    HStack {
                        Button {
                            settings.addSection()
                        } label: {
                            Label(L10n.addSection, systemImage: "plus")
                        }
                        .buttonStyle(TraceSettingsButtonStyle(.secondary, palette: palette))
                        .disabled(!settings.canAddSection)

                        Spacer()

                        Button(L10n.save) {
                            // Resign first responder to commit all pending drafts
                            NSApp.keyWindow?.makeFirstResponder(nil)
                        }
                        .buttonStyle(TraceSettingsButtonStyle(.primary, palette: palette))
                    }
                }
            }
        }
    }

    @ViewBuilder
    private var threadSection: some View {
        if settings.noteWriteMode == .thread {
            TraceSettingsSection(title: L10n.threadManagement, palette: palette) {
                VStack(alignment: .leading, spacing: 8) {
                    // Column headers
                    HStack(spacing: 8) {
                        Text(L10n.threadName)
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(palette.mutedText)
                            .frame(width: 100, alignment: .leading)

                        Text(L10n.folderPath)
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(palette.mutedText)
                            .frame(minWidth: 200, maxWidth: .infinity, alignment: .leading)

                        Text(L10n.fileName)
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(palette.mutedText)
                            .frame(width: 120, alignment: .leading)

                        // Delete button placeholder
                        Color.clear
                            .frame(width: 28)
                    }
                    .padding(.bottom, 4)

                    ForEach(settings.threadConfigs.sorted(by: { $0.order < $1.order })) { thread in
                        ThreadConfigRow(
                            thread: thread,
                            settings: settings,
                            palette: palette
                        )
                    }

                    HStack {
                        Button {
                            settings.addThread()
                        } label: {
                            Label(L10n.addThread, systemImage: "plus")
                        }
                        .buttonStyle(TraceSettingsButtonStyle(.secondary, palette: palette))
                        .disabled(!settings.canAddThread)

                        Spacer()

                        Button(L10n.save) {
                            NSApp.keyWindow?.makeFirstResponder(nil)
                        }
                        .buttonStyle(TraceSettingsButtonStyle(.primary, palette: palette))
                    }
                }
            }
        }
    }

    @ViewBuilder
    private var shortcutsSection: some View {
        TraceSettingsSection(title: L10n.shortcuts, palette: palette) {
            VStack(spacing: 4) {
                shortcutRow(for: .create)
                shortcutRow(for: .send)
                shortcutRow(for: .append)
                shortcutRow(for: .toggleWriteMode)

                Divider().overlay(palette.mutedText.opacity(0.15)).padding(.vertical, 8)

                fixedShortcutRow("Esc", L10n.shortcutClosePanel)
                fixedShortcutRow("⌘P", L10n.shortcutPinPanel)
                fixedShortcutRow("⌘1–9", L10n.shortcutSwitchSection)

                if let shortcutRecorderMessage {
                    Text(shortcutRecorderMessage)
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(palette.warningText)
                        .padding(.top, 6)
                }
            }
        }
    }

    @ViewBuilder
    private var assistantSection: some View {
        TraceSettingsSection(title: L10n.aiSettings, palette: palette) {
            VStack(spacing: 12) {
                LuminareToggle(isOn: $settings.aiEnabled) {
                    Text(L10n.aiEnable)
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(palette.sectionTitle)
                }
                .luminareSectionHorizontalPadding(0)
                .luminareComposeControlSize(.regular)
                .luminareMinHeight(30)
                .tint(palette.accent)

                if settings.aiEnabled {
                    SettingRow(label: L10n.aiApiKey, hint: L10n.aiApiKeyHint, palette: palette) {
                        SecureField("sk-...", text: $settings.aiApiKey)
                            .textFieldStyle(.plain)
                            .settingsFieldChrome(palette)
                    }
                }
            }
        }
    }

    @ViewBuilder
    private var systemSection: some View {
        TraceSettingsSection(title: L10n.system, palette: palette) {
            VStack(spacing: 12) {
                LuminareToggle(isOn: $settings.launchAtLogin) {
                    Text(L10n.launchAtLogin)
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(palette.sectionTitle)
                }
                .luminareSectionHorizontalPadding(0)
                .luminareComposeControlSize(.regular)
                .luminareMinHeight(30)
                .tint(palette.accent)
            }
        }
    }

    // MARK: - Shortcut Recorder

    @ViewBuilder
    private func shortcutRow(for target: ShortcutTarget) -> some View {
        let currentShortcut = shortcut(for: target)
        let isRecording = recordingTarget == target

        HStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 2) {
                if let category = target.category {
                    Text(category)
                        .font(.system(size: 9, weight: .medium))
                        .foregroundStyle(palette.mutedText)
                }
                Text(target.name)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(palette.sectionTitle)
            }
            .frame(width: 100, alignment: .leading)

            Text(isRecording ? L10n.recording : currentShortcut.displayLabel)
                .font(.system(size: 12, weight: .semibold, design: .monospaced))
                .foregroundStyle(isRecording ? palette.accent : palette.chipText)
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .background(
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .fill(isRecording ? palette.accent.opacity(0.12) : palette.chipBackground)
                )

            Spacer()

            if isRecording {
                Button(L10n.cancel) { stopRecording() }
                    .font(.system(size: 11, weight: .medium))
                    .buttonStyle(.plain)
                    .foregroundStyle(palette.mutedText)
            } else {
                Button(L10n.edit) { toggleRecording(for: target) }
                    .font(.system(size: 11, weight: .medium))
                    .buttonStyle(.plain)
                    .foregroundStyle(palette.accent)
            }
        }
        .padding(.vertical, 10)
    }

    @ViewBuilder
    private func fixedShortcutRow(_ key: String, _ label: String) -> some View {
        HStack(spacing: 0) {
            Text(label)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(palette.mutedText)
                .frame(width: 100, alignment: .leading)

            Text(key)
                .font(.system(size: 12, weight: .semibold, design: .monospaced))
                .foregroundStyle(palette.mutedText.opacity(0.7))
                .padding(.horizontal, 8)
                .padding(.vertical, 4)

            Spacer()
        }
        .padding(.vertical, 6)
    }

    // MARK: - Logic

    private func shortcut(for target: ShortcutTarget) -> KeyboardShortcut {
        switch target {
        case .create:
            return KeyboardShortcut(keyCode: settings.hotKeyCode, modifiers: settings.hotKeyModifiers)
        case .send:
            return KeyboardShortcut(keyCode: settings.sendNoteKeyCode, modifiers: settings.sendNoteModifiers)
        case .append:
            return KeyboardShortcut(keyCode: settings.appendNoteKeyCode, modifiers: settings.appendNoteModifiers)
        case .toggleWriteMode:
            return KeyboardShortcut(keyCode: settings.modeToggleKeyCode, modifiers: settings.modeToggleModifiers)
        }
    }

    private func setShortcut(_ shortcut: KeyboardShortcut, for target: ShortcutTarget) {
        switch target {
        case .create:
            settings.hotKeyCode = shortcut.keyCode
            settings.hotKeyModifiers = shortcut.modifiers
        case .send:
            settings.sendNoteKeyCode = shortcut.keyCode
            settings.sendNoteModifiers = shortcut.modifiers
        case .append:
            settings.appendNoteKeyCode = shortcut.keyCode
            settings.appendNoteModifiers = shortcut.modifiers
        case .toggleWriteMode:
            settings.modeToggleKeyCode = shortcut.keyCode
            settings.modeToggleModifiers = shortcut.modifiers
        }
    }

    private func toggleRecording(for target: ShortcutTarget) {
        shortcutRecorderMessage = nil

        if recordingTarget == target {
            stopRecording()
            return
        }

        recordingTarget = target
        installKeyRecorderMonitorIfNeeded()
    }

    private func stopRecording(clearMessage: Bool = true) {
        if let keyRecorderMonitor {
            NSEvent.removeMonitor(keyRecorderMonitor)
            self.keyRecorderMonitor = nil
        }
        recordingTarget = nil
        if clearMessage {
            shortcutRecorderMessage = nil
        }
    }

    private func installKeyRecorderMonitorIfNeeded() {
        guard keyRecorderMonitor == nil else { return }

        keyRecorderMonitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown]) { event in
            guard let target = recordingTarget else {
                return event
            }

            if event.keyCode == UInt16(kVK_Escape) {
                stopRecording()
                return nil
            }

            let candidate = KeyboardShortcut.from(event: event)
            handleRecordedShortcut(candidate, for: target)
            return nil
        }
    }

    private func handleRecordedShortcut(_ candidate: KeyboardShortcut, for target: ShortcutTarget) {
        if !candidate.hasModifier {
            shortcutRecorderMessage = L10n.needModifierKey
            NSSound.beep()
            return
        }

        if candidate.keyCode == UInt32(kVK_Escape) {
            shortcutRecorderMessage = L10n.escReserved
            NSSound.beep()
            return
        }

        if target != .create && candidate.isReservedSectionSwitch {
            shortcutRecorderMessage = L10n.cmdNumberReserved
            NSSound.beep()
            return
        }

        if let conflict = conflictingShortcutTarget(for: candidate, excluding: target) {
            shortcutRecorderMessage = L10n.shortcutConflict(with: conflict.name)
            NSSound.beep()
            return
        }

        setShortcut(candidate, for: target)
        stopRecording()
    }

    private func conflictingShortcutTarget(for candidate: KeyboardShortcut, excluding current: ShortcutTarget) -> ShortcutTarget? {
        for target in [ShortcutTarget.create, .send, .append, .toggleWriteMode] where target != current {
            if shortcut(for: target) == candidate {
                return target
            }
        }
        return nil
    }

    private var dailyFileDateFormatBinding: Binding<DailyFileDateFormat> {
        Binding {
            DailyFileDateFormat.resolved(fromStored: settings.dailyFileDateFormat)
        } set: { newValue in
            settings.dailyFileDateFormat = newValue.rawValue
        }
    }

    private func chooseFolderPath(binding: Binding<String>) {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = false
        panel.prompt = L10n.chooseFolder

        if panel.runModal() == .OK {
            binding.wrappedValue = panel.url?.path ?? ""
        }
    }

}

// MARK: - Section Title Row (local-state editing to avoid mid-keystroke normalization)

private struct SectionTitleRow: View {
    let section: NoteSection
    @ObservedObject var settings: AppSettings
    let palette: SettingsPalette

    @State private var draft: String = ""
    @FocusState private var isFocused: Bool

    var body: some View {
        HStack(spacing: 8) {
            Text("\(section.displayIndex)")
                .font(.system(size: 11, weight: .bold, design: .monospaced))
                .foregroundStyle(palette.mutedText)
                .frame(width: 18)

            TextField(L10n.sectionName, text: $draft)
                .textFieldStyle(.plain)
                .settingsFieldChrome(palette)
                .focused($isFocused)
                .onSubmit { commitDraft() }
                .onChange(of: isFocused) { focused in
                    if !focused { commitDraft() }
                }

            Button {
                settings.removeSection(section)
            } label: {
                Image(systemName: "minus.circle.fill")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(settings.canRemoveSection ? palette.warningText : palette.mutedText)
            }
            .buttonStyle(.plain)
            .help(L10n.deleteSection)
            .disabled(!settings.canRemoveSection)
        }
        .onAppear { draft = settings.title(for: section) }
        .onChange(of: settings.sectionTitles) { _ in
            if !isFocused { draft = settings.title(for: section) }
        }
    }

    private func commitDraft() {
        let trimmed = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty {
            draft = settings.title(for: section)
        } else {
            settings.setTitle(trimmed, for: section)
            draft = settings.title(for: section)
        }
    }
}

// MARK: - Settings Field Chrome

private struct SettingsPathField: View {
    @Binding var path: String
    let palette: SettingsPalette
    @State private var draft = ""

    var body: some View {
        TextField("/Users/you/Notes", text: $draft)
            .textFieldStyle(.plain)
            .settingsFieldChrome(palette)
            .onAppear { draft = path }
            .onChange(of: draft) { newValue in
                if path != newValue { path = newValue }
            }
            .onChange(of: path) { newValue in
                if draft != newValue { draft = newValue }
            }
    }
}

private struct SettingsFieldChrome: ViewModifier {
    let palette: SettingsPalette

    func body(content: Content) -> some View {
        content
            .font(.system(size: 13, weight: .medium))
            .foregroundStyle(palette.fieldText)
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(palette.fieldBackground)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .stroke(palette.fieldBorder, lineWidth: 1)
            )
    }
}

private extension View {
    func settingsFieldChrome(_ palette: SettingsPalette) -> some View {
        modifier(SettingsFieldChrome(palette: palette))
    }
}

// MARK: - Settings Menu

private struct SettingsMenuPicker<T: Hashable>: View {
    let title: String
    @Binding var selection: T
    let options: [(value: T, label: String)]
    let palette: SettingsPalette

    var body: some View {
        NativeSettingsPopUp(title: title, selection: $selection, options: options, textColor: palette.fieldText)
            .frame(maxWidth: .infinity)
            .settingsFieldChrome(palette)
    }
}

private struct NativeSettingsPopUp<T: Hashable>: NSViewRepresentable {
    let title: String
    @Binding var selection: T
    let options: [(value: T, label: String)]
    let textColor: Color
    @Environment(\.colorScheme) private var colorScheme

    func makeNSView(context: Context) -> NSPopUpButton {
        let button = NSPopUpButton(frame: .zero, pullsDown: false)
        button.isBordered = false
        button.font = .systemFont(ofSize: 13, weight: .medium)
        button.setContentHuggingPriority(.defaultLow, for: .horizontal)
        button.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        button.target = context.coordinator
        button.action = #selector(Coordinator.selectionDidChange(_:))
        return button
    }

    func updateNSView(_ button: NSPopUpButton, context: Context) {
        context.coordinator.parent = self
        let labels = options.map(\.label)
        if button.itemTitles != labels {
            button.removeAllItems()
            button.addItems(withTitles: labels)
        }
        button.selectItem(at: options.firstIndex(where: { $0.value == selection }) ?? -1)
        button.contentTintColor = NSColor(textColor)
        button.appearance = NSAppearance(named: colorScheme == .dark ? .darkAqua : .aqua)
        button.setAccessibilityLabel(title)
    }

    func makeCoordinator() -> Coordinator {
        Coordinator(parent: self)
    }

    final class Coordinator: NSObject {
        var parent: NativeSettingsPopUp

        init(parent: NativeSettingsPopUp) {
            self.parent = parent
        }

        @objc func selectionDidChange(_ sender: NSPopUpButton) {
            let index = sender.indexOfSelectedItem
            guard parent.options.indices.contains(index) else { return }
            parent.selection = parent.options[index].value
        }
    }
}

private struct EntryStylePreview: View {
    let preset: DailyEntryThemePreset
    let palette: SettingsPalette

    private var timestamp: String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd HH:mm"
        return formatter.string(from: Date())
    }

    private var example: some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(L10n.entrySampleText)
                .foregroundStyle(palette.fieldText)
            Text(timestamp)
                .font(.system(size: 11, design: preset == .codeBlockClassic ? .monospaced : .default))
                .foregroundStyle(palette.mutedText)
        }
        .font(.system(size: 12, design: preset == .codeBlockClassic ? .monospaced : .default))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(preset.explanation)
                .font(.system(size: 11))
                .foregroundStyle(palette.mutedText)
                .fixedSize(horizontal: false, vertical: true)

            HStack(alignment: .top, spacing: 10) {
                if preset == .markdownQuote {
                    RoundedRectangle(cornerRadius: 1)
                        .fill(palette.accent.opacity(0.65))
                        .frame(width: 2)
                }
                example
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(12)
            .background(
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .fill(preset == .codeBlockClassic ? palette.chipBackground : palette.fieldBackground)
            )
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityElement(children: .combine)
            .accessibilityLabel(L10n.entryPreview)
            .accessibilityValue("\(L10n.entrySampleText)\n\(timestamp)")
        }
        .padding(.top, 4)
    }
}

// MARK: - Thread Config Row

// ThreadConfigRow is defined in ThreadConfigRow.swift
