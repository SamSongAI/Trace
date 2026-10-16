import AppKit
import SwiftUI
import UniformTypeIdentifiers

struct MemoLibraryView: View {
    @ObservedObject var settings: AppSettings
    @ObservedObject var model: MemoLibraryModel
    let onQuickCapture: () -> Void
    let onSettings: () -> Void
    @State private var editorFocused = false
    @FocusState private var searchFocused: Bool
    @State private var visibleLimit = 20

    private var theme: TraceTheme.CapturePalette { settings.appTheme.capture }
    private var isSearching: Bool { !model.query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

    var body: some View {
        HStack(spacing: 0) {
            sidebar.frame(width: 228)
            Rectangle().fill(theme.border).frame(width: 1)
            VStack(spacing: 0) {
                header
                Rectangle().fill(theme.border).frame(height: 1)
                content
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(theme.panelBackground)
        }
        .foregroundStyle(theme.textPrimary)
        .preferredColorScheme(settings.appThemePreset == .dark ? .dark : .light)
        .environment(\.locale, Locale(identifier: "zh_CN"))
        .onChange(of: searchFocused) { focused in if focused { editorFocused = false } }
        .onReceive(NotificationCenter.default.publisher(for: .traceLibraryFocusSearch)) { _ in
            editorFocused = false
            searchFocused = true
        }
        .onReceive(NotificationCenter.default.publisher(for: .traceLibrarySubmit)) { _ in
            guard !isSearching else { return }
            submit()
        }
    }

    private var sidebar: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 9) {
                Image(systemName: "square.and.pencil").font(.system(size: 23, weight: .light))
                VStack(alignment: .leading, spacing: 3) {
                    Text("Trace").font(.system(size: 23, weight: .semibold, design: .serif))
                    Text("让想法留下来").font(.system(size: 11)).foregroundStyle(theme.caption)
                }
                Spacer()
            }
            .padding(.horizontal, 22).padding(.top, 26).padding(.bottom, 23)

            HStack(spacing: 26) {
                statistic(model.records.count, label: "条记录")
                statistic(model.tagCounts.count, label: "个标签")
            }.padding(.horizontal, 24).padding(.bottom, 24)

            VStack(spacing: 4) {
                navigationRow(title: "全部记录", icon: "square.stack", count: model.records.count, filter: .all)
                navigationRow(title: "无标签", icon: "number", count: model.untaggedCount, filter: .untagged)
            }.padding(.horizontal, 12)

            HStack {
                Text("标签").font(.system(size: 11, weight: .semibold)).foregroundStyle(theme.caption)
                Spacer()
                Text("在正文输入 # 添加").font(.system(size: 10)).foregroundStyle(theme.caption)
            }.padding(.horizontal, 23).padding(.top, 29).padding(.bottom, 10)

            ScrollView {
                LazyVStack(alignment: .leading, spacing: 2) {
                    ForEach(model.tagTree) { node in
                        MemoTagRow(node: node, selection: $model.selection, theme: theme)
                    }
                    if model.tagCounts.isEmpty {
                        Text("标签会随记录出现在这里")
                            .font(.system(size: 11)).foregroundStyle(theme.caption)
                            .padding(.horizontal, 11).padding(.vertical, 8)
                    }
                }.padding(.horizontal, 12)
            }

            VStack(spacing: 12) {
                Button(action: onQuickCapture) {
                    HStack {
                        Label("快速捕获", systemImage: "bolt")
                        Spacer()
                        Text(KeyboardShortcut(keyCode: settings.hotKeyCode, modifiers: settings.hotKeyModifiers).displayLabel)
                            .font(.system(size: 10, design: .monospaced)).opacity(0.65)
                    }.font(.system(size: 12, weight: .medium))
                        .padding(.horizontal, 12).padding(.vertical, 10)
                }
                .buttonStyle(LibraryButtonStyle(background: theme.selectedSurface, foreground: theme.selectedText))

                HStack {
                    Button(action: onSettings) { Label("设置", systemImage: "gearshape").font(.system(size: 11)) }
                        .buttonStyle(.plain).help("设置 · ⌘,")
                    Spacer()
                    Label("本地 Markdown", systemImage: "internaldrive")
                        .font(.system(size: 10)).foregroundStyle(theme.caption)
                }.foregroundStyle(theme.textSecondary)
            }.padding(18)
        }
        .background(theme.chromeBackground)
    }

    private func statistic(_ count: Int, label: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(count.formatted()).font(.system(size: 23, weight: .medium, design: .rounded)).monospacedDigit()
            Text(label).font(.system(size: 10)).foregroundStyle(theme.caption)
        }
    }

    private func navigationRow(title: String, icon: String, count: Int, filter: MemoFilter) -> some View {
        Button { model.selection = filter } label: {
            HStack(spacing: 10) {
                Image(systemName: icon).frame(width: 17)
                Text(title)
                Spacer()
                Text(count.formatted()).font(.system(size: 10)).monospacedDigit().opacity(0.65)
            }.font(.system(size: 12, weight: model.selection == filter ? .semibold : .regular))
                .padding(.horizontal, 11).padding(.vertical, 11)
        }
        .buttonStyle(LibraryButtonStyle(background: model.selection == filter ? theme.selectedSurface : .clear,
                                       foreground: model.selection == filter ? theme.selectedText : theme.textSecondary))
        .accessibilityAddTraits(model.selection == filter ? .isSelected : [])
    }

    private var header: some View {
        HStack(spacing: 20) {
            VStack(alignment: .leading, spacing: 5) {
                Text(model.selection.title).font(.system(size: 19, weight: .semibold)).lineLimit(1)
                Text(isSearching ? "在\(model.selection.title)中搜索 · \(model.filteredRecords.count) 条结果" : "\(model.filteredRecords.count) 条记录 · 按时间倒序")
                    .font(.system(size: 11)).foregroundStyle(theme.caption)
            }
            Spacer(minLength: 12)
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass").foregroundStyle(theme.caption)
                TextField("搜索内容或标签", text: $model.query)
                    .textFieldStyle(.plain).font(.system(size: 12)).focused($searchFocused)
                    .accessibilityLabel("搜索记录")
                if model.query.isEmpty {
                    Text("⌘K").font(.system(size: 10)).foregroundStyle(theme.caption)
                } else {
                    Button { model.query = "" } label: { Image(systemName: "xmark.circle.fill") }
                        .buttonStyle(.plain).foregroundStyle(theme.caption).help("清除搜索").accessibilityLabel("清除搜索")
                }
            }
            .padding(.horizontal, 11).padding(.vertical, 9)
            .frame(width: 228)
            .background(theme.surface)
            .overlay(RoundedRectangle(cornerRadius: 8).stroke(searchFocused ? theme.accent : theme.border, lineWidth: 1))
            .clipShape(RoundedRectangle(cornerRadius: 8))
            Button { model.reload() } label: { Image(systemName: "arrow.clockwise").frame(width: 26, height: 28) }
                .buttonStyle(.plain).foregroundStyle(theme.caption).help("重新读取本地文件").accessibilityLabel("刷新记录")
        }.padding(.horizontal, 30).padding(.vertical, 22)
    }

    private var content: some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    Color.clear.frame(height: 1).id("top")
                    if !settings.hasValidVaultPath {
                        emptyState(icon: "folder.badge.plus", title: "选择你的本地笔记库", detail: "写下的内容会直接保存为 Markdown 文件。") {
                            Button("选择保存位置") {
                                NotificationCenter.default.post(name: .traceOpenSettings, object: SettingsPage.notes)
                            }.buttonStyle(.borderedProminent).tint(theme.accentStrong)
                        }
                    } else {
                        if !isSearching {
                            composer
                            if let error = model.saveError { statusMessage(error, symbol: "exclamationmark.triangle") }
                            else if let message = model.saveMessage {
                                HStack(spacing: 6) {
                                    Image(systemName: "checkmark.circle")
                                    Text(message).lineLimit(1)
                                    Spacer()
                                    if let url = model.lastSavedURL {
                                        Button("查看文件") { NSWorkspace.shared.activateFileViewerSelecting([url]) }.buttonStyle(.plain)
                                    }
                                }.font(.system(size: 10)).foregroundStyle(theme.caption)
                            }
                        }
                        if let warning = model.warning { statusMessage(warning, symbol: "exclamationmark.triangle") }
                        if model.isLoading && !model.hasLoaded {
                            HStack { ProgressView().controlSize(.small); Text("正在读取本地记录…").font(.system(size: 12)) }
                                .foregroundStyle(theme.caption).padding(.vertical, 24)
                        } else if model.filteredRecords.isEmpty {
                            emptyState(icon: isSearching ? "magnifyingglass" : "text.bubble", title: isSearching ? "没有找到匹配的记录" : "从一个想法开始", detail: isSearching ? "换个关键词，或切换到全部记录继续查找。" : "在上方写点什么。用 #标签 整理，以后更容易找到。") {
                                if isSearching {
                                    Button("清除搜索") { model.query = "" }.buttonStyle(.bordered)
                                }
                            }
                        } else {
                            HStack {
                                Text(isSearching ? "搜索结果" : "记录流").font(.system(size: 11, weight: .medium))
                                Spacer()
                                Text(isSearching ? "\(model.filteredRecords.count) 条匹配" : "每日笔记与主题文件")
                                    .font(.system(size: 10))
                            }.foregroundStyle(theme.caption).padding(.top, 5)
                            ForEach(model.filteredRecords.prefix(visibleLimit)) { record in
                                MemoRecordCard(record: record, query: model.query, theme: theme) { model.selection = .tag($0) }
                            }
                            if visibleLimit < model.filteredRecords.count {
                                Button("加载更多记录（还剩 \(model.filteredRecords.count - visibleLimit) 条）") { visibleLimit += 20 }
                                    .buttonStyle(.plain).font(.system(size: 11)).foregroundStyle(theme.textSecondary)
                                    .frame(maxWidth: .infinity).padding(.vertical, 12)
                            } else {
                                Text("已显示全部 \(model.filteredRecords.count) 条记录")
                                    .font(.system(size: 10)).foregroundStyle(theme.caption)
                                    .frame(maxWidth: .infinity).padding(.vertical, 18)
                            }
                        }
                    }
                }
                .frame(maxWidth: 740).frame(maxWidth: .infinity)
                .padding(.horizontal, 30).padding(.top, 18).padding(.bottom, 26)
            }
            .onChange(of: model.selection) { _ in visibleLimit = 20; proxy.scrollTo("top", anchor: .top) }
            .onChange(of: model.query) { _ in visibleLimit = 20; proxy.scrollTo("top", anchor: .top) }
        }
    }

    private var composer: some View {
        VStack(alignment: .leading, spacing: 0) {
            CaptureTextEditor(text: $model.draft, isFocused: $editorFocused, placeholder: "现在有什么想法？", theme: settings.appTheme.editor, onPasteImages: model.pasteImages)
                .frame(height: editorFocused || !model.draft.isEmpty ? 142 : 102)
                .disabled(model.isSaving)
                .accessibilityLabel("写一条记录")

            if !model.tagSuggestions.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        ForEach(model.tagSuggestions, id: \.self) { tag in
                            Button("#\(tag)") { model.completeTag(tag); editorFocused = true }
                                .buttonStyle(.plain).font(.system(size: 11))
                                .padding(.horizontal, 8).padding(.vertical, 5)
                                .background(theme.panelBackground).clipShape(RoundedRectangle(cornerRadius: 5))
                        }
                    }
                }.frame(height: 28).padding(.horizontal, 16).padding(.bottom, 8)
            }
            if let tag = model.draftTag {
                HStack(spacing: 5) {
                    Text("保存到 #\(tag)").font(.system(size: 10))
                    Button { model.draftTag = nil } label: { Image(systemName: "xmark").font(.system(size: 8)) }
                        .buttonStyle(.plain).help("取消当前标签").accessibilityLabel("取消当前标签")
                }.foregroundStyle(theme.caption).padding(.horizontal, 17).padding(.bottom, 10)
            }
            HStack(spacing: 14) {
                Button { model.draft += model.draft.hasSuffix(" ") || model.draft.isEmpty ? "#" : " #"; editorFocused = true } label: {
                    Label("标签", systemImage: "number")
                }.buttonStyle(.plain).help("输入 # 添加标签")
                Button(action: addImage) { Image(systemName: "photo") }.buttonStyle(.plain).help("添加图片").accessibilityLabel("添加图片")
                Spacer()
                if !model.draft.isEmpty { Text("\(model.draft.count) 字").font(.system(size: 10)).monospacedDigit() }
                Text("⌘↵").font(.system(size: 10)).foregroundStyle(theme.caption)
                Button(action: submit) {
                    Label("保存", systemImage: "arrow.up").font(.system(size: 12, weight: .semibold))
                        .padding(.horizontal, 13).padding(.vertical, 7)
                }
                .buttonStyle(LibraryButtonStyle(background: theme.selectedSurface, foreground: theme.selectedText))
                .disabled(model.draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || model.isSaving)
                .accessibilityLabel("保存记录")
            }.font(.system(size: 12)).foregroundStyle(theme.caption)
                .padding(.horizontal, 16).padding(.bottom, 13)
        }
        .background(theme.surface)
        .clipShape(RoundedRectangle(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(editorFocused ? theme.accent : theme.border, lineWidth: 1))
        .animation(.easeOut(duration: 0.16), value: editorFocused)
        .padding(.top, 2)
    }

    private func statusMessage(_ message: String, symbol: String) -> some View {
        Label(message, systemImage: symbol).font(.system(size: 11)).foregroundStyle(theme.textSecondary)
            .padding(11).frame(maxWidth: .infinity, alignment: .leading)
            .background(theme.chromeBackground).clipShape(RoundedRectangle(cornerRadius: 7))
    }

    private func emptyState<Actions: View>(icon: String, title: String, detail: String, @ViewBuilder actions: () -> Actions) -> some View {
        VStack(spacing: 12) {
            Image(systemName: icon).font(.system(size: 28, weight: .light)).foregroundStyle(theme.iconMuted)
            Text(title).font(.system(size: 15, weight: .medium))
            Text(detail).font(.system(size: 12)).foregroundStyle(theme.caption).multilineTextAlignment(.center)
            actions()
        }.frame(maxWidth: .infinity).padding(.vertical, 50)
    }

    private func submit() {
        NSApp.keyWindow?.makeFirstResponder(nil)
        if model.save() { searchFocused = false; editorFocused = true }
    }

    private func addImage() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.image]
        panel.allowsMultipleSelection = true
        panel.canChooseDirectories = false
        guard panel.runModal() == .OK else { return }
        let images = panel.urls.compactMap { NSImage(contentsOf: $0) }
        let markdown = model.pasteImages(images).joined(separator: "\n")
        if !markdown.isEmpty { model.draft += "\n\(markdown)\n"; editorFocused = true }
    }
}

