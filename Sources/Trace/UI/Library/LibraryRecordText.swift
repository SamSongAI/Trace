import AppKit
import SwiftUI

/// Native selection stays inside the source text; only an explicit action sends it to Pi.
struct LibraryRecordText: NSViewRepresentable {
    let text: String
    let theme: TraceTheme.CapturePalette
    let onSelect: () -> Void
    let onSelection: (String) -> Void
    let onContext: (String) -> Void
    let onEdit: () -> Void
    let onReveal: () -> Void

    func makeNSView(context: Context) -> RecordTextView {
        let view = RecordTextView()
        view.isEditable = false; view.isSelectable = true; view.isRichText = false
        view.drawsBackground = false
        view.textContainerInset = .zero
        view.textContainer?.lineFragmentPadding = 0
        view.textContainer?.widthTracksTextView = true
        view.isHorizontallyResizable = false
        view.isVerticallyResizable = true
        view.autoresizingMask = [.width]
        view.setAccessibilityLabel("记录正文")
        return view
    }

    func updateNSView(_ view: RecordTextView, context: Context) {
        if view.string != text {
            let paragraph = NSMutableParagraphStyle(); paragraph.lineSpacing = 6
            view.textStorage?.setAttributedString(NSAttributedString(string: text, attributes: [
                .font: NSFont.systemFont(ofSize: 15), .foregroundColor: NSColor(theme.textPrimary), .paragraphStyle: paragraph
            ]))
        }
        view.textColor = NSColor(theme.textPrimary)
        view.onSelect = onSelect; view.onSelection = onSelection
        view.onContext = onContext; view.onEdit = onEdit; view.onReveal = onReveal
    }

    func sizeThatFits(_ proposal: ProposedViewSize, nsView: RecordTextView, context: Context) -> CGSize? {
        guard let width = proposal.width, width > 0, let container = nsView.textContainer, let layout = nsView.layoutManager else { return nil }
        nsView.setFrameSize(NSSize(width: width, height: nsView.frame.height))
        container.containerSize = NSSize(width: width, height: .greatestFiniteMagnitude)
        layout.ensureLayout(for: container)
        return CGSize(width: width, height: max(24, ceil(layout.usedRect(for: container).height) + 2))
    }
}

final class RecordTextView: NSTextView {
    var onSelect: (() -> Void)?
    var onSelection: ((String) -> Void)?
    var onContext: ((String) -> Void)?
    var onEdit: (() -> Void)?
    var onReveal: (() -> Void)?
    var excerpt: String {
        let range = selectedRange()
        guard range.location != NSNotFound, range.length > 0, NSMaxRange(range) <= (string as NSString).length else { return "" }
        return (string as NSString).substring(with: range)
    }
    override func mouseDown(with event: NSEvent) {
        super.mouseDown(with: event)
        if excerpt.isEmpty { onSelect?() }
        onSelection?(excerpt)
    }
    override func keyUp(with event: NSEvent) { super.keyUp(with: event); onSelection?(excerpt) }
    override func menu(for event: NSEvent) -> NSMenu? {
        let menu = NSMenu()
        if !excerpt.isEmpty { add("加入 Pi 上下文", action: #selector(addContext), to: menu); menu.addItem(.separator()) }
        add("复制", action: #selector(copyRecord), to: menu)
        add("编辑记录", action: #selector(editRecord), to: menu)
        add("查看原文", action: #selector(revealRecord), to: menu)
        return menu
    }
    @objc private func addContext() { if !excerpt.isEmpty { onContext?(excerpt) } }
    @objc private func copyRecord() { NSPasteboard.general.clearContents(); NSPasteboard.general.setString(excerpt.isEmpty ? string : excerpt, forType: .string) }
    @objc private func editRecord() { onEdit?() }
    @objc private func revealRecord() { onReveal?() }
    private func add(_ title: String, action: Selector, to menu: NSMenu) {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: ""); item.target = self; menu.addItem(item)
    }
}
