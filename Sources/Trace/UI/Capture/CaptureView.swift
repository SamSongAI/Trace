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

    private let panelCornerRadius: CGFloat = 16
    private let sectionGridSpacing: CGFloat = 6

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
        HStack(alignment: .center, spacing: 6) {
            Text(BrandAssets.displayName)
                .font(.custom("Lora", size: 13))
                .fontWeight(.bold)
                .foregroundStyle(theme.textPrimary)
                .lineLimit(1)

            Spacer()

            Button(action: onOpenMempool) {
                Image(systemName: "cube")
                    .font(.system(size: 11, weight: .medium))
                    .imageScale(.medium)
                    .foregroundStyle(theme.iconMuted)
                    .frame(width: 24, height: 24, alignment: .center)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help("打开时间链（⌘O）")
            .accessibilityLabel("打开时间链")

            Button {
                viewModel.pinned.toggle()
            } label: {
                Image(systemName: viewModel.pinned ? "pin.fill" : "pin")
                    .font(.system(size: 11, weight: .medium))
                    .imageScale(.medium)
                    .foregroundStyle(viewModel.pinned ? theme.accent : theme.iconMuted)
                    .frame(width: 24, height: 24, alignment: .center)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help(L10n.pinPanelHelp)
            .accessibilityLabel(L10n.shortcutPinPanel)
            .accessibilityAddTraits(viewModel.pinned ? .isSelected : [])

            Button(action: onOpenSettings) {
                Image(systemName: "gearshape")
                    .font(.system(size: 11, weight: .medium))
                    .imageScale(.medium)
                    .foregroundStyle(theme.iconMuted)
                    .frame(width: 24, height: 24, alignment: .center)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help("设置（⌘,）")
            .accessibilityLabel("打开设置")

            Button(action: onClose) {
                Image(systemName: "xmark")
                    .font(.system(size: 11, weight: .medium))
                    .imageScale(.medium)
                    .foregroundStyle(theme.iconMuted)
                    .frame(width: 24, height: 24, alignment: .center)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help("收起，保留草稿（Esc）")
            .accessibilityLabel("收起快捷捕获")
        }
        .padding(.leading, 18)
        .padding(.trailing, 12)
        .padding(.top, 8)
        .frame(height: 44)
        .contentShape(Rectangle())
        .disabled(viewModel.isSending)
    }

    private var sectionBar: some View {
        sectionButtons
            .padding(.horizontal, 16)
            .padding(.top, 8)
            .padding(.bottom, 14)
            .disabled(viewModel.isSending)
    }

    private var sectionButtons: some View {
        LazyVGrid(columns: sectionGridColumns, spacing: sectionGridSpacing) {
            ForEach(settings.sections) { section in
                let isSelected = viewModel.selectedSection == section
                Button {
                    viewModel.selectedSection = section
                    inputFocused = true
                } label: {
                    Text(settings.title(for: section))
                        .multilineTextAlignment(.center)
                        .lineLimit(2)
                        .fixedSize(horizontal: false, vertical: true)
                        .font(.system(size: 12, weight: isSelected ? .semibold : .medium))
                        .foregroundStyle(isSelected ? theme.selectedText : theme.textSecondary)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 7)
                        .frame(maxWidth: .infinity)
                        .frame(minHeight: 32)
                        .background(isSelected ? theme.selectedSurface : theme.surface)
                        .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 7, style: .continuous)
                                .stroke(isSelected ? theme.selectedSurface : theme.border, lineWidth: 1)
                        )
                }
                .buttonStyle(.plain)
                .help("\(settings.title(for: section))（\(section.shortcutLabel)）")
                .accessibilityLabel("切换到分区 \(settings.title(for: section))")
                .accessibilityAddTraits(isSelected ? .isSelected : [])
            }
        }
    }

    private var sectionGridColumns: [GridItem] {
        let columnCount = NoteSection.gridColumnCount(for: settings.sections.count)
        return Array(
            repeating: GridItem(.flexible(), spacing: sectionGridSpacing, alignment: .top),
            count: columnCount
        )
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
