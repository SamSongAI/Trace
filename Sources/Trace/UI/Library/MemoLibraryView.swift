import AppKit
import SwiftUI
import UniformTypeIdentifiers

struct MemoLibraryView: View {
    private struct RecordSelection {
        let recordID: String
        let text: String
    }
    @ObservedObject var settings: AppSettings
    @ObservedObject var model: MemoLibraryModel
    let onSettings: () -> Void
    @StateObject private var pi = LibraryPiModel()
    @AppStorage("trace.librarySidebarVisible") private var sidebarVisible = true
    @AppStorage("trace.libraryPiVisible") private var piVisible = false
    @State private var editorFocused = false
    @State private var documentFocused = false
    @State private var editFocused = false
    @State private var agentFocused = false
    @FocusState private var searchFocused: Bool
    @State private var visibleLimit = 20
    @State private var editingRecord: MemoRecord?
    @State private var editText = ""
    @State private var selection: RecordSelection?
    @State private var tagsExpanded = false
    @State private var expandedContext: UUID?
    @State private var documentSelection = ""

    private var theme: TraceTheme.CapturePalette { settings.appTheme.capture }
    private var isSearching: Bool { !model.query.isEmpty }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 0) {
                if sidebarVisible {
                    sidebar.frame(width: 228)
                    Rectangle().fill(theme.border.opacity(0.5)).frame(width: 1)
                }
                content.frame(maxWidth: .infinity, maxHeight: .infinity)
                if piVisible {
                    Rectangle().fill(theme.border.opacity(0.5)).frame(width: 1)
                    agentPanel.frame(width: 330)
                }
            }
        }
        .foregroundStyle(theme.textPrimary)
        .background(theme.panelBackground)
        .preferredColorScheme(settings.appThemePreset == .dark ? .dark : .light)
        .environment(\.locale, Locale(identifier: "zh_CN"))
        .onAppear { pi.switchScope(to: model.workingDirectory) }
        .onChange(of: model.workingDirectory) { pi.switchScope(to: $0) }
        .onChange(of: model.openedDocument) { _ in documentSelection = ""; selection = nil }
        .onChange(of: editText) { text in
            if let record = editingRecord {
                var drafts = settings.libraryWorkspaceDrafts
                drafts["edit|" + record.id] = text
                settings.libraryWorkspaceDrafts = drafts
            }
        }
        .onChange(of: settings.vaultPath) { _ in model.navigate(to: .all); model.reload() }
        .onChange(of: searchFocused) { if $0 { relinquishEditors() } }
        .onReceive(NotificationCenter.default.publisher(for: .traceLibraryFocusSearch)) { _ in
            sidebarVisible = true; relinquishEditors(); searchFocused = true
        }
        .onReceive(NotificationCenter.default.publisher(for: .traceLibrarySubmit)) { _ in submitFocusedEditor() }
        .onReceive(NotificationCenter.default.publisher(for: .traceLibraryToggleSidebar)) { _ in sidebarVisible.toggle() }
        .onReceive(NotificationCenter.default.publisher(for: .traceLibraryTogglePi)) { _ in piVisible.toggle() }
    }

    private var sidebar: some View {
        VStack(alignment: .leading, spacing: 16) {
            Button(action: chooseLibrary) {
                HStack { Image(systemName: "folder"); Text(model.workspaceName).lineLimit(1); Spacer(); Image(systemName: "chevron.down").font(.system(size: 9)) }
                    .padding(10).background(theme.surface).clipShape(RoundedRectangle(cornerRadius: 8))
            }.buttonStyle(.plain).help("切换本地笔记库")
            HStack(spacing: 7) {
                Image(systemName: "magnifyingglass")
                TextField("搜索", text: $model.query).textFieldStyle(.plain).focused($searchFocused)
                    .accessibilityLabel("搜索整个笔记库")
                if model.query.isEmpty { Text("⌘K").font(.system(size: 10)) }
                else { tool("xmark.circle.fill", label: "清除搜索") { model.query = "" } }
            }.font(.system(size: 12)).foregroundStyle(theme.caption).padding(9)
                .background(theme.border.opacity(0.3)).clipShape(RoundedRectangle(cornerRadius: 7))
            VStack(spacing: 3) {
                navigationRow("全部记录", icon: "square.stack", filter: .all)
                navigationRow("随手记", icon: "tray", filter: .inbox(model.inboxURL))
            }
            HStack {
                Text("项目").font(.system(size: 11)).foregroundStyle(theme.caption)
                Spacer()
                tool("plus", label: "新建项目", action: createProject)
            }.padding(.horizontal, 9)
            ScrollViewReader { proxy in
                ScrollView {
                    VStack(alignment: .leading, spacing: 3) {
                        ForEach(model.folders) { folder in folderRow(folder) }
                        ForEach(model.documents, id: \.self) { document in documentRow(document).padding(.leading, 16) }
                        Divider().padding(.vertical, 12)
                        DisclosureGroup(isExpanded: $tagsExpanded) {
                            navigationRow("无标签", icon: "number", filter: .untagged)
                            ForEach(model.tagTree) { node in tagRow(node) }
                        } label: { Text("标签").font(.system(size: 11)).foregroundStyle(theme.caption) }
                        .tint(theme.caption).padding(.horizontal, 8)
                    }
                }
                .onChange(of: model.selectedRecord?.id) { _ in
                    if let record = model.selectedRecord, let folder = model.folders.compactMap({ $0.containing(record.fileURL) }).first {
                        withAnimation(.easeOut(duration: 0.15)) { proxy.scrollTo(folder.url, anchor: .center) }
                    }
                }
            }
            Button(action: onSettings) { Label("设置", systemImage: "gearshape") }.buttonStyle(.plain).font(.system(size: 12)).padding(8)
        }.padding(12).padding(.top, 4).background(theme.chromeBackground)
    }

    private func navigationRow(_ title: String, icon: String, filter: MemoFilter) -> some View {
        Button { navigate(filter) } label: {
            Label(title, systemImage: icon).font(.system(size: 13)).frame(maxWidth: .infinity, alignment: .leading).padding(9)
        }.buttonStyle(.plain)
            .foregroundStyle(model.openedDocument == nil && model.selection == filter ? theme.selectedText : theme.textPrimary)
            .background(model.openedDocument == nil && model.selection == filter ? theme.selectedSurface : .clear)
            .clipShape(RoundedRectangle(cornerRadius: 7))
            .overlay(alignment: .leading) {
                if filter == .inbox(model.inboxURL), model.selection != filter, model.selectedRecord?.fileURL.isInside(model.inboxURL) == true {
                    RoundedRectangle(cornerRadius: 1).fill(theme.textSecondary).frame(width: 2, height: 18)
                }
            }
            .accessibilityAddTraits(model.openedDocument == nil && model.selection == filter ? .isSelected : [])
    }

    private func folderRow(_ folder: LibraryFolder) -> AnyView {
        let expanded = model.expandedFolders.contains(folder.url)
        let active = model.openedDocument == nil && model.selection == .project(folder.url)
        return AnyView(VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 1) {
                Button {
                    if expanded { model.expandedFolders.remove(folder.url) } else { model.expandedFolders.insert(folder.url) }
                } label: { Image(systemName: expanded ? "chevron.down" : "chevron.right").font(.system(size: 9)).frame(width: 20, height: 32) }
                    .buttonStyle(.plain).accessibilityLabel("\(expanded ? "收起" : "展开")\(folder.name)")
                Button { navigate(.project(folder.url)) } label: {
                    Label(folder.name, systemImage: "folder").lineLimit(1).frame(maxWidth: .infinity, alignment: .leading).frame(height: 32)
                }.buttonStyle(.plain)
            }.font(.system(size: 12))
                .foregroundStyle(active ? theme.selectedText : theme.textPrimary)
                .background(active ? theme.selectedSurface : .clear).clipShape(RoundedRectangle(cornerRadius: 7))
                .overlay(alignment: .leading) {
                    if model.isRecordOrigin(folder) && !active { RoundedRectangle(cornerRadius: 1).fill(theme.textSecondary).frame(width: 2, height: 18) }
                }
            if expanded {
                ForEach(folder.children) { child in folderRow(child).padding(.leading, 12) }
                ForEach(folder.files, id: \.self) { file in documentRow(file).padding(.leading, 24) }
            }
        }.id(folder.url))
    }

    private func documentRow(_ file: URL) -> some View {
        Button {
            preserveEditingDraft(); relinquishEditors(); selection = nil
            model.openDocument(file)
        } label: {
            Label(file.lastPathComponent, systemImage: "doc.text").font(.system(size: 11)).lineLimit(1)
                .frame(maxWidth: .infinity, alignment: .leading).padding(.vertical, 7).padding(.horizontal, 6)
        }.buttonStyle(.plain).help(file.path)
            .foregroundStyle(model.openedDocument == file ? theme.selectedText : theme.textSecondary)
            .background(model.openedDocument == file ? theme.selectedSurface : .clear).clipShape(RoundedRectangle(cornerRadius: 5))
    }

    private func tagRow(_ node: MemoTagNode) -> AnyView {
        AnyView(VStack(alignment: .leading, spacing: 2) {
            navigationRow(node.name, icon: "number", filter: .tag(node.path))
            ForEach(node.children) { tagRow($0).padding(.leading, 10) }
        })
    }

    private var content: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text(model.workspaceName).lineLimit(1)
                Text("/")
                Text(isSearching ? "搜索" : model.openedDocument?.lastPathComponent ?? model.selection.title).lineLimit(1)
                Spacer()
                if model.openedDocument != nil {
                    Button("保存") { commitFocus(); _ = model.saveOpenDocument() }.disabled(!model.hasDocumentChanges).buttonStyle(.plain)
                }
            }.font(.system(size: 11)).foregroundStyle(theme.caption).padding(.horizontal, 28).padding(.vertical, 16)
            if let error = model.saveError { errorMessage(error).padding(.horizontal, 28) }
            if model.documentConflict {
                HStack(spacing: 14) {
                    Button("另存草稿") { saveMarkdown(model.documentText, name: "草稿副本.md", onError: { model.saveError = $0 }) }
                    Button("载入磁盘版本") { discardDocumentDraft() }
                }.buttonStyle(.plain).font(.system(size: 11)).padding(.horizontal, 38).padding(.bottom, 8)
            }
            if let warning = model.warning { errorMessage(warning).padding(.horizontal, 28) }
            if let document = model.openedDocument, !isSearching {
                documentEditor(document)
            } else { recordStream }
        }
    }

    private var recordStream: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 14) {
                    Color.clear.frame(height: 1).id("top")
                    if !settings.hasValidVaultPath {
                        VStack(spacing: 16) { Text("选择本地笔记库"); Button("选择文件夹", action: chooseLibrary) }.frame(maxWidth: .infinity).padding(40)
                    } else {
                        if !isSearching { composer.padding(.bottom, 12) }
                        if model.isLoading && !model.hasLoaded { ProgressView().frame(maxWidth: .infinity).padding() }
                        if isSearching && !model.documentResults.isEmpty {
                            ForEach(model.documentResults, id: \.self) { document in
                                documentRow(document).padding(10).background(theme.surface).clipShape(RoundedRectangle(cornerRadius: 8))
                            }
                        }
                        if model.hasLoaded && model.filteredRecords.isEmpty && model.documentResults.isEmpty {
                            Text(isSearching ? "没有找到匹配的记录" : "从一个想法开始")
                                .font(.system(size: 13)).foregroundStyle(theme.caption).frame(maxWidth: .infinity).padding(32)
                        }
                        ForEach(model.filteredRecords.prefix(visibleLimit)) { record in recordCard(record) }
                        if model.filteredRecords.count > visibleLimit {
                            Button("加载更多") { visibleLimit += 20 }.buttonStyle(.plain).foregroundStyle(theme.caption).frame(maxWidth: .infinity).padding()
                        }
                    }
                }.frame(maxWidth: 880).frame(maxWidth: .infinity).padding(.horizontal, 28).padding(.bottom, 28)
            }
            .onChange(of: model.selection) { _ in visibleLimit = 20; proxy.scrollTo("top", anchor: .top) }
            .onChange(of: model.query) { _ in visibleLimit = 20; proxy.scrollTo("top", anchor: .top) }
            .onChange(of: model.lastSavedURL) { _ in proxy.scrollTo("top", anchor: .top) }
        }
    }

    private var composer: some View {
        VStack(spacing: 0) {
            CaptureTextEditor(text: $model.draft, isFocused: $editorFocused,
                placeholder: composerPlaceholder, theme: settings.appTheme.editor, onPasteImages: model.pasteImages)
                .id("library-composer")
                .frame(height: min(220, max(92, CGFloat(model.draft.components(separatedBy: "\n").count) * 23 + 36)))
                .onChange(of: editorFocused) { if $0 { documentFocused = false; editFocused = false; agentFocused = false; searchFocused = false } }
            HStack {
                tool("photo", label: "添加图片", action: addImage)
                Spacer()
                Button { submitRecord() } label: { Text("保存  ⌘↵").font(.system(size: 12, weight: .medium)).padding(.horizontal, 14).padding(.vertical, 8) }
                    .buttonStyle(LibraryButtonStyle(background: theme.selectedSurface, foreground: theme.selectedText))
                    .disabled(model.draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || model.isSaving)
            }.padding(.horizontal, 16).padding(.bottom, 13)
        }.background(theme.surface).clipShape(RoundedRectangle(cornerRadius: 14))
            .overlay(RoundedRectangle(cornerRadius: 14).stroke(editorFocused ? theme.textSecondary.opacity(0.6) : theme.border, lineWidth: 1))
            .shadow(color: theme.textPrimary.opacity(0.035), radius: 8, y: 3)
    }

    private var composerPlaceholder: String {
        if case .project = model.selection { return "记下此刻的想法…" }
        return "记下一条随手记…"
    }

    private func recordCard(_ record: MemoRecord) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(timestamp(record.date))
                .font(.system(size: 10)).foregroundStyle(theme.caption)
            if editingRecord?.id == record.id {
                CaptureTextEditor(text: $editText, isFocused: $editFocused, placeholder: "", theme: settings.appTheme.editor,
                                  onPasteImages: { model.pasteImages($0, relativeTo: record.fileURL.deletingLastPathComponent()) })
                    .id("edit-" + record.id)
                    .frame(height: min(360, max(110, CGFloat(editText.components(separatedBy: "\n").count) * 24)))
                    .onChange(of: editFocused) { if $0 { editorFocused = false; agentFocused = false; documentFocused = false } }
                HStack { Spacer(); Button("取消") {
                    var drafts = settings.libraryWorkspaceDrafts; drafts.removeValue(forKey: "edit|" + record.id); settings.libraryWorkspaceDrafts = drafts
                    editingRecord = nil; editFocused = false
                }; Button("保存修改") { saveEditedRecord() } }.controlSize(.small)
            } else {
                LibraryRecordText(text: record.text, theme: theme,
                    onSelect: { model.selectRecord(record); editorFocused = false },
                    onSelection: { text in
                        relinquishEditors()
                        if text.isEmpty { if selection?.recordID == record.id { selection = nil } }
                        else { selection = RecordSelection(recordID: record.id, text: text) }
                    },
                    onContext: { addContext($0, from: record) },
                    onEdit: { beginEditing(record) }, onReveal: { model.openDocument(record.fileURL) })
            }
        }.padding(20).frame(maxWidth: .infinity, alignment: .leading)
            .background(theme.surface).clipShape(RoundedRectangle(cornerRadius: 12))
            .overlay(RoundedRectangle(cornerRadius: 12).stroke(model.selectedRecord?.id == record.id ? theme.textSecondary.opacity(0.55) : theme.border.opacity(0.6), lineWidth: 1))
            .contentShape(RoundedRectangle(cornerRadius: 12))
            .onTapGesture { model.selectRecord(record) }
            .overlay(alignment: .topTrailing) {
                if let selection, selection.recordID == record.id {
                    HStack(spacing: 14) {
                        Button("复制") { copy(selection.text) }
                        Button("加入 Pi 上下文") { addContext(selection.text, from: record) }
                    }.buttonStyle(.plain).font(.system(size: 11)).padding(10)
                        .background(theme.surface).clipShape(RoundedRectangle(cornerRadius: 8))
                        .overlay(RoundedRectangle(cornerRadius: 8).stroke(theme.border, lineWidth: 1))
                        .shadow(color: theme.textPrimary.opacity(0.08), radius: 5, y: 2).offset(y: -12)
                }
            }
            .contextMenu {
                Button("编辑记录") { beginEditing(record) }
                Button("复制内容") { copy(record.text) }
                Button("查看原文") { model.openDocument(record.fileURL) }
                Button("在 Finder 中显示") { NSWorkspace.shared.activateFileViewerSelecting([record.fileURL]) }
                Button("加入 Pi 上下文") { addContext(record.text, from: record) }
            }
            .accessibilityElement(children: .contain)
            .accessibilityAction(named: Text("编辑记录")) { beginEditing(record) }
    }

    private func documentEditor(_ url: URL) -> some View {
        VStack {
            CaptureTextEditor(text: $model.documentText, isFocused: $documentFocused, placeholder: "", theme: settings.appTheme.editor, onPasteImages: model.pasteImages,
                              onSelectionChange: { documentSelection = $0 })
                .overlay(alignment: .topTrailing) {
                    if !documentSelection.isEmpty {
                        Button("加入 Pi 上下文") {
                            pi.add(LibraryContext(text: documentSelection, fileURL: url, date: Date()))
                            relinquishEditors(); piVisible = true; agentFocused = true
                        }.buttonStyle(.bordered).padding(8)
                    }
                }
                .onChange(of: documentFocused) { if $0 { editorFocused = false; editFocused = false; agentFocused = false } }
            HStack {
                Button("加入 Pi 上下文") { pi.add(LibraryContext(text: model.documentText, fileURL: url, date: Date())); piVisible = true }
                Spacer()
                Button("在 Finder 中显示") { NSWorkspace.shared.activateFileViewerSelecting([url]) }
            }.buttonStyle(.plain).font(.system(size: 10)).foregroundStyle(theme.caption).padding()
        }.padding(.horizontal, 14)
    }

    private var agentPanel: some View {
        VStack(spacing: 0) {
            HStack(spacing: 18) {
                Spacer()
                tool("square.and.pencil", label: "新建对话") { relinquishEditors(); pi.newConversation() }
                Menu {
                    ForEach(pi.conversations) { conversation in Button(conversation.title) { relinquishEditors(); pi.selectConversation(conversation.id) } }
                } label: { Image(systemName: "clock.arrow.circlepath") }.menuStyle(.borderlessButton).fixedSize().help("对话历史")
                tool("chevron.right", label: "收起 Pi") { piVisible = false }
            }.padding(15)
            Divider()
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 22) {
                        ForEach(pi.messages) { message in
                            if !message.text.isEmpty {
                                VStack(alignment: .leading, spacing: 7) {
                                    ForEach(message.context) { excerpt in
                                        Button(excerpt.fileURL.lastPathComponent) { model.openDocument(excerpt.fileURL) }.buttonStyle(.plain).font(.system(size: 10)).foregroundStyle(theme.caption)
                                    }
                                    Text(message.text).font(.system(size: 13)).lineSpacing(5).textSelection(.enabled)
                                    if message.role == "assistant" && !pi.isRunning {
                                        HStack {
                                            Button("复制") { copy(message.text) }
                                            Button("插入记录草稿") {
                                                model.draft += model.draft.isEmpty ? message.text : "\n\n" + message.text
                                                if model.openedDocument != nil { model.navigate(to: model.selection) }
                                                editorFocused = true; agentFocused = false
                                            }
                                            Button("存为文档") { saveMarkdown(message.text, name: "整理结果.md", onError: { pi.error = $0 }) }
                                        }.buttonStyle(.plain).font(.system(size: 10)).foregroundStyle(theme.caption)
                                    }
                                }.padding(message.role == "user" ? 12 : 0).frame(maxWidth: .infinity, alignment: .leading)
                                    .background(message.role == "user" ? theme.border.opacity(0.2) : .clear).clipShape(RoundedRectangle(cornerRadius: 9))
                            }
                        }
                        if let activity = pi.activity { Text(activity).font(.system(size: 10)).foregroundStyle(theme.caption) }
                        if pi.isRunning { ProgressView().controlSize(.small) }
                        Color.clear.frame(height: 1).id("pi-bottom")
                    }.padding(17)
                }.onChange(of: pi.messages.last?.text) { _ in proxy.scrollTo("pi-bottom", anchor: .bottom) }
            }
            if let error = pi.error {
                errorMessage(error).padding(.horizontal, 14)
                if !pi.messages.isEmpty { Button("恢复输入") { pi.restoreLastRequest() }.buttonStyle(.plain).font(.system(size: 11)).padding(.bottom, 8) }
            }
            VStack(alignment: .leading, spacing: 0) {
                ForEach(pi.context) { excerpt in contextRow(excerpt) }
                CaptureTextEditor(text: $pi.draft, isFocused: $agentFocused, placeholder: "", theme: settings.appTheme.editor, onPasteImages: nil)
                    .frame(height: 94).onChange(of: agentFocused) { if $0 { editorFocused = false; editFocused = false; documentFocused = false; searchFocused = false } }
                HStack {
                    tool("plus", label: "添加上下文文件", action: attachDocument)
                    Spacer()
                    if pi.isRunning { tool("stop.fill", label: "停止生成") { pi.stop() } }
                    else { tool("arrow.up.circle.fill", label: "发送给 Pi") { pi.send() }.disabled(pi.draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty) }
                }.padding(.horizontal, 14).padding(.bottom, 12)
            }.background(theme.surface).clipShape(RoundedRectangle(cornerRadius: 14))
                .overlay(RoundedRectangle(cornerRadius: 14).stroke(theme.border, lineWidth: 1)).padding(12)
        }.background(theme.chromeBackground)
    }

    private func contextRow(_ excerpt: LibraryContext) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack(spacing: 6) {
                Button { expandedContext = expandedContext == excerpt.id ? nil : excerpt.id } label: {
                    Label(excerpt.fileURL.lastPathComponent, systemImage: "doc.text").lineLimit(1)
                }.buttonStyle(.plain)
                Spacer()
                tool("xmark", label: "移除上下文") { pi.context.removeAll { $0.id == excerpt.id } }
            }.font(.system(size: 11))
            if expandedContext == excerpt.id {
                Text(excerpt.text).font(.system(size: 11)).lineLimit(6).textSelection(.enabled)
                Button("查看原文") { model.openDocument(excerpt.fileURL) }.buttonStyle(.plain).font(.system(size: 10))
            }
        }.padding(11).background(theme.border.opacity(0.16)).clipShape(RoundedRectangle(cornerRadius: 7)).padding(8)
    }

    private func tool(_ icon: String, label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) { Image(systemName: icon).frame(width: 22, height: 22).contentShape(Rectangle()) }
            .buttonStyle(.plain).foregroundStyle(theme.textSecondary).help(label).accessibilityLabel(label)
    }
    private func timestamp(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "HH:mm"
        if Calendar.current.isDateInToday(date) { return "今天 " + formatter.string(from: date) }
        if Calendar.current.isDateInYesterday(date) { return "昨天 " + formatter.string(from: date) }
        formatter.dateFormat = "yyyy-MM-dd HH:mm"
        return formatter.string(from: date)
    }
    private func errorMessage(_ text: String) -> some View {
        Text(text).font(.system(size: 11)).foregroundStyle(theme.textSecondary).padding(10).frame(maxWidth: .infinity, alignment: .leading)
    }
    private func navigate(_ filter: MemoFilter) { preserveEditingDraft(); relinquishEditors(); selection = nil; model.navigate(to: filter) }
    private func relinquishEditors() { editorFocused = false; documentFocused = false; editFocused = false; agentFocused = false }
    private func commitFocus() { relinquishEditors(); NSApp.keyWindow?.makeFirstResponder(nil) }
    private func submitFocusedEditor() {
        if agentFocused { commitFocus(); pi.send() }
        else if editFocused { saveEditedRecord() }
        else if documentFocused { commitFocus(); _ = model.saveOpenDocument() }
        else if editorFocused { submitRecord() }
    }
    private func submitRecord() { commitFocus(); if model.save() { editorFocused = true } }
    private func beginEditing(_ record: MemoRecord) {
        preserveEditingDraft(); relinquishEditors(); selection = nil
        editingRecord = record
        editText = settings.libraryWorkspaceDrafts["edit|" + record.id] ?? record.text
        editFocused = true
    }
    private func preserveEditingDraft() {
        if let record = editingRecord {
            var drafts = settings.libraryWorkspaceDrafts; drafts["edit|" + record.id] = editText; settings.libraryWorkspaceDrafts = drafts
        }
        editingRecord = nil
    }
    private func saveEditedRecord() {
        commitFocus()
        guard let record = editingRecord else { return }
        if model.edit(record, text: editText) {
            var drafts = settings.libraryWorkspaceDrafts; drafts.removeValue(forKey: "edit|" + record.id); settings.libraryWorkspaceDrafts = drafts
            editingRecord = nil
        }
    }
    private func addContext(_ text: String, from record: MemoRecord) {
        relinquishEditors(); pi.add(LibraryContext(text: text, fileURL: record.fileURL, date: record.date)); piVisible = true; selection = nil; agentFocused = true
    }
    private func copy(_ text: String) { NSPasteboard.general.clearContents(); NSPasteboard.general.setString(text, forType: .string) }
    private func chooseLibrary() {
        let panel = NSOpenPanel(); panel.canChooseDirectories = true; panel.canChooseFiles = false; panel.prompt = "选择笔记库"
        if panel.runModal() == .OK, let url = panel.url { preserveEditingDraft(); settings.vaultPath = url.path }
    }
    private func discardDocumentDraft() {
        let alert = NSAlert()
        alert.messageText = "载入磁盘版本？"
        alert.informativeText = "当前文档的未保存草稿将被丢弃。需要保留时，请先另存草稿。"
        alert.addButton(withTitle: "载入磁盘版本")
        alert.addButton(withTitle: "取消")
        if alert.runModal() == .alertFirstButtonReturn {
            relinquishEditors()
            model.discardDocumentDraft()
        }
    }
    private func createProject() {
        let alert = NSAlert(); alert.messageText = "新建项目"; alert.addButton(withTitle: "创建"); alert.addButton(withTitle: "取消")
        let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 260, height: 24)); field.placeholderString = "项目名称"; alert.accessoryView = field
        if alert.runModal() == .alertFirstButtonReturn { preserveEditingDraft(); model.createProject(name: field.stringValue) }
    }
    private func addImage() {
        let panel = NSOpenPanel(); panel.allowedContentTypes = [.image]; panel.allowsMultipleSelection = true
        if panel.runModal() == .OK {
            let markdown = model.pasteImages(panel.urls.compactMap { NSImage(contentsOf: $0) }).joined(separator: "\n")
            if !markdown.isEmpty { model.draft += "\n" + markdown + "\n"; editorFocused = true }
        }
    }
    private func attachDocument() {
        let panel = NSOpenPanel(); panel.allowedContentTypes = [.plainText]; panel.allowsMultipleSelection = true
        if panel.runModal() == .OK {
            for file in panel.urls {
                do { pi.add(LibraryContext(text: try String(contentsOf: file, encoding: .utf8), fileURL: file, date: Date())) }
                catch { pi.error = error.localizedDescription }
            }
        }
    }
    private func saveMarkdown(_ text: String, name: String, onError: (String) -> Void) {
        let panel = NSSavePanel(); panel.allowedContentTypes = [.init(filenameExtension: "md") ?? .plainText]; panel.nameFieldStringValue = name; panel.directoryURL = model.workingDirectory
        if panel.runModal() == .OK, let url = panel.url {
            do { try text.write(to: url, atomically: true, encoding: .utf8); model.reload() }
            catch { onError(error.localizedDescription) }
        }
    }
}

private struct LibraryButtonStyle: ButtonStyle {
    let background: Color
    let foreground: Color
    @Environment(\.isEnabled) private var isEnabled
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.foregroundStyle(foreground).background(background).clipShape(RoundedRectangle(cornerRadius: 8))
            .opacity(isEnabled ? (configuration.isPressed ? 0.75 : 1) : 0.3)
    }
}
