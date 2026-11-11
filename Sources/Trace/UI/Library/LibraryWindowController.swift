import AppKit
import Combine
import SwiftUI

final class LibraryWindowController: NSWindowController, NSWindowDelegate, NSToolbarDelegate {
    private let model: MemoLibraryModel
    private let coordinator: WorkspaceCoordinator
    private let workspace: WorkspaceWebHost
    private var themeSubscription: AnyCancellable?

    init(settings: AppSettings, model: MemoLibraryModel, onPiConfiguration: @escaping () -> Void) {
        self.model = model
        coordinator = WorkspaceCoordinator(settings: settings, model: model, onPiConfiguration: onPiConfiguration)
        workspace = WorkspaceWebHost(coordinator: coordinator)
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1080, height: 790),
                              styleMask: [.titled, .closable, .miniaturizable, .resizable], backing: .buffered, defer: false)
        window.title = "Trace"
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        window.isReleasedWhenClosed = false
        window.contentMinSize = NSSize(width: 860, height: 580)
        window.center()
        window.setFrameAutosaveName("Trace.LibraryWindow")
        window.contentView = workspace
        super.init(window: window)
        window.delegate = self
        let toolbar = NSToolbar(identifier: "Trace.LibraryToolbar")
        toolbar.delegate = self
        toolbar.displayMode = .iconOnly
        window.toolbarStyle = .unifiedCompact
        window.toolbar = toolbar
        themeSubscription = settings.$appThemePreset.sink { [weak window] preset in
            window?.appearance = NSAppearance(named: preset == .dark ? .darkAqua : .aqua)
            window?.backgroundColor = NSColor(preset.theme.capture.chromeBackground)
        }

    }

    required init?(coder: NSCoder) { nil }

    deinit { workspace.invalidate() }

    func present() {
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)
        showWindow(nil)
        window?.makeKeyAndOrderFront(nil)
        model.start()
    }

    func windowWillClose(_ notification: Notification) {
        model.isVisible = false
        // Closing the library keeps the existing menu-bar capture workflow running.
        NSApp.setActivationPolicy(AppDelegate.defaultActivationPolicy)
    }

    func windowDidBecomeKey(_ notification: Notification) { model.reload() }

    func toolbarAllowedItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] {
        [.init("Trace.Sidebar"), .flexibleSpace, .init("Trace.Pi")]
    }

    func toolbarDefaultItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] {
        toolbarAllowedItemIdentifiers(toolbar)
    }

    func toolbar(_ toolbar: NSToolbar, itemForItemIdentifier identifier: NSToolbarItem.Identifier, willBeInsertedIntoToolbar flag: Bool) -> NSToolbarItem? {
        guard identifier.rawValue == "Trace.Sidebar" || identifier.rawValue == "Trace.Pi" else { return nil }
        let isSidebar = identifier.rawValue == "Trace.Sidebar"
        let item = NSToolbarItem(itemIdentifier: identifier)
        item.label = isSidebar ? "显示或隐藏导航栏" : "显示或隐藏 Pi"
        item.toolTip = item.label
        item.image = NSImage(systemSymbolName: isSidebar ? "sidebar.left" : "sidebar.right", accessibilityDescription: item.label)
        item.target = self
        item.action = isSidebar ? #selector(toggleSidebar) : #selector(togglePi)
        return item
    }

    @objc private func toggleSidebar() { coordinator.command("toggleSidebar") }
    @objc private func togglePi() { coordinator.command("togglePi") }
}
