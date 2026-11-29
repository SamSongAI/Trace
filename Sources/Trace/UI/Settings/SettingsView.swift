import AppKit
import Carbon
import SwiftUI

struct SettingsView: View {
    @ObservedObject var settings: AppSettings
    let onApplyHotKey: (KeyboardShortcut) -> Bool

    @State private var isRecordingHotKey = false
    @State private var hotKeyMonitor: Any?
    @State private var hotKeyError: String?

    private var theme: TraceTheme.CapturePalette { settings.appTheme.capture }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                storageSection
                sectionsSection
                shortcutSection
                themeSection

                HStack {
                    Spacer()
                    Text("Trace v\(BrandAssets.version)")
                        .font(.system(size: 11))
                        .foregroundStyle(theme.caption)
                }
                .padding(.top, 4)
            }
            .padding(24)
        }
        .frame(minWidth: 460, minHeight: 480)
        .background(theme.panelBackground)
        .foregroundStyle(theme.textPrimary)
        .onDisappear { stopRecordingHotKey() }
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.willCloseNotification)) { _ in
            if isRecordingHotKey { stopRecordingHotKey() }
        }
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didResignKeyNotification)) { _ in
            if isRecordingHotKey { stopRecordingHotKey() }
        }
    }

    private var storageSection: some View {
        sectionCard(title: "存储位置") {
            VStack(alignment: .leading, spacing: 14) {
                VStack(alignment: .leading, spacing: 6) {
                    Text("笔记库文件夹")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(theme.textSecondary)

                    HStack(spacing: 8) {
                        Text(settings.hasVaultPath ? settings.vaultPath : "尚未选择文件夹")
                            .font(.system(size: 12))
                            .foregroundStyle(settings.hasVaultPath ? theme.textPrimary : theme.caption)
                            .lineLimit(1)
                            .truncationMode(.middle)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 7)
                            .background(theme.surface)
                            .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                            .overlay(
                                RoundedRectangle(cornerRadius: 6, style: .continuous)
                                    .stroke(theme.border, lineWidth: 1)
                            )

                        Button("选择文件夹…", action: chooseVaultFolder)
                            .controlSize(.regular)

                        if settings.hasValidVaultPath {
                            Button("在 Finder 中显示", action: revealVaultInFinder)
                                .controlSize(.regular)
                        }
                    }

                    if let issue = settings.vaultPathValidationIssue {
                        Text(issue.message)
                            .font(.system(size: 11))
                            .foregroundStyle(theme.accentStrong)
                    }
                }

                Divider().overlay(theme.border)

                HStack(alignment: .top, spacing: 12) {
                    VStack(alignment: .leading, spacing: 5) {
                        Text("日记目录")
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(theme.textSecondary)
                        TextField("Daily", text: $settings.dailyFolderName)
                            .textFieldStyle(.roundedBorder)
                        Text("留空则直接写入笔记库根目录")
                            .font(.system(size: 11))
                            .foregroundStyle(theme.caption)
                    }

                    VStack(alignment: .leading, spacing: 5) {
                        Text("图片附件目录")
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(theme.textSecondary)
                        TextField("assets", text: $settings.imageAssetsFolderName)
                            .textFieldStyle(.roundedBorder)
                        Text("保存在日记目录下的子目录名")
                            .font(.system(size: 11))
                            .foregroundStyle(theme.caption)
                    }
                }

                VStack(alignment: .leading, spacing: 5) {
                    Text("文件名格式")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(theme.textSecondary)
                    Picker("文件名格式", selection: $settings.dailyFileDateFormat) {
                        ForEach(DailyFileDateFormat.allCases) { format in
                            Text(format.displayTitle).tag(format)
                        }
                    }
                    .labelsHidden()
                    .pickerStyle(.menu)
                }

                previewBanner
            }
        }
    }

    @ViewBuilder
    private var previewBanner: some View {
        let relativePreview = settings.dailyNotePreviewRelativePath()
        let folderInvalid = !DailyNoteWriter.isSafeRelativeFolderPath(settings.dailyFolderName)
            || !DailyNoteWriter.isSafeRelativeFolderPath(settings.imageAssetsFolderName)

        HStack(spacing: 6) {
            Image(systemName: folderInvalid ? "exclamationmark.triangle" : "doc.text")
                .font(.system(size: 11))
                .foregroundStyle(folderInvalid ? theme.accentStrong : theme.iconMuted)
            Text(folderInvalid ? L10n.invalidTargetFolder : "今日文件：\(relativePreview)")
                .font(.system(size: 11))
                .foregroundStyle(folderInvalid ? theme.accentStrong : theme.textSecondary)
                .lineLimit(1)
                .truncationMode(.middle)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(theme.panelBackground)
        .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
    }

    private var sectionsSection: some View {
        sectionCard(title: "日记分区") {
            VStack(alignment: .leading, spacing: 10) {
                ForEach(settings.sectionTitles.indices, id: \.self) { index in
                    HStack(spacing: 8) {
                        Text("⌘\(index + 1)")
                            .font(.system(size: 11, weight: .semibold, design: .monospaced))
                            .foregroundStyle(theme.caption)
                            .frame(width: 28, alignment: .leading)

                        TextField(
                            NoteSection.defaultTitle(for: index),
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
                        .textFieldStyle(.roundedBorder)

                        Button {
                            settings.moveSection(at: index, by: -1)
                        } label: {
                            Image(systemName: "chevron.up")
                                .font(.system(size: 11, weight: .medium))
                                .foregroundStyle(index > 0 ? theme.iconMuted : theme.caption.opacity(0.35))
                                .frame(width: 22, height: 22)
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
                                .frame(width: 22, height: 22)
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
                                .frame(width: 22, height: 22)
                        }
                        .buttonStyle(.plain)
                        .disabled(!settings.canRemoveSection)
                        .help("删除分区")
                    }
                }

                Divider().overlay(theme.border)

                HStack {
                    Button("+ 添加分区") {
                        settings.addSection()
                    }
                    .disabled(!settings.canAddSection)

                    Spacer(minLength: 8)

                    Text("写入 ## 分区标题下，在面板按 ⌘1–⌘9 切换（最多 9 个）")
                        .font(.system(size: 11))
                        .foregroundStyle(theme.caption)
                        .lineLimit(1)
                        .truncationMode(.tail)
                }
            }
        }
    }

    private var shortcutSection: some View {
        sectionCard(title: "快捷键与启动") {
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
                            .padding(.horizontal, 12)
                            .padding(.vertical, 6)
                            .background(isRecordingHotKey ? theme.selectedSurface : theme.surface)
                            .foregroundStyle(isRecordingHotKey ? theme.selectedText : theme.textPrimary)
                            .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                            .overlay(
                                RoundedRectangle(cornerRadius: 6, style: .continuous)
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

                Text("面板内快捷键：⌘↵ 保存 · ⌘1–⌘9 切换分区 · ⌘O 时间链 · ⌘P 固定面板 · ⌘, 打开设置 · Esc 收起（保留草稿）")
                    .font(.system(size: 11))
                    .foregroundStyle(theme.caption)

                Divider().overlay(theme.border)

                Toggle("登录时自动启动", isOn: $settings.launchAtLogin)
                    .font(.system(size: 13))
            }
        }
    }

    private var themeSection: some View {
        sectionCard(title: "外观主题") {
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 10) {
                ForEach(AppThemePreset.allCases) { preset in
                    themeCard(for: preset)
                }
            }
        }
    }

    private func themeCard(for preset: AppThemePreset) -> some View {
        let palette = preset.theme.capture
        let isSelected = settings.appThemePreset == preset

        return Button {
            settings.appThemePreset = preset
        } label: {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 6) {
                    Circle().fill(palette.panelBackground)
                        .overlay(Circle().stroke(palette.border, lineWidth: 1))
                        .frame(width: 14, height: 14)
                    Circle().fill(palette.surface)
                        .overlay(Circle().stroke(palette.border, lineWidth: 1))
                        .frame(width: 14, height: 14)
                    Circle().fill(palette.accentStrong)
                        .frame(width: 14, height: 14)
                    Spacer()
                    if isSelected {
                        Image(systemName: "checkmark.circle.fill")
                            .font(.system(size: 13))
                            .foregroundStyle(theme.accentStrong)
                    }
                }

                HStack(spacing: 6) {
                    Image(systemName: preset.iconName)
                        .font(.system(size: 12))
                        .foregroundStyle(theme.textSecondary)
                    Text(preset.title)
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(theme.textPrimary)
                }

                Text(preset.summary)
                    .font(.system(size: 11))
                    .foregroundStyle(theme.caption)
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)
            }
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(theme.surface)
            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .stroke(isSelected ? theme.accentStrong : theme.border, lineWidth: isSelected ? 1.5 : 1)
            )
        }
        .buttonStyle(.plain)
    }

    private func sectionCard<Content: View>(title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(theme.textPrimary)

            VStack(alignment: .leading, spacing: 0) {
                content()
            }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(theme.chromeBackground)
            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .stroke(theme.border, lineWidth: 1)
            )
        }
    }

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
