import AppKit
import SwiftUI

/// Keyboard-first quick capture panel with bottom quick-section pills (⌘1–⌘9) and ⌘↵ save.
struct CaptureView: View {
    @ObservedObject var viewModel: CaptureViewModel
    @ObservedObject var settings: AppSettings
    let onClose: () -> Void
    let onOpenMempool: () -> Void
    let onOpenSettings: () -> Void
    let onPasteImages: (([NSImage]) -> [String])?
    var onRemoveImage: ((String) -> Void)? = nil

    @State private var inputFocused = false
    @State private var isHeaderHovered = false

    private let panelCornerRadius: CGFloat = 16
    private let sectionPillSpacing: CGFloat = 6

    private var theme: TraceTheme.CapturePalette { settings.appTheme.capture }

    var body: some View {
        VStack(spacing: 0) {
            header
            CaptureTextEditor(
                text: $viewModel.text,
                isFocused: $inputFocused,
                placeholder: "记下此刻的想法…",
                theme: settings.appTheme.editor,
                onPasteImages: onPasteImages
            )
            .disabled(viewModel.isSending)
            .frame(minHeight: 120)

            if !viewModel.pastedImagePaths.isEmpty {
                thumbnailStrip
            }

            if let error = viewModel.errorMessage {
                HStack(alignment: .top) {
                    Text(error)
                        .font(.system(size: 12))
                        .foregroundStyle(theme.textSecondary)
                    Spacer(minLength: 8)
                    if !settings.hasValidVaultPath {
                        Button("打开设置", action: onOpenSettings)
                    }
                }
                .padding(.horizontal, 18)
                .padding(.bottom, 8)
            }

            sectionBar
        }
        .frame(minWidth: 360, minHeight: 240)
        .background(theme.panelBackground)
        .overlay(alignment: .center) {
            if let message = viewModel.toastMessage, viewModel.previewImagePath == nil {
                Text(message)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(theme.textSecondary)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
                    .background(theme.surface.opacity(0.95))
                    .clipShape(Capsule())
                    .overlay(Capsule().stroke(theme.border, lineWidth: 1))
                    .shadow(color: .black.opacity(0.15), radius: 4, y: 2)
                    .allowsHitTesting(false)
                    .transition(.opacity)
                    .animation(.easeInOut(duration: 0.2), value: viewModel.toastMessage)
            }
        }
        .overlay {
            if let path = viewModel.previewImagePath, let nsImage = NSImage(contentsOfFile: path) {
                ZStack {
                    Color.black.opacity(0.6)
                        .ignoresSafeArea()
                        .onTapGesture {
                            withAnimation(.easeInOut(duration: 0.2)) {
                                viewModel.previewImagePath = nil
                            }
                        }

                    Image(nsImage: nsImage)
                        .resizable()
                        .aspectRatio(contentMode: .fit)
                        .padding(20)
                        .shadow(color: .black.opacity(0.3), radius: 8, y: 4)
                        .onTapGesture {
                            withAnimation(.easeInOut(duration: 0.2)) {
                                viewModel.previewImagePath = nil
                            }
                        }
                }
                .transition(.opacity)
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: panelCornerRadius, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: panelCornerRadius, style: .continuous)
                .strokeBorder(theme.border.opacity(0.8), lineWidth: 1)
                .allowsHitTesting(false)
        }
        .onAppear { inputFocused = true }
        .onChange(of: viewModel.text) { viewModel.syncThumbnailsWithText($0) }
        .onReceive(NotificationCenter.default.publisher(for: .traceFocusInput)) { _ in inputFocused = true }
    }