private struct MemoTagRow: View {
    let node: MemoTagNode
    @Binding var selection: MemoFilter
    let theme: TraceTheme.CapturePalette
    @State private var expanded = true
    @State private var hovering = false

    var body: some View {
        VStack(spacing: 2) {
            HStack(spacing: 0) {
                if !node.children.isEmpty {
                    Button { expanded.toggle() } label: {
                        Image(systemName: expanded ? "chevron.down" : "chevron.right")
                            .font(.system(size: 8, weight: .semibold)).frame(width: 20, height: 32)
                    }.buttonStyle(.plain).accessibilityLabel("\(expanded ? "收起" : "展开")\(node.name)")
                } else { Image(systemName: "number").font(.system(size: 10)).frame(width: 24) }
                Button { selection = .tag(node.path) } label: {
                    HStack {
                        Text(node.name).font(.system(size: 12)).lineLimit(1)
                        Spacer(minLength: 4)
                        Text(node.count.formatted()).font(.system(size: 10)).monospacedDigit().opacity(0.6)
                    }.padding(.trailing, 10).frame(height: 32).contentShape(Rectangle())
                }.buttonStyle(.plain).help(node.path)
            }
            .foregroundStyle(selection == .tag(node.path) ? theme.selectedText : theme.textSecondary)
            .background(selection == .tag(node.path) ? theme.selectedSurface : (hovering ? theme.border.opacity(0.35) : .clear))
            .clipShape(RoundedRectangle(cornerRadius: 7))
            .onHover { hovering = $0 }
            .accessibilityAddTraits(selection == .tag(node.path) ? .isSelected : [])
            if expanded {
                ForEach(node.children) { child in
                    MemoTagRow(node: child, selection: $selection, theme: theme).padding(.leading, 13)
                }
            }
        }
    }
}

