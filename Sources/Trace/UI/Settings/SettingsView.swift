import AppKit
import Carbon
import SwiftUI

private enum SettingsTab: String, CaseIterable, Identifiable {
    case storage
    case sections
    case appearanceAndShortcuts

    var id: String { rawValue }

    func title(for lang: AppLanguage) -> String {
        switch self {
        case .storage:
            return L10n.pick(lang, zh: "存储", en: "Storage")
        case .sections:
            return L10n.pick(lang, zh: "分区", en: "Sections")
        case .appearanceAndShortcuts:
            return L10n.pick(lang, zh: "外观与快捷键", en: "Appearance & Keys")
        }
    }
}

struct SettingsView: View {
    @ObservedObject var settings: AppSettings
    let onApplyHotKey: (KeyboardShortcut) -> Bool

    @State private var selectedTab: SettingsTab = .storage
    @State private var isRecordingHotKey = false
    @State private var hotKeyMonitor: Any?
    @State private var hotKeyError: String?

    private var theme: TraceTheme.CapturePalette { settings.appTheme.capture }
    private var isDarkPreset: Bool { settings.appTheme.preset == .dark }
    private var lang: AppLanguage { settings.appLanguage }

    var body: some View {
        VStack(spacing: 0) {
            topChromeHeader

            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    switch selectedTab {
                    case .storage:
                        storageTabContent
                    case .sections:
                        sectionsTabContent
                    case .appearanceAndShortcuts:
                        appearanceAndShortcutsTabContent
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 22)
                .padding(.top, 10)
                .padding(.bottom, 24)
            }
        }
        .frame(minWidth: 500, minHeight: 520)
        .background(theme.panelBackground)
        .foregroundStyle(theme.textPrimary)
        .onChange(of: selectedTab) { _ in
            if isRecordingHotKey { stopRecordingHotKey() }
        }
        .onChange(of: settings.appLanguage) { _ in
            hotKeyError = nil
        }
        .onDisappear { stopRecordingHotKey() }
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.willCloseNotification)) { _ in
            if isRecordingHotKey { stopRecordingHotKey() }
        }
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didResignKeyNotification)) { _ in
            if isRecordingHotKey { stopRecordingHotKey() }
        }
    }

    // MARK: - Top Header & Tab Switcher

    private var topChromeHeader: some View {
        HStack(spacing: 12) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(BrandAssets.displayName)
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(theme.textPrimary)
                Text("v\(BrandAssets.version)")
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundStyle(theme.caption)
            }

            Spacer()

            HStack(spacing: 3) {
                ForEach(SettingsTab.allCases) { tab in
                    let active = selectedTab == tab
                    Button {
                        withAnimation(.easeOut(duration: 0.14)) {
                            selectedTab = tab
                        }
                    } label: {
                        Text(tab.title(for: lang))
                            .font(.system(size: 12, weight: active ? .medium : .regular))
                            .foregroundStyle(active ? theme.selectedText : theme.textSecondary)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 5)
                            .background(active ? theme.selectedSurface : Color.clear)
                            .clipShape(Capsule())
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(3)
            .background(theme.textPrimary.opacity(isDarkPreset ? 0.07 : 0.045))
            .clipShape(Capsule())
        }
        .padding(.horizontal, 22)
        .padding(.top, 8)
        .padding(.bottom, 10)
    }

    // MARK: - Tab 1: Storage

    private var storageTabContent: some View {
        let shortcutLabel = KeyboardShortcut(
            keyCode: settings.hotKeyCode,
            modifiers: settings.hotKeyModifiers
        ).displayLabel

        return VStack(alignment: .leading, spacing: 18) {
            if !settings.hasValidVaultPath {
                HStack(alignment: .top, spacing: 8) {
                    Image(systemName: "sparkles")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(theme.accentStrong)
                        .padding(.top, 1)
                    Text(
                        L10n.pick(
                            lang,
                            zh: "首次使用：先选择你的本地笔记库文件夹，配置完成后按 \(shortcutLabel) 即可随时记录。",
                            en: "First time here: select a local folder for your notes, then press \(shortcutLabel) anytime to capture."
                        )
                    )
                    .font(.system(size: 12))
                    .foregroundStyle(theme.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 10)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(theme.surface)
                .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .stroke(theme.border, lineWidth: 1)
                )
            }

            sectionCard(title: L10n.pick(lang, zh: "笔记库位置", en: "Notes Folder")) {
                VStack(alignment: .leading, spacing: 12) {
                    HStack(spacing: 8) {
                        Circle()
                            .fill(settings.hasValidVaultPath ? Color(hex: 0x2F855A) : theme.accentStrong)
                            .frame(width: 8, height: 8)

                        Text(
                            settings.hasVaultPath
                                ? settings.vaultPath
                                : L10n.pick(lang, zh: "尚未选择文件夹", en: "No folder selected")
                        )
                        .font(.system(size: 12))
                        .foregroundStyle(settings.hasVaultPath ? theme.textPrimary : theme.caption)
                        .lineLimit(1)
                        .truncationMode(.middle)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 8)
                    .background(theme.surface)
                    .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 7, style: .continuous)
                            .stroke(theme.border, lineWidth: 1)
                    )

                    HStack(spacing: 8) {
                        themedActionButton(
                            title: L10n.pick(lang, zh: "选择文件夹…", en: "Choose Folder…"),
                            systemImage: "folder",
                            prominent: true,
                            action: chooseVaultFolder
                        )

                        if settings.hasValidVaultPath {
                            themedActionButton(
                                title: L10n.pick(lang, zh: "在 Finder 中显示", en: "Show in Finder"),
                                systemImage: "arrow.up.forward.square",
                                prominent: false,
                                action: revealVaultInFinder
                            )
                        }

                        Spacer()
                    }

                    if let issue = settings.vaultPathValidationIssue {
                        Text(issue.message(for: lang))
                            .font(.system(size: 11.5))
                            .foregroundStyle(theme.accentStrong)
                    }
                }
            }

            sectionCard(title: L10n.pick(lang, zh: "目录与命名规则", en: "Folders & File Naming")) {
                VStack(alignment: .leading, spacing: 14) {
                    HStack(alignment: .top, spacing: 12) {
                        VStack(alignment: .leading, spacing: 6) {
                            Text(L10n.pick(lang, zh: "日记目录", en: "Daily Notes Folder"))
                                .font(.system(size: 12, weight: .medium))
                                .foregroundStyle(theme.textSecondary)
                            themedTextField(placeholder: "Daily", text: $settings.dailyFolderName)
                            Text(L10n.pick(lang, zh: "留空则直接写入笔记库根目录", en: "Leave empty to save in root folder"))
                                .font(.system(size: 11))
                                .foregroundStyle(theme.caption)
                        }

                        VStack(alignment: .leading, spacing: 6) {
                            Text(L10n.pick(lang, zh: "图片附件目录", en: "Attachments Folder"))
                                .font(.system(size: 12, weight: .medium))
                                .foregroundStyle(theme.textSecondary)
                            themedTextField(placeholder: "assets", text: $settings.imageAssetsFolderName)
                            Text(L10n.pick(lang, zh: "保存在日记目录下的子目录名", en: "Subfolder inside daily notes folder"))
                                .font(.system(size: 11))
                                .foregroundStyle(theme.caption)
                        }
                    }

                    Divider().overlay(theme.border)

                    HStack(alignment: .center, spacing: 12) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(L10n.pick(lang, zh: "文件名格式", en: "Filename Format"))
                                .font(.system(size: 12, weight: .medium))
                                .foregroundStyle(theme.textSecondary)
                            Text(L10n.pick(lang, zh: "按本地日期自动生成每日笔记文件", en: "Creates one Markdown file per local date"))
                                .font(.system(size: 11))
                                .foregroundStyle(theme.caption)
                        }

                        Spacer()

                        Picker(L10n.pick(lang, zh: "文件名格式", en: "Filename Format"), selection: $settings.dailyFileDateFormat) {
                            ForEach(DailyFileDateFormat.allCases) { format in
                                Text(format.displayTitle).tag(format)
                            }
                        }
                        .labelsHidden()
                        .pickerStyle(.menu)
                        .fixedSize(horizontal: true, vertical: false)
                    }
                }
            }

            sectionCard(title: L10n.pick(lang, zh: "实时写入预览", en: "Live Output Preview")) {
                liveOutputPreview
            }
        }
    }

    @ViewBuilder
    private var liveOutputPreview: some View {
        let relativePreview = settings.dailyNotePreviewRelativePath()
        let folderInvalid = !DailyNoteWriter.isSafeRelativeFolderPath(settings.dailyFolderName)
            || !DailyNoteWriter.isSafeRelativeFolderPath(settings.imageAssetsFolderName)
        let activeSectionTitle = settings.section(at: settings.lastUsedSectionIndex)?.title
            ?? settings.sections.first?.title
            ?? "Note"

        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 6) {
                Image(systemName: folderInvalid ? "exclamationmark.triangle" : "doc.text")
                    .font(.system(size: 11))
                    .foregroundStyle(folderInvalid ? theme.accentStrong : theme.iconMuted)
                Text(folderInvalid ? L10n.invalidTargetFolder(lang) : relativePreview)
                    .font(.system(size: 11.5, weight: .medium, design: .monospaced))
                    .foregroundStyle(folderInvalid ? theme.accentStrong : theme.textSecondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }

            VStack(alignment: .leading, spacing: 6) {
                Text("## \(activeSectionTitle)")
                    .font(.system(size: 12, weight: .bold))
                    .foregroundStyle(theme.textPrimary)

                Text("`\(previewTimestamp())`")
                    .font(.system(size: 11, weight: .medium, design: .monospaced))
                    .foregroundStyle(theme.textSecondary)
                    .padding(.horizontal, 5)
                    .padding(.vertical, 2)
                    .background(theme.chromeBackground)
                    .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))

                Text(L10n.capturePlaceholder(lang))
                    .font(.system(size: 12))
                    .foregroundStyle(theme.textSecondary)
            }
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(theme.surface)
            .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .stroke(theme.border, lineWidth: 1)
            )
        }
    }

    // MARK: - Tab 2: Sections

    private var sectionsTabContent: some View {
        VStack(alignment: .leading, spacing: 18) {
            sectionCard(title: L10n.pick(lang, zh: "日记分区", en: "Note Sections")) {
                VStack(alignment: .leading, spacing: 10) {
                    ForEach(settings.sectionTitles.indices, id: \.self) { index in
                        HStack(spacing: 8) {
                            keycapBadge("⌘\(index + 1)")

                            themedTextField(
                                placeholder: NoteSection.defaultTitle(for: index, language: lang),
                                text: Binding(
                                    get: {
                                        settings.sectionTitles.indices.contains(index) ? settings.sectionTitles[index] : ""
                                    },
                                    set: { newValue in
                                        guard settings.sectionTitles.indices.contains(index) else { return }
                                        settings.sectionTitles[index] = newValue
                                    }
                                )
                            )

                            Button {
                                settings.moveSection(at: index, by: -1)
                            } label: {
                                Image(systemName: "chevron.up")
                                    .font(.system(size: 11, weight: .medium))
                                    .foregroundStyle(index > 0 ? theme.iconMuted : theme.caption.opacity(0.35))
                                    .frame(width: 24, height: 24)
                            }
                            .buttonStyle(.plain)
                            .disabled(index == 0)
                            .help(L10n.pick(lang, zh: "上移", en: "Move Up"))

                            Button {
                                settings.moveSection(at: index, by: 1)
                            } label: {
                                Image(systemName: "chevron.down")
                                    .font(.system(size: 11, weight: .medium))
                                    .foregroundStyle(index < settings.sectionTitles.count - 1 ? theme.iconMuted : theme.caption.opacity(0.35))
                                    .frame(width: 24, height: 24)
                            }
                            .buttonStyle(.plain)
                            .disabled(index >= settings.sectionTitles.count - 1)
                            .help(L10n.pick(lang, zh: "下移", en: "Move Down"))

                            Button {
                                settings.removeSection(at: index)
                            } label: {
                                Image(systemName: "minus.circle")
                                    .font(.system(size: 13))
                                    .foregroundStyle(settings.canRemoveSection ? theme.iconMuted : theme.caption.opacity(0.35))
                                    .frame(width: 24, height: 24)
                            }
                            .buttonStyle(.plain)
                            .disabled(!settings.canRemoveSection)
                            .help(L10n.pick(lang, zh: "删除分区", en: "Remove Section"))
                        }
                    }

                    Divider().overlay(theme.border)

                    HStack {
                        themedActionButton(
                            title: L10n.pick(lang, zh: "添加分区", en: "Add Section"),
                            systemImage: "plus",
                            prominent: false
                        ) {
                            settings.addSection()
                        }
                        .disabled(!settings.canAddSection)
                        .opacity(settings.canAddSection ? 1 : 0.45)

                        Spacer(minLength: 8)

                        Text(
                            L10n.pick(
                                lang,
                                zh: "写入 ## 分区标题下，按 ⌘1–⌘9 快速切换（最多 9 个）",
                                en: "Saved under ## Heading · ⌘1–⌘9 to switch (max 9)"
                            )
                        )
                        .font(.system(size: 11))
                        .foregroundStyle(theme.caption)
                        .lineLimit(1)
                        .truncationMode(.tail)
                    }
                }
            }

            sectionCard(title: L10n.pick(lang, zh: "面板底栏预览", en: "Bottom Bar Preview")) {
                sectionBarMiniaturePreview
            }
        }
    }

    private var sectionBarMiniaturePreview: some View {
        let activeIndex = settings.lastUsedSectionIndex

        return VStack(alignment: .leading, spacing: 8) {
            SectionFlowLayout(horizontalSpacing: 6, verticalSpacing: 6) {
                ForEach(settings.sections) { section in
                    let isSelected = section.index == activeIndex
                    Button {
                        settings.lastUsedSectionIndex = section.index
                    } label: {
                        Text(settings.title(for: section))
                            .font(.system(size: 12, weight: isSelected ? .medium : .regular))
                            .foregroundStyle(
                                isSelected
                                    ? theme.selectedText
                                    : theme.textSecondary.opacity(isDarkPreset ? 0.72 : 0.82)
                            )
                            .lineLimit(1)
                            .padding(.horizontal, 11)
                            .padding(.vertical, 5)
                            .frame(minWidth: 32, minHeight: 26)
                            .background(
                                Capsule().fill(
                                    isSelected
                                        ? theme.selectedSurface
                                        : theme.textPrimary.opacity(isDarkPreset ? 0.07 : 0.045)
                                )
                            )
                    }
                    .buttonStyle(.plain)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(14)
            .background(theme.panelBackground)
            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .strokeBorder(theme.border.opacity(0.75), lineWidth: 1)
            )

            Text(
                L10n.pick(
                    lang,
                    zh: "点击上方胶囊可直接切换当前默认选中的分区",
                    en: "Click a pill above to change the active default section"
                )
            )
            .font(.system(size: 11))
            .foregroundStyle(theme.caption)
        }
    }

    // MARK: - Tab 3: Appearance & Shortcuts

    private var appearanceAndShortcutsTabContent: some View {
        VStack(alignment: .leading, spacing: 18) {
            sectionCard(title: L10n.pick(lang, zh: "外观主题", en: "Theme")) {
                LazyVGrid(
                    columns: Array(repeating: GridItem(.flexible(), spacing: 10, alignment: .top), count: 3),
                    spacing: 10
                ) {
                    ForEach(AppThemePreset.allCases) { preset in
                        themeCard(for: preset)
                    }
                }
            }

            sectionCard(title: L10n.pick(lang, zh: "通用与快捷键", en: "General & Shortcuts")) {
                VStack(alignment: .leading, spacing: 14) {
                    // Language Row
                    HStack(alignment: .center, spacing: 12) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(L10n.pick(lang, zh: "界面语言", en: "Language"))
                                .font(.system(size: 13, weight: .medium))
                            Text(L10n.pick(lang, zh: "切换菜单与面板显示语言", en: "Display language for menus and panels"))
                                .font(.system(size: 11))
                                .foregroundStyle(theme.caption)
                        }

                        Spacer()

                        HStack(spacing: 3) {
                            ForEach(AppLanguage.allCases) { option in
                                let active = settings.appLanguage == option
                                Button {
                                    withAnimation(.easeOut(duration: 0.14)) {
                                        settings.appLanguage = option
                                    }
                                } label: {
                                    Text(option.displayName)
                                        .font(.system(size: 12, weight: active ? .medium : .regular))
                                        .foregroundStyle(active ? theme.selectedText : theme.textSecondary)
                                        .padding(.horizontal, 11)
                                        .padding(.vertical, 5)
                                        .background(active ? theme.selectedSurface : Color.clear)
                                        .clipShape(Capsule())
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .padding(3)
                        .background(theme.textPrimary.opacity(isDarkPreset ? 0.07 : 0.045))
                        .clipShape(Capsule())
                    }

                    Divider().overlay(theme.border.opacity(0.65))

                    // Global Hotkey Row
                    HStack(alignment: .center, spacing: 12) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(L10n.pick(lang, zh: "全局唤起快捷键", en: "Global Shortcut"))
                                .font(.system(size: 13, weight: .medium))
                            Text(
                                L10n.pick(
                                    lang,
                                    zh: "在任意应用中按下即可唤起或聚焦快速捕获面板",
                                    en: "Summon or focus the capture panel from any app"
                                )
                            )
                            .font(.system(size: 11))
                            .foregroundStyle(theme.caption)
                        }
                        Spacer()
                        Button {
                            if isRecordingHotKey {
                                stopRecordingHotKey()
                            } else {
                                startRecordingHotKey()
                            }
                        } label: {
                            Text(
                                isRecordingHotKey
                                    ? L10n.pick(lang, zh: "请按下组合键…", en: "Press shortcut…")
                                    : KeyboardShortcut(keyCode: settings.hotKeyCode, modifiers: settings.hotKeyModifiers).displayLabel
                            )
                            .font(.system(size: 12, weight: .semibold, design: .monospaced))
                            .padding(.horizontal, 14)
                            .padding(.vertical, 7)
                            .background(isRecordingHotKey ? theme.selectedSurface : theme.surface)
                            .foregroundStyle(isRecordingHotKey ? theme.selectedText : theme.textPrimary)
                            .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
                            .overlay(
                                RoundedRectangle(cornerRadius: 7, style: .continuous)
                                    .stroke(isRecordingHotKey ? theme.accentStrong : theme.border, lineWidth: 1)
                            )
                        }
                        .buttonStyle(.plain)
                    }

                    if let hotKeyError {
                        Text(hotKeyError)
                            .font(.system(size: 11))
                            .foregroundStyle(theme.accentStrong)
                    }

                    Divider().overlay(theme.border.opacity(0.65))

                    Toggle(L10n.pick(lang, zh: "登录时自动启动", en: "Launch at Login"), isOn: $settings.launchAtLogin)
                        .font(.system(size: 13))
                }
            }

            sectionCard(title: L10n.pick(lang, zh: "面板内快捷键", en: "Panel Shortcuts")) {
                shortcutCheatSheet
            }
        }
    }

    private var shortcutCheatSheet: some View {
        let items: [(key: String, label: String)] = [
            ("⌘↵", L10n.pick(lang, zh: "保存到今日日记", en: "Save to today's daily note")),
            ("⌘1–⌘9", L10n.pick(lang, zh: "切换写入分区", en: "Switch target section")),
            ("↑", L10n.pick(lang, zh: "输入框为空时回填上一条记录", en: "Recall previous entry when input is empty")),
            ("⌘P", L10n.pick(lang, zh: "固定或取消固定面板", en: "Pin or unpin capture panel")),
            ("⌘O", L10n.pick(lang, zh: "打开本地时间链视图", en: "Open local Timeline view")),
            ("⌘,", L10n.pick(lang, zh: "打开设置窗口", en: "Open Settings window")),
            ("Esc", L10n.pick(lang, zh: "收起面板（自动保留草稿）", en: "Dismiss panel (keeps draft automatically)"))
        ]

        return VStack(spacing: 0) {
            ForEach(Array(items.enumerated()), id: \.element.key) { index, item in
                HStack(alignment: .center, spacing: 12) {
                    Text(item.label)
                        .font(.system(size: 12.5))
                        .foregroundStyle(theme.textSecondary)
                        .lineLimit(1)
                        .truncationMode(.tail)

                    Spacer(minLength: 12)

                    keycapBadge(item.key)
                }
                .padding(.top, index == 0 ? 4 : 8)
                .padding(.bottom, index == items.count - 1 ? 4 : 8)

                if index < items.count - 1 {
                    Divider().overlay(theme.border.opacity(0.45))
                }
            }
        }
    }

    private func themeCard(for preset: AppThemePreset) -> some View {
        let palette = preset.theme.capture
        let isSelected = settings.appThemePreset == preset
        let presetIsDark = preset == .dark

        return Button {
            settings.appThemePreset = preset
        } label: {
            VStack(alignment: .leading, spacing: 10) {
                // Miniature Capture Panel Mockup
                VStack(alignment: .leading, spacing: 0) {
                    HStack {
                        Text("Trace")
                            .font(.system(size: 8.5, weight: .medium))
                            .foregroundStyle(palette.iconMuted.opacity(0.78))
                        Spacer()
                        HStack(spacing: 3) {
                            ForEach(0..<4, id: \.self) { _ in
                                Circle()
                                    .fill(palette.iconMuted.opacity(0.6))
                                    .frame(width: 3.5, height: 3.5)
                            }
                        }
                    }
                    .padding(.horizontal, 9)
                    .padding(.top, 6)
                    .padding(.bottom, 3)

                    VStack(alignment: .leading, spacing: 4) {
                        RoundedRectangle(cornerRadius: 2)
                            .fill(palette.textPrimary.opacity(0.65))
                            .frame(width: 64, height: 3.5)
                        RoundedRectangle(cornerRadius: 2)
                            .fill(palette.caption.opacity(0.42))
                            .frame(width: 40, height: 3.5)
                        Spacer(minLength: 0)
                    }
                    .padding(.horizontal, 9)
                    .padding(.vertical, 4)
                    .frame(height: 28, alignment: .topLeading)

                    HStack(spacing: 4) {
                        Text("Note")
                            .font(.system(size: 6.5, weight: .medium))
                            .foregroundStyle(palette.selectedText)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(Capsule().fill(palette.selectedSurface))

                        Text("Memo")
                            .font(.system(size: 6.5))
                            .foregroundStyle(palette.textSecondary.opacity(presetIsDark ? 0.72 : 0.82))
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(
                                Capsule().fill(palette.textPrimary.opacity(presetIsDark ? 0.08 : 0.05))
                            )

                        Spacer()
                    }
                    .padding(.horizontal, 9)
                    .padding(.bottom, 7)
                }
                .background(palette.panelBackground)
                .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .strokeBorder(palette.border.opacity(0.85), lineWidth: 1)
                )

                HStack(spacing: 5) {
                    Image(systemName: preset.iconName)
                        .font(.system(size: 11.5))
                        .foregroundStyle(theme.textSecondary)
                    Text(preset.title(for: lang))
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(theme.textPrimary)
                    Spacer(minLength: 4)
                    if isSelected {
                        Image(systemName: "checkmark.circle.fill")
                            .font(.system(size: 13))
                            .foregroundStyle(theme.accentStrong)
                    }
                }

                Text(preset.summary(for: lang))
                    .font(.system(size: 11))
                    .foregroundStyle(theme.caption)
                    .lineLimit(3)
                    .fixedSize(horizontal: false, vertical: true)
                    .multilineTextAlignment(.leading)
                    .frame(maxWidth: .infinity, minHeight: 30, alignment: .topLeading)
            }
            .padding(11)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .background(theme.surface)
            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .strokeBorder(isSelected ? theme.accentStrong : theme.border.opacity(0.65), lineWidth: isSelected ? 1.5 : 1)
            )
        }
        .buttonStyle(.plain)
    }

    // MARK: - Reusable Themed Primitives

    private func sectionCard<Content: View>(title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title)
                .font(.system(size: 12.5, weight: .semibold))
                .foregroundStyle(theme.textSecondary)

            VStack(alignment: .leading, spacing: 0) {
                content()
            }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(theme.chromeBackground)
            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .strokeBorder(theme.border.opacity(0.65), lineWidth: 1)
            )
        }
    }

    private func themedTextField(placeholder: String, text: Binding<String>) -> some View {
        TextField(placeholder, text: text)
            .textFieldStyle(.plain)
            .font(.system(size: 12.5))
            .foregroundStyle(theme.textPrimary)
            .padding(.horizontal, 10)
            .padding(.vertical, 7)
            .background(theme.surface)
            .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .stroke(theme.border, lineWidth: 1)
            )
    }

    private func themedActionButton(
        title: String,
        systemImage: String,
        prominent: Bool,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 5) {
                Image(systemName: systemImage)
                    .font(.system(size: 11, weight: .medium))
                Text(title)
                    .font(.system(size: 12, weight: .medium))
            }
            .foregroundStyle(prominent ? theme.selectedText : theme.textPrimary)
            .padding(.horizontal, 11)
            .padding(.vertical, 6)
            .background(prominent ? theme.selectedSurface : theme.surface)
            .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .stroke(prominent ? theme.selectedSurface : theme.border, lineWidth: 1)
            )
        }
        .buttonStyle(.plain)
    }

    private func keycapBadge(_ label: String) -> some View {
        Text(label)
            .font(.system(size: 11, weight: .semibold, design: .monospaced))
            .foregroundStyle(theme.textSecondary)
            .padding(.horizontal, 8)
            .padding(.vertical, 3.5)
            .frame(minWidth: 46)
            .background(theme.surface)
            .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .strokeBorder(theme.border.opacity(0.8), lineWidth: 1)
            )
    }

    private func previewTimestamp() -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd HH:mm"
        return formatter.string(from: Date())
    }

    // MARK: - Actions & Hotkey Recorder

    private func chooseVaultFolder() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = false
        panel.canCreateDirectories = true
        panel.prompt = L10n.pick(lang, zh: "选择笔记库", en: "Select Folder")
        if settings.hasValidVaultPath {
            panel.directoryURL = URL(fileURLWithPath: settings.vaultPath, isDirectory: true)
        }
        if panel.runModal() == .OK, let url = panel.url {
            settings.vaultPath = url.path
        }
    }

    private func revealVaultInFinder() {
        let path = settings.vaultPath.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !path.isEmpty else { return }
        NSWorkspace.shared.open(URL(fileURLWithPath: path, isDirectory: true))
    }

    private func startRecordingHotKey() {
        stopRecordingHotKey()
        hotKeyError = nil
        isRecordingHotKey = true
        hotKeyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            guard isRecordingHotKey, event.window === NSApp.keyWindow else { return event }
            if event.keyCode == UInt16(kVK_Escape) {
                stopRecordingHotKey()
                return nil
            }
            let currentLang = settings.appLanguage
            let candidate = KeyboardShortcut.from(event: event)
            guard candidate.modifiers & UInt32(cmdKey | optionKey | controlKey) != 0 else {
                hotKeyError = L10n.pick(
                    currentLang,
                    zh: "请至少包含 ⌘、⌥ 或 ⌃ 修饰键，不能仅使用 ⇧ 或单键。",
                    en: "Shortcut must include ⌘, ⌥, or ⌃ (cannot be a single key or ⇧ alone)."
                )
                return nil
            }
            guard !candidate.isReservedSectionSwitch else {
                hotKeyError = L10n.pick(
                    currentLang,
                    zh: "⌘1–⌘9 用于快速切换分区，请使用其他组合键。",
                    en: "⌘1–⌘9 are reserved for switching sections. Please choose another shortcut."
                )
                return nil
            }
            let reserved = [
                KeyboardShortcut(keyCode: UInt32(kVK_Return), modifiers: UInt32(cmdKey)),
                KeyboardShortcut(keyCode: UInt32(kVK_ANSI_Comma), modifiers: UInt32(cmdKey)),
                KeyboardShortcut(keyCode: UInt32(kVK_ANSI_Q), modifiers: UInt32(cmdKey))
            ]
            guard !reserved.contains(candidate) else {
                hotKeyError = L10n.pick(
                    currentLang,
                    zh: "⌘↵、⌘, 与 ⌘Q 为系统保留快捷键，请使用其他组合键。",
                    en: "⌘↵, ⌘, and ⌘Q are reserved system shortcuts. Please choose another."
                )
                return nil
            }
            if onApplyHotKey(candidate) {
                hotKeyError = nil
                stopRecordingHotKey()
            } else {
                hotKeyError = L10n.pick(
                    currentLang,
                    zh: "这个快捷键不可用或与其他应用冲突，原快捷键已保留。",
                    en: "This shortcut is unavailable or conflicts with another app. Previous shortcut kept."
                )
            }
            return nil
        }
    }

    private func stopRecordingHotKey() {
        if let hotKeyMonitor {
            NSEvent.removeMonitor(hotKeyMonitor)
            self.hotKeyMonitor = nil
        }
        isRecordingHotKey = false
    }
}