    private var header: some View {
        HStack(alignment: .center, spacing: 4) {
            Text(BrandAssets.displayName)
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(theme.iconMuted)
                .lineLimit(1)

            Spacer()

            HStack(alignment: .center, spacing: 4) {
                HeaderIconButton(
                    systemName: "cube",
                    theme: theme,
                    action: onOpenMempool
                )
                .help("打开时间链（⌘O）")
                .accessibilityLabel("打开时间链")

                HeaderIconButton(
                    systemName: "gearshape",
                    theme: theme,
                    action: onOpenSettings
                )
                .help("设置（⌘,）")
                .accessibilityLabel("打开设置")
            }
            .opacity(isHeaderHovered ? 1 : 0)
            .animation(.easeInOut(duration: 0.15), value: isHeaderHovered)

            HeaderIconButton(
                systemName: viewModel.pinned ? "pin.fill" : "pin",
                isActive: viewModel.pinned,
                theme: theme
            ) {
                viewModel.pinned.toggle()
            }
            .help(L10n.pinPanelHelp)
            .accessibilityLabel(L10n.shortcutPinPanel)
            .accessibilityAddTraits(viewModel.pinned ? .isSelected : [])

            HeaderIconButton(
                systemName: "xmark",
                theme: theme,
                action: onClose
            )
            .help("收起，保留草稿（Esc）")
            .accessibilityLabel("收起快捷捕获")
        }
        .padding(.leading, 18)
        .padding(.trailing, 11)
        .padding(.top, 8)
        .frame(height: 44)
        .contentShape(Rectangle())
        .onHover { hovering in
            isHeaderHovered = hovering
        }
        .disabled(viewModel.isSending)
    }

    private var sectionBar: some View {
        sectionButtons
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 18)
            .padding(.top, 6)
            .padding(.bottom, 14)
            .disabled(viewModel.isSending)
    }

    private var sectionButtons: some View {
        SectionFlowLayout(horizontalSpacing: sectionPillSpacing, verticalSpacing: sectionPillSpacing) {
            ForEach(settings.sections) { section in
                let isSelected = viewModel.selectedSection == section
                SectionPillButton(
                    title: settings.title(for: section),
                    isSelected: isSelected,
                    theme: theme,
                    isDarkPreset: settings.appTheme.preset == .dark
                ) {
                    viewModel.selectedSection = section
                    inputFocused = true
                }
                .help("\(settings.title(for: section))（\(section.shortcutLabel)）")
                .accessibilityLabel("切换到分区 \(settings.title(for: section))")
                .accessibilityAddTraits(isSelected ? .isSelected : [])
            }
        }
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
                                        viewModel.previewImagePath = path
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
            .padding(.horizontal, 18)
            .padding(.vertical, 6)
        }
        .frame(height: 60)
    }

    private func removeThumbnail(at index: Int) {
        guard viewModel.pastedImagePaths.indices.contains(index),
              viewModel.pastedImageMarkdowns.indices.contains(index) else { return }
        let removedPath = viewModel.pastedImagePaths.remove(at: index)
        let markdown = viewModel.pastedImageMarkdowns.remove(at: index)
        if !markdown.isEmpty {
            viewModel.text = viewModel.text
                .replacingOccurrences(of: markdown + "\n", with: "")
                .replacingOccurrences(of: markdown, with: "")
        }
        if !viewModel.pastedImagePaths.contains(removedPath) {
            onRemoveImage?(removedPath)
        }
    }
}

private struct HeaderIconButton: View {
    let systemName: String
    var isActive: Bool = false
    let theme: TraceTheme.CapturePalette
    let action: () -> Void

    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            Image(systemName: systemName)
                .font(.system(size: 11.5, weight: .medium))
                .imageScale(.medium)
                .foregroundStyle(foregroundColor)
                .frame(width: 26, height: 26, alignment: .center)
                .background(
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .fill(backgroundColor)
                )
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering in
            withAnimation(.easeInOut(duration: 0.12)) {
                isHovered = hovering
            }
        }
    }

    private var foregroundColor: Color {
        if isActive {
            return theme.accentStrong
        }
        return isHovered ? theme.textPrimary : theme.iconMuted
    }

    private var backgroundColor: Color {
        if isHovered {
            return theme.textPrimary.opacity(0.08)
        }
        if isActive {
            return theme.textPrimary.opacity(0.06)
        }
        return .clear
    }
}

