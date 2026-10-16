import AppKit
import SwiftUI

private typealias CaptureTheme = TraceTheme.CapturePalette

private struct SectionGridWidthPreferenceKey: PreferenceKey {
    static var defaultValue: CGFloat = 0

    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
        value = nextValue()
    }
}

private struct ThreadGridWidthPreferenceKey: PreferenceKey {
    static var defaultValue: CGFloat = 0

    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
        value = nextValue()
    }
}

struct CaptureView: View {
    @ObservedObject var viewModel: CaptureViewModel
    @ObservedObject var settings: AppSettings
    let onSave: () -> Void
    let onPasteImages: (([NSImage]) -> [String])?

    @State private var inputFocused = false
    @State private var sectionGridWidth: CGFloat = 0
    @State private var threadGridWidth: CGFloat = 0
    @State private var previewImagePath: String?
    @State private var showAgentSidebar: Bool = false
    @StateObject private var agentViewModel: AgentChatViewModel

    private var currentMode: NoteWriteMode {
        if viewModel.isAgentPresented { return .agent }
        return settings.noteWriteMode == .thread ? .thread : .dimension
    }

    private let sectionGridSpacing: CGFloat = 6
    private let minimumSectionButtonWidth: CGFloat = 92
    private let maximumSectionRows = 3

    private var theme: CaptureTheme {
        settings.appTheme.capture
    }

    init(viewModel: CaptureViewModel, settings: AppSettings, onSave: @escaping () -> Void, onPasteImages: (([NSImage]) -> [String])? = nil) {
        self.viewModel = viewModel
        self.settings = settings
        self.onSave = onSave
        self.onPasteImages = onPasteImages
        let agentVM = AgentChatViewModel(settings: settings)
        _agentViewModel = StateObject(wrappedValue: agentVM)
    }

    private var editorTheme: CaptureTextEditor.Theme {
        settings.appTheme.editor
    }

    private var editorPlaceholder: String {
        switch settings.noteWriteMode {
        case .dimension: return L10n.notePlaceholder
        case .thread: return L10n.threadPlaceholder
        case .agent: return L10n.threadPlaceholder
        }
    }

