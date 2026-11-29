import AppKit
import SwiftUI

/// Quick capture has one destination and one job: save a thought to today's daily note.
struct CaptureView: View {
    @ObservedObject var viewModel: CaptureViewModel
    @ObservedObject var settings: AppSettings
    let onSave: () -> Void
    let onClose: () -> Void
    let onOpenSettings: () -> Void
    let onPasteImages: (([NSImage]) -> [String])?
    @State private var inputFocused = false
    private var theme: TraceTheme.CapturePalette { settings.appTheme.capture }

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider().overlay(theme.border)
            CaptureTextEditor(text: $viewModel.text, isFocused: $inputFocused,
                              placeholder: "记下此刻的想法…", theme: settings.appTheme.editor,
                              onPasteImages: onPasteImages)
                .disabled(viewModel.isSending)
                .frame(minHeight: 120)
            if !viewModel.pastedImagePaths.isEmpty { thumbnailStrip }
            if let error = viewModel.errorMessage {
                HStack(alignment: .top) {
                    Text(error).font(.system(size: 12)).foregroundStyle(theme.textSecondary)
                    if !settings.hasValidVaultPath {
                        Button("打开设置", action: onOpenSettings)
                    }
                }.padding(.horizontal, 16).padding(.bottom, 8)
            }
            Divider().overlay(theme.border)
            HStack {
                if let message = viewModel.toastMessage {
                    Text(message).font(.system(size: 11)).foregroundStyle(theme.textSecondary)
                } else {
                    Text(footerDestinationText)
                        .font(.system(size: 11)).foregroundStyle(theme.textSecondary)
                        .lineLimit(1).truncationMode(.middle)
                        .help(footerDestinationHelp)
                }
                Spacer(minLength: 8)
                Button(action: onSave) {
                    HStack(spacing: 8) {
                        Text(viewModel.isSending ? "保存中…" : "保存").font(.system(size: 13, weight: .medium))
                        Text("⌘↵").font(.system(size: 11)).opacity(0.65)
                    }
                }.buttonStyle(.borderedProminent).controlSize(.large).tint(theme.accentStrong)
                    .disabled(viewModel.isSending || viewModel.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    .accessibilityLabel("保存到今日日记")
            }.padding(.horizontal, 12).padding(.vertical, 10).background(theme.chromeBackground)
        }
        .frame(minWidth: 360, minHeight: 220)
        .background(theme.panelBackground)
        .clipShape(RoundedRectangle(cornerRadius: 12))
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
        .onAppear { inputFocused = true }
        .onChange(of: viewModel.text) { viewModel.syncThumbnailsWithText($0) }
        .onReceive(NotificationCenter.default.publisher(for: .traceFocusInput)) { _ in inputFocused = true }
    }

    private var footerDestinationText: String {
        guard settings.hasVaultPath else { return "未配置笔记库" }
        return settings.dailyNotePreviewRelativePath(for: viewModel.currentDate)
    }

    private var footerDestinationHelp: String {
        guard settings.hasVaultPath else { return "请先在设置中选择笔记库文件夹" }
        let vaultRoot = settings.vaultPath.trimmingCharacters(in: .whitespacesAndNewlines)
        let relativePath = settings.dailyNotePreviewRelativePath(for: viewModel.currentDate)
        return "\(vaultRoot)/\(relativePath)"
    }

    private var header: some View {
        HStack(spacing: 6) {
            Text(BrandAssets.displayName)
                .font(.custom("Lora", size: 13))
                .fontWeight(.bold)
                .foregroundStyle(theme.textPrimary)
                .lineLimit(1)

            Spacer()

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

            Button(action: onOpenSettings) {
                Image(systemName: "gearshape")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(theme.iconMuted)
                    .frame(width: 24, height: 24)
            }
            .buttonStyle(.plain)
            .help("设置（⌘,）")
            .accessibilityLabel("打开设置")

            Button(action: onClose) {
                Image(systemName: "xmark").font(.system(size: 11, weight: .medium))
                    .foregroundStyle(theme.iconMuted).frame(width: 24, height: 24)
            }.buttonStyle(.plain).help("收起，保留草稿（Esc）").accessibilityLabel("收起快捷捕获")
        }
        .padding(.horizontal, 12).frame(height: 40)
        .background(theme.chromeBackground).disabled(viewModel.isSending)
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
}