private struct SectionPillButton: View {
    let title: String
    let isSelected: Bool
    let theme: TraceTheme.CapturePalette
    let isDarkPreset: Bool
    let action: () -> Void

    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            Text(title)
                .lineLimit(1)
                .truncationMode(.tail)
                .font(.system(size: 12, weight: isSelected ? .medium : .regular))
                .foregroundStyle(foregroundColor)
                .padding(.horizontal, 11)
                .padding(.vertical, 5)
                .frame(minWidth: 32, minHeight: 26)
                .background(Capsule().fill(backgroundColor))
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .animation(.easeOut(duration: 0.14), value: isSelected)
        .onHover { hovering in
            withAnimation(.easeInOut(duration: 0.12)) {
                isHovered = hovering
            }
        }
    }

    private var foregroundColor: Color {
        if isSelected {
            return theme.selectedText
        }
        if isHovered {
            return theme.textPrimary
        }
        return theme.textSecondary.opacity(isDarkPreset ? 0.72 : 0.82)
    }

    private var backgroundColor: Color {
        if isSelected {
            return theme.selectedSurface
        }
        if isHovered {
            return theme.textPrimary.opacity(isDarkPreset ? 0.12 : 0.085)
        }
        return theme.textPrimary.opacity(isDarkPreset ? 0.07 : 0.045)
    }
}

private struct SectionFlowLayout: Layout {
    var horizontalSpacing: CGFloat = 6
    var verticalSpacing: CGFloat = 6

    private struct RowElement {
        let subview: LayoutSubview
        let size: CGSize
    }

    private struct Row {
        var elements: [RowElement] = []
        var width: CGFloat = 0
        var height: CGFloat = 0
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let maxWidth = proposal.width ?? .infinity
        let rows = computeRows(maxWidth: maxWidth, subviews: subviews)
        guard !rows.isEmpty else { return .zero }

        let totalHeight = rows.enumerated().reduce(CGFloat(0)) { partial, item in
            let (index, row) = item
            return partial + row.height + (index > 0 ? verticalSpacing : 0)
        }
        let widestRow = rows.map(\.width).max() ?? 0
        return CGSize(width: proposal.width ?? widestRow, height: totalHeight)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let rows = computeRows(maxWidth: bounds.width, subviews: subviews)
        var y = bounds.minY

        for row in rows {
            var x = bounds.minX
            for element in row.elements {
                element.subview.place(
                    at: CGPoint(x: x, y: y + (row.height - element.size.height) / 2),
                    anchor: .topLeading,
                    proposal: ProposedViewSize(width: element.size.width, height: element.size.height)
                )
                x += element.size.width + horizontalSpacing
            }
            y += row.height + verticalSpacing
        }
    }

    private func computeRows(maxWidth: CGFloat, subviews: Subviews) -> [Row] {
        var rows: [Row] = []
        var currentRow = Row()

        for subview in subviews {
            let ideal = subview.sizeThatFits(.unspecified)
            let clampedWidth = maxWidth.isFinite ? min(ideal.width, max(0, maxWidth)) : ideal.width
            let size = ideal.width > clampedWidth
                ? subview.sizeThatFits(ProposedViewSize(width: clampedWidth, height: nil))
                : ideal

            let nextWidth = currentRow.elements.isEmpty
                ? size.width
                : currentRow.width + horizontalSpacing + size.width

            if !currentRow.elements.isEmpty, nextWidth > maxWidth {
                rows.append(currentRow)
                currentRow = Row(
                    elements: [RowElement(subview: subview, size: size)],
                    width: size.width,
                    height: size.height
                )
            } else {
                currentRow.elements.append(RowElement(subview: subview, size: size))
                currentRow.width = nextWidth
                currentRow.height = max(currentRow.height, size.height)
            }
        }

        if !currentRow.elements.isEmpty {
            rows.append(currentRow)
        }
        return rows
    }
}
