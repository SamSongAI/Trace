import AppKit
import Carbon
import SwiftUI

private enum SettingsTab: String, CaseIterable, Identifiable {
    case storage = "存储"
    case sections = "分区"
    case appearanceAndShortcuts = "外观与快捷键"

    var id: String { rawValue }
}

struct SettingsView: View {
    @ObservedObject var settings: AppSettings
    let onApplyHotKey: (KeyboardShortcut) -> Bool
    var onOpenCapturePanel: (() -> Void)? = nil

    @State private var selectedTab: SettingsTab = .storage
    @State private var isRecordingHotKey = false
    @State private var hotKeyMonitor: Any?
    @State private var hotKeyError: String?

    private var theme: TraceTheme.CapturePalette { settings.appTheme.capture }
    private var isDarkPreset: Bool { settings.appTheme.preset == .dark }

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
                .padding(.horizontal, 22)
                .padding(.top, 10)
                .padding(.bottom, 24)
            }
        }
        .frame(minWidth: 480, minHeight: 500)
        .background(theme.panelBackground)
        .foregroundStyle(theme.textPrimary)
        .onChange(of: selectedTab) { _ in
            if isRecordingHotKey { stopRecordingHotKey() }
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
                        Text(tab.rawValue)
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
                    Text("首次使用：先选择你的本地笔记库文件夹，配置完成后按 \(shortcutLabel) 即可随时记录。")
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

            sectionCard(title: "笔记库位置") {
                VStack(alignment: .leading, spacing: 12) {
                    HStack(spacing: 8) {
                        Circle()
                            .fill(settings.hasValidVaultPath ? Color(hex: 0x2F855A) : theme.accentStrong)
                            .frame(width: 8, height: 8)

                        Text(settings.hasVaultPath ? settings.vaultPath : "尚未选择文件夹")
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
                            title: settings.hasValidVaultPath ? "更换文件夹…" : "选择文件夹…",
                            systemImage: "folder",
                            prominent: !settings.hasValidVaultPath,
                            action: chooseVaultFolder
                        )

                        if settings.hasValidVaultPath {
                            themedActionButton(title: "在 Finder 中显示", systemImage: "arrow.up.forward.square", prominent: false, action: revealVaultInFinder)
                        }

                        Spacer()

                        if settings.hasValidVaultPath, let onOpenCapturePanel {
                            themedActionButton(
                                title: "开始记录",
                                systemImage: "square.and.pencil",
                                prominent: true,
                                action: onOpenCapturePanel
                            )
                        }
                    }

                    if let issue = settings.vaultPathValidationIssue {
                        Text(issue.message)
                            .font(.system(size: 11.5))
                            .foregroundStyle(theme.accentStrong)
                    }
                }
            }

            sectionCard(title: "目录与命名规则") {
                VStack(alignment: .leading, spacing: 14) {
                    HStack(alignment: .top, spacing: 12) {
                        VStack(alignment: .leading, spacing: 6) {
                            Text("日记目录")
                                .font(.system(size: 12, weight: .medium))
                                .foregroundStyle(theme.textSecondary)
                            themedTextField(placeholder: "Daily", text: $settings.dailyFolderName)
                            Text("留空则直接写入笔记库根目录")
                                .font(.system(size: 11))
                                .foregroundStyle(theme.caption)
                        }

                        VStack(alignment: .leading, spacing: 6) {
                            Text("图片附件目录")
                                .font(.system(size: 12, weight: .medium))
                                .foregroundStyle(theme.textSecondary)
                            themedTextField(placeholder: "assets", text: $settings.imageAssetsFolderName)
                            Text("保存在日记目录下的子目录名")
                                .font(.system(size: 11))
                                .foregroundStyle(theme.caption)
                        }
                    }

                    Divider().overlay(theme.border)

                    HStack(alignment: .center, spacing: 12) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("文件名格式")
                                .font(.system(size: 12, weight: .medium))
                                .foregroundStyle(theme.textSecondary)
                            Text("按本地日期自动生成每日笔记文件")
                                .font(.system(size: 11))
                                .foregroundStyle(theme.caption)
                        }

                        Spacer()

                        Picker("文件名格式", selection: $settings.dailyFileDateFormat) {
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

            sectionCard(title: "实时写入预览") {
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
                Text(folderInvalid ? L10n.invalidTargetFolder : relativePreview)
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

                Text("记下此刻的想法…")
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
            sectionCard(title: "日记分区") {
                VStack(alignment: .leading, spacing: 10) {
                    ForEach(settings.sectionTitles.indices, id: \.self) { index in
                        HStack(spacing: 8) {
                            keycapBadge("⌘\(index + 1)")

                            themedTextField(
                                placeholder: NoteSection.defaultTitle(for: index),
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
                            .help("上移")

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
                            .help("下移")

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
                            .help("删除分区")
                        }
                    }

                    Divider().overlay(theme.border)

                    HStack {
                        themedActionButton(title: "添加分区", systemImage: "plus", prominent: false) {
                            settings.addSection()
                        }
                        .disabled(!settings.canAddSection)
                        .opacity(settings.canAddSection ? 1 : 0.45)

                        Spacer(minLength: 8)

                        Text("写入 ## 分区标题下，按 ⌘1–⌘9 快速切换（最多 9 个）")
                            .font(.system(size: 11))
                            .foregroundStyle(theme.caption)
                            .lineLimit(1)
                            .truncationMode(.tail)
                    }
                }
            }

            sectionCard(title: "面板底栏预览") {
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

            Text("点击上方胶囊可直接切换当前默认选中的分区")
                .font(.system(size: 11))
                .foregroundStyle(theme.caption)
        }
    }

    // MARK: - Tab 3: Appearance & Shortcuts

    private var appearanceAndShortcutsTabContent: some View {
        VStack(alignment: .leading, spacing: 18) {
            sectionCard(title: "外观主题") {
                LazyVGrid(
                    columns: Array(repeating: GridItem(.flexible(), spacing: 10, alignment: .top), count: 3),
                    spacing: 10
                ) {
                    ForEach(AppThemePreset.allCases) { preset in
                        themeCard(for: preset)
                    }
                }
            }

            sectionCard(title: "全局快捷键与启动") {
                VStack(alignment: .leading, spacing: 12) {
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("全局唤起快捷键")
                                .font(.system(size: 13, weight: .medium))
                            Text("在任意应用中按下即可唤起或聚焦快速捕获面板")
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
                            Text(isRecordingHotKey
                                 ? "请按下组合键…"
                                 : KeyboardShortcut(keyCode: settings.hotKeyCode, modifiers: settings.hotKeyModifiers).displayLabel)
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

                    Divider().overlay(theme.border)

                    Toggle("登录时自动启动", isOn: $settings.launchAtLogin)
                        .font(.system(size: 13))
                }
            }

            sectionCard(title: "面板内快捷键速查") {
                shortcutCheatSheet
            }
        }
    }

    private var shortcutCheatSheet: some View {
        let items: [(key: String, label: String)] = [
            ("⌘↵", "保存到今日日记"),
            ("⌘1–⌘9", "切换写入分区"),
            ("⌘O", "打开本地时间链视图"),
            ("⌘P", "固定或取消固定面板"),
            ("⌘,", "打开 Trace 设置"),
            ("Esc", "收起面板（自动保留草稿）")
        ]

        return LazyVGrid(
            columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)],
            alignment: .leading,
            spacing: 10
        ) {
            ForEach(items, id: \.key) { item in
                HStack(spacing: 8) {
                    keycapBadge(item.key)
                    Text(item.label)
                        .font(.system(size: 12))
                        .foregroundStyle(theme.textSecondary)
                        .lineLimit(1)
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
                // Miniature Capture Panel Mockup (matches unified borderless card + flow pills)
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
                    Text(preset.title)
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(theme.textPrimary)
                    Spacer(minLength: 4)
                    if isSelected {
                        Image(systemName: "checkmark.circle.fill")
                            .font(.system(size: 13))
                            .foregroundStyle(theme.accentStrong)
                    }
                }

                Text(preset.summary)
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
            .padding(.horizontal, 7)
            .padding(.vertical, 3)
            .frame(minWidth: 44)
            .background(theme.surface)
            .clipShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 5, style: .continuous)
                    .stroke(theme.border, lineWidth: 1)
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
        panel.prompt = "选择笔记库"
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
            let candidate = KeyboardShortcut.from(event: event)
            guard candidate.modifiers & UInt32(cmdKey | optionKey | controlKey) != 0 else {
                hotKeyError = "请至少包含 ⌘、⌥ 或 ⌃ 修饰键，不能仅使用 ⇧ 或单键。"
                return nil
            }
            guard !candidate.isReservedSectionSwitch else {
                hotKeyError = "⌘1–⌘9 用于快速切换分区，请使用其他组合键。"
                return nil
            }
            let reserved = [
                KeyboardShortcut(keyCode: UInt32(kVK_Return), modifiers: UInt32(cmdKey)),
                KeyboardShortcut(keyCode: UInt32(kVK_ANSI_Comma), modifiers: UInt32(cmdKey)),
                KeyboardShortcut(keyCode: UInt32(kVK_ANSI_Q), modifiers: UInt32(cmdKey))
            ]
            guard !reserved.contains(candidate) else {
                hotKeyError = "⌘↵、⌘, 与 ⌘Q 为系统保留快捷键，请使用其他组合键。"
                return nil
            }
            if onApplyHotKey(candidate) {
                hotKeyError = nil
                stopRecordingHotKey()
            } else {
                hotKeyError = "这个快捷键不可用或与其他应用冲突，原快捷键已保留。"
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