private struct MemoRecordCard: View {
    let record: MemoRecord
    let query: String
    let theme: TraceTheme.CapturePalette
    let onTag: (String) -> Void
    @State private var expanded = false
    private var isLong: Bool { record.text.count > 480 || record.text.components(separatedBy: "\n").count > 8 }

    var body: some View {
        VStack(alignment: .leading, spacing: 13) {
            HStack(spacing: 8) {
                Text(record.date.formatted(.dateTime.year().month().day().hour().minute()))
                Text("·")
                Text(record.sourceName).lineLimit(1).truncationMode(.middle)
                Spacer()
                Menu {
                    Button("复制内容") { NSPasteboard.general.clearContents(); NSPasteboard.general.setString(record.text, forType: .string) }
                    Divider()
                    Button("打开 Markdown 文件") { NSWorkspace.shared.open(record.fileURL) }
                    Button("在 Finder 中显示") { NSWorkspace.shared.activateFileViewerSelecting([record.fileURL]) }
                } label: { Image(systemName: "ellipsis").frame(width: 24, height: 18) }
                .menuStyle(.borderlessButton).fixedSize().help("记录操作").accessibilityLabel("记录操作")
            }.font(.system(size: 10)).foregroundStyle(theme.caption)

            Text(displayText)
                .font(.system(size: 14)).lineSpacing(5)
                .foregroundStyle(theme.textPrimary).textSelection(.enabled)
                .lineLimit(expanded ? nil : 9).fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
            if isLong {
                Button(expanded ? "收起" : "展开全文") { expanded.toggle() }
                    .font(.system(size: 11, weight: .medium)).buttonStyle(.plain).foregroundStyle(theme.textSecondary)
            }
            if !record.tags.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        ForEach(record.tags, id: \.self) { tag in
                            Button("#\(tag)") { onTag(tag) }
                                .buttonStyle(.plain).font(.system(size: 10))
                                .foregroundStyle(theme.textSecondary).padding(.horizontal, 7).padding(.vertical, 4)
                                .background(theme.panelBackground).clipShape(RoundedRectangle(cornerRadius: 4))
                        }
                    }
                }.frame(height: 24)
            }
        }
        .padding(20).frame(maxWidth: .infinity, alignment: .leading)
        .background(theme.surface).clipShape(RoundedRectangle(cornerRadius: 11))
        .overlay(RoundedRectangle(cornerRadius: 11).stroke(theme.border.opacity(0.8), lineWidth: 1))
    }

    private var displayText: AttributedString {
        var text = record.text
        let terms = query.split(whereSeparator: \.isWhitespace).map(String.init)
        if !expanded, let term = terms.first, let hit = text.range(of: term, options: [.caseInsensitive, .diacriticInsensitive]) {
            let start = text.index(hit.lowerBound, offsetBy: -100, limitedBy: text.startIndex) ?? text.startIndex
            text = (start == text.startIndex ? "" : "…") + String(text[start...])
        }
        if !expanded { text = String(text.prefix(1800)) }
        var attributed = (try? AttributedString(markdown: text, options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace))) ?? AttributedString(text)
        for term in terms {
            if let range = attributed.range(of: term, options: [.caseInsensitive, .diacriticInsensitive]) {
                attributed[range].backgroundColor = theme.accent.opacity(0.18)
                attributed[range].foregroundColor = theme.textPrimary
            }
        }
        return attributed
    }
}

private struct LibraryButtonStyle: ButtonStyle {
    let background: Color
    let foreground: Color
    @Environment(\.isEnabled) private var isEnabled
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.foregroundStyle(foreground).background(background)
            .clipShape(RoundedRectangle(cornerRadius: 7))
            .opacity(isEnabled ? (configuration.isPressed ? 0.75 : 1) : 0.3)
            .contentShape(RoundedRectangle(cornerRadius: 7))
    }
}