    var body: some View {
        ZStack(alignment: .leading) {
            VStack(spacing: 0) {
                header
                Divider().overlay(theme.border)
                if viewModel.isAgentPresented {
                    AgentChatView(
                        viewModel: agentViewModel,
                        settings: settings,
                        theme: theme,
                        isPresented: $viewModel.isAgentPresented
                    )
                    .frame(minHeight: 200)
                } else {
                    editor
                    if !viewModel.pastedImagePaths.isEmpty {
                        thumbnailStrip
                    }
                    switch settings.noteWriteMode {
                    case .dimension:
                        modeFooter
                            .disabled(viewModel.isSending)
                    case .thread:
                        threadFooter
                            .disabled(viewModel.isSending)
                    case .agent:
                        EmptyView()
                    }
                    captureActions
                }
            }
            .frame(minWidth: 360, minHeight: 220)
            .background(theme.panelBackground)
            .overlay(alignment: .center) {
                if let message = viewModel.toastMessage, previewImagePath == nil {
                    Text(message)
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(theme.textSecondary)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6)
                        .background(theme.surface.opacity(0.95))
                        .clipShape(Capsule())
                        .shadow(color: .black.opacity(0.15), radius: 4, y: 2)
                        .transition(.opacity)
                        .animation(.easeInOut(duration: 0.2), value: viewModel.toastMessage)
                }
            }
            .overlay {
                if let path = previewImagePath, let nsImage = NSImage(contentsOfFile: path) {
                    ZStack {
                        Color.black.opacity(0.6)
                            .ignoresSafeArea()
                            .onTapGesture {
                                withAnimation(.easeInOut(duration: 0.2)) {
                                    previewImagePath = nil
                                }
                            }

                        Image(nsImage: nsImage)
                            .resizable()
                            .aspectRatio(contentMode: .fit)
                            .padding(20)
                            .shadow(color: .black.opacity(0.3), radius: 8, y: 4)
                            .onTapGesture {
                                withAnimation(.easeInOut(duration: 0.2)) {
                                    previewImagePath = nil
                                }
                            }
                    }
                    .transition(.opacity)
                }
            }

            if showAgentSidebar && viewModel.isAgentPresented {
                AgentSidebarView(
                    viewModel: agentViewModel,
                    theme: theme,
                    onClose: {
                        withAnimation(.easeInOut(duration: 0.2)) {
                            showAgentSidebar = false
                        }
                    }
                )
                .frame(width: 180)
                .background(theme.panelBackground)
                .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                .shadow(color: .black.opacity(0.15), radius: 8, x: 2)
                .padding(.leading, 16)
                .padding(.top, 36)
                .padding(.bottom, 16)
                .transition(.move(edge: .leading).combined(with: .opacity))
                .zIndex(1)
            }
        }
        .onAppear {
            focusInputSoon()
        }
        .onChange(of: viewModel.text) { newText in
            viewModel.syncThumbnailsWithText(newText)
        }
        .onChange(of: viewModel.isAgentPresented) { presented in
            if !presented {
                showAgentSidebar = false
                agentViewModel.stop()
                if settings.aiEnabled {
                    Task { await agentViewModel.endSession() }
                }
                focusInputSoon()
            }
        }
        .onChange(of: settings.aiEnabled) { enabled in
            if !enabled { viewModel.isAgentPresented = false }
        }
        .onReceive(NotificationCenter.default.publisher(for: .traceFocusInput)) { _ in
            focusInputSoon()
        }
        .onReceive(NotificationCenter.default.publisher(for: .traceCycleMode)) { _ in
            cycleMode()
        }
        .onReceive(NotificationCenter.default.publisher(for: .traceSubmitAgent)) { _ in
            guard viewModel.isAgentPresented else { return }
            Task { await agentViewModel.send() }
        }
    }

    private var header: some View {
        HStack(spacing: 6) {
            Text(BrandAssets.displayName)
                .font(.custom("Lora", size: 13))
                .fontWeight(.bold)
                .foregroundStyle(theme.textPrimary)
                .lineLimit(1)

            HStack(spacing: 2) {
                ForEach(NoteWriteMode.allCases.filter { $0 != .agent }) { mode in
                    Button {
                        viewModel.isAgentPresented = false
                        settings.noteWriteMode = mode
                        focusInputSoon()
                    } label: {
                        Text(mode.compactTitle)
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(currentMode == mode ? theme.textPrimary : theme.textSecondary)
                            .padding(.horizontal, 7)
                            .padding(.vertical, 4)
                            .background(currentMode == mode ? theme.surface : .clear)
                            .clipShape(RoundedRectangle(cornerRadius: 5))
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(currentMode == mode ? .isSelected : [])
                }
            }
            .padding(2)
            .background(theme.surface.opacity(0.5))
            .clipShape(RoundedRectangle(cornerRadius: 7))
            .help(L10n.captureModeHelp(KeyboardShortcut(keyCode: settings.modeToggleKeyCode, modifiers: settings.modeToggleModifiers).displayLabel))

            Spacer()

            Button {
                NotificationCenter.default.post(name: .traceOpenLibrary, object: nil)
            } label: {
                Image(systemName: "rectangle.split.2x1")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(theme.iconMuted)
                    .frame(width: 24, height: 24)
            }
            .buttonStyle(.plain)
            .help("打开主窗口")
            .accessibilityLabel("打开主窗口")

            Button {
                viewModel.pinned.toggle()
            } label: {
                Image(systemName: viewModel.pinned ? "pin.fill" : "pin")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(viewModel.pinned ? theme.accent : theme.iconMuted)
                    .frame(width: 24, height: 24)
            }
            .buttonStyle(.plain)
            .help(L10n.pinPanelHelp)
            .accessibilityLabel(L10n.shortcutPinPanel)
            .accessibilityAddTraits(viewModel.pinned ? .isSelected : [])

            if settings.aiEnabled {
                Button {
                    viewModel.isAgentPresented.toggle()
                } label: {
                    Image(systemName: "brain.head.profile")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(viewModel.isAgentPresented ? theme.accent : theme.iconMuted)
                        .frame(width: 24, height: 24)
                }
                .buttonStyle(.plain)
                .help(viewModel.isAgentPresented ? L10n.closeAI : L10n.aiAgentTooltip)
                .accessibilityLabel(viewModel.isAgentPresented ? L10n.closeAI : L10n.ai)
                .accessibilityAddTraits(viewModel.isAgentPresented ? .isSelected : [])
            }

            if viewModel.isAgentPresented {
                Button {
                    withAnimation(.easeInOut(duration: 0.2)) {
                        showAgentSidebar.toggle()
                    }
                } label: {
                    Image(systemName: "sidebar.left")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(showAgentSidebar ? theme.accent : theme.iconMuted)
                        .frame(width: 24, height: 24)
                }
                .buttonStyle(.plain)
                .help(L10n.captureHistory)
                .accessibilityLabel(L10n.captureHistory)
            }

            Button {
                NotificationCenter.default.post(name: .traceOpenSettings, object: nil)
            } label: {
                Image(systemName: "gearshape")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(theme.iconMuted)
                    .frame(width: 24, height: 24)
            }
            .buttonStyle(.plain)
            .help(L10n.settingsTooltip)
            .accessibilityLabel(L10n.settingsTooltip)
        }
        .padding(.horizontal, 12)
        .frame(height: 40)
        .background(theme.chromeBackground)
        .disabled(viewModel.isSending)
    }

    private func cycleMode() {
        viewModel.isAgentPresented = false
        settings.noteWriteMode = settings.noteWriteMode == .thread ? .dimension : .thread
        focusInputSoon()
    }

    private var captureIssue: String? {
        if let issue = settings.vaultPathValidationIssue { return issue.message }
        if settings.noteWriteMode == .thread, viewModel.selectedThread == nil { return L10n.noThreadSelected }
        if viewModel.destinationURL == nil { return L10n.invalidTargetFolder }
        return nil
    }

    private var destinationName: String {
        settings.noteWriteMode == .thread
            ? (viewModel.selectedThread?.name ?? "")
            : settings.title(for: viewModel.selectedSection)
    }

    private var saveShortcutLabel: String {
        KeyboardShortcut(keyCode: settings.sendNoteKeyCode, modifiers: settings.sendNoteModifiers).displayLabel
    }

    private var captureActions: some View {
        VStack(spacing: 0) {
            Divider().overlay(theme.border)
            HStack(spacing: 10) {
                if let issue = captureIssue {
                    Text(issue)
                        .font(.system(size: 11))
                        .foregroundStyle(theme.textSecondary)
                        .lineLimit(2)
                        .frame(maxWidth: .infinity, alignment: .leading)

                    Button(L10n.openSettings) {
                        NotificationCenter.default.post(name: .traceOpenSettings, object: SettingsPage.notes)
                    }
                    .buttonStyle(TraceSettingsButtonStyle(.primary, palette: settings.appTheme.settings))
                } else {
                    if let url = viewModel.destinationURL {
                        VStack(alignment: .leading, spacing: 3) {
                            Text(viewModel.text.isEmpty && viewModel.lastSavedURL == url ? L10n.captureSaved : L10n.captureDestination(destinationName))
                                .font(.system(size: 10))
                                .foregroundStyle(theme.textSecondary)
                            Text(url.lastPathComponent)
                                .font(.system(size: 11, weight: .medium))
                                .foregroundStyle(theme.textPrimary)
                                .lineLimit(1)
                                .truncationMode(.middle)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .help(url.path)
                        .accessibilityElement(children: .combine)
                        .accessibilityLabel("\(L10n.captureDestination(destinationName))，\(url.path)")

                        if FileManager.default.fileExists(atPath: url.path) {
                            Button {
                                if !NSWorkspace.shared.open(url) {
                                    viewModel.showToast(L10n.openNoteFailed, duration: 4)
                                }
                            } label: {
                                Image(systemName: "arrow.up.forward.app")
                                    .font(.system(size: 13))
                                    .frame(width: 24, height: 28)
                            }
                            .buttonStyle(.plain)
                            .foregroundStyle(theme.textSecondary)
                            .help(L10n.openNote)
                            .accessibilityLabel(L10n.openNote)
                        }
                    }

                    Button(action: onSave) {
                        HStack(spacing: 6) {
                            Text(viewModel.isSending ? L10n.captureSaving : L10n.save)
                            Text(saveShortcutLabel)
                                .font(.system(size: 10))
                                .opacity(0.7)
                        }
                    }
                    .buttonStyle(TraceSettingsButtonStyle(.primary, palette: settings.appTheme.settings))
                    .disabled(viewModel.isSending || viewModel.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    .help(L10n.captureSaveHelp(saveShortcutLabel))
                    .accessibilityLabel(L10n.save)
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
        }
        .background(theme.chromeBackground)
    }

    private var editor: some View {
        CaptureTextEditor(
            text: $viewModel.text,
            isFocused: $inputFocused,
            placeholder: editorPlaceholder,
            theme: editorTheme,
            onPasteImages: onPasteImages
        )
        .disabled(viewModel.isSending)
        .background(theme.panelBackground)
        .opacity(viewModel.isSending ? 0.3 : 1.0)
        .animation(.easeOut(duration: 0.2), value: viewModel.isSending)
    }

    private var thumbnailStrip: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                ForEach(viewModel.pastedImagePaths.indices, id: \.self) { index in
                    let path = viewModel.pastedImagePaths[index]
                    if let nsImage = NSImage(contentsOfFile: path) {
                        ZStack(alignment: .topTrailing) {
                            Image(nsImage: nsImage)
                                .resizable()
                                .aspectRatio(contentMode: .fill)
                                .frame(width: 48, height: 48)
                                .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                                .overlay(
                                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                                        .stroke(theme.border, lineWidth: 1)
                                )
                                .help(path as String)
                                .onTapGesture {
                                    withAnimation(.easeInOut(duration: 0.2)) {
                                        previewImagePath = path
                                    }
                                }

                            Button {
                                removeThumbnail(at: index)
                            } label: {
                                Image(systemName: "xmark.circle.fill")
                                    .font(.system(size: 12))
                                    .foregroundStyle(theme.textSecondary, theme.surface)
                            }
                            .buttonStyle(.plain)
                            .padding(2)
                        }
                    }
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
        }
        .frame(height: 60)
        .background(theme.surface.opacity(0.4))
        .overlay(Divider().overlay(theme.border), alignment: .top)
    }

    private func removeThumbnail(at index: Int) {
        guard viewModel.pastedImagePaths.indices.contains(index) else { return }
        let markdown = viewModel.pastedImageMarkdowns[index]
        viewModel.pastedImagePaths.remove(at: index)
        viewModel.pastedImageMarkdowns.remove(at: index)
        if !markdown.isEmpty {
            viewModel.text = viewModel.text
                .replacingOccurrences(of: markdown + "\n", with: "")
                .replacingOccurrences(of: markdown, with: "")
        }
    }

    private var modeFooter: some View {
        sectionBar
            .background(theme.chromeBackground)
    }

    private var threadFooter: some View {
        threadBar
            .background(theme.chromeBackground)
    }

    private var threadBar: some View {
        VStack(spacing: 0) {
            Divider().overlay(theme.border)

            threadButtons
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
        }
        .onPreferenceChange(ThreadGridWidthPreferenceKey.self) { width in
            threadGridWidth = width
        }
    }

    private var threadButtons: some View {
        LazyVGrid(columns: threadGridColumns, spacing: sectionGridSpacing) {
            ForEach(Array(settings.threadConfigs.sorted(by: { $0.order < $1.order }).enumerated()), id: \.element.id) { index, thread in
                Button {
                    viewModel.selectedThread = thread
                } label: {
                    Text(thread.name)
                        .lineLimit(1)
                    .font(.system(size: 12, weight: viewModel.selectedThread?.id == thread.id ? .semibold : .medium))
                    .foregroundStyle(viewModel.selectedThread?.id == thread.id ? theme.selectedText : theme.textSecondary)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 8)
                    .frame(maxWidth: .infinity)
                    .frame(minHeight: 34)
                    .background(viewModel.selectedThread?.id == thread.id ? theme.accentStrong : theme.surface.opacity(0.6))
                    .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
                }
                .buttonStyle(.plain)
            }
        }
        .background(
            GeometryReader { proxy in
                Color.clear.preference(key: ThreadGridWidthPreferenceKey.self, value: proxy.size.width)
            }
        )
    }

    private var threadGridColumns: [GridItem] {
        let columnCount = threadColumnCount(for: threadGridWidth, itemCount: settings.threadConfigs.count)
        return Array(
            repeating: GridItem(.flexible(), spacing: sectionGridSpacing, alignment: .top),
            count: columnCount
        )
    }

    private func threadColumnCount(for width: CGFloat, itemCount: Int) -> Int {
        guard itemCount > 0 else { return 1 }

        let minimumColumnsForThreeRows = Int(ceil(Double(itemCount) / Double(maximumSectionRows)))
        guard width > 0 else { return min(itemCount, max(1, minimumColumnsForThreeRows)) }

        let widthBasedColumns = max(
            1,
            Int((width + sectionGridSpacing) / (minimumSectionButtonWidth + sectionGridSpacing))
        )
        return min(itemCount, max(minimumColumnsForThreeRows, widthBasedColumns))
    }

    private var sectionBar: some View {
        VStack(spacing: 0) {
            Divider().overlay(theme.border)

            sectionButtons
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
        }
        .onPreferenceChange(SectionGridWidthPreferenceKey.self) { width in
            sectionGridWidth = width
        }
    }

    private var sectionButtons: some View {
        LazyVGrid(columns: sectionGridColumns, spacing: sectionGridSpacing) {
            ForEach(settings.sections) { section in
                Button {
                    viewModel.selectedSection = section
                } label: {
                    Text(settings.title(for: section))
                        .multilineTextAlignment(.center)
                        .lineLimit(2)
                        .fixedSize(horizontal: false, vertical: true)
                        .font(.system(size: 12, weight: viewModel.selectedSection == section ? .semibold : .medium))
                        .foregroundStyle(viewModel.selectedSection == section ? theme.selectedText : theme.textSecondary)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 8)
                        .frame(maxWidth: .infinity)
                        .frame(minHeight: 34)
                        .background(viewModel.selectedSection == section ? theme.accentStrong : theme.surface.opacity(0.6))
                        .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
                }
                .buttonStyle(.plain)
            }
        }
        .background(
            GeometryReader { proxy in
                Color.clear.preference(key: SectionGridWidthPreferenceKey.self, value: proxy.size.width)
            }
        )
    }

    private var sectionGridColumns: [GridItem] {
        let columnCount = sectionColumnCount(for: sectionGridWidth, itemCount: settings.sections.count)
        return Array(
            repeating: GridItem(.flexible(), spacing: sectionGridSpacing, alignment: .top),
            count: columnCount
        )
    }

    private func sectionColumnCount(for width: CGFloat, itemCount: Int) -> Int {
        guard itemCount > 0 else { return 1 }

        let minimumColumnsForThreeRows = Int(ceil(Double(itemCount) / Double(maximumSectionRows)))
        guard width > 0 else { return min(itemCount, max(1, minimumColumnsForThreeRows)) }

        let widthBasedColumns = max(
            1,
            Int((width + sectionGridSpacing) / (minimumSectionButtonWidth + sectionGridSpacing))
        )
        return min(itemCount, max(minimumColumnsForThreeRows, widthBasedColumns))
    }

    private func focusInputSoon() {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) {
            inputFocused = true
        }
    }
}

