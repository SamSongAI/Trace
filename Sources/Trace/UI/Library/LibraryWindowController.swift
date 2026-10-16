import AppKit
import Combine
import SwiftUI

final class LibraryWindowController: NSWindowController, NSWindowDelegate {
    private let model: MemoLibraryModel
    private var keyMonitor: Any?
    private var themeSubscription: AnyCancellable?

    init(settings: AppSettings, model: MemoLibraryModel, onQuickCapture: @escaping () -> Void, onSettings: @escaping () -> Void) {
        self.model = model
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1080, height: 790),
                              styleMask: [.titled, .closable, .miniaturizable, .resizable], backing: .buffered, defer: false)
        window.title = "Trace"
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        window.isReleasedWhenClosed = false
        window.contentMinSize = NSSize(width: 860, height: 580)
        window.center()
        window.setFrameAutosaveName("Trace.LibraryWindow")
        window.contentView = NSHostingView(rootView: MemoLibraryView(settings: settings, model: model, onQuickCapture: onQuickCapture, onSettings: onSettings))
        super.init(window: window)
        window.delegate = self
        themeSubscription = settings.$appThemePreset.sink { [weak window] preset in
            window?.appearance = NSAppearance(named: preset == .dark ? .darkAqua : .aqua)
            window?.backgroundColor = NSColor(preset.theme.capture.chromeBackground)
        }
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self, let window = self.window, NSApp.keyWindow === window else { return event }
            let modifiers = event.modifierFlags.intersection([.command, .shift, .option, .control])
            if modifiers == .command, ["k", "f"].contains(event.charactersIgnoringModifiers?.lowercased() ?? "") {
                NotificationCenter.default.post(name: .traceLibraryFocusSearch, object: nil)
                return nil
            }
            if modifiers == .command, event.keyCode == 36 {
                NotificationCenter.default.post(name: .traceLibrarySubmit, object: nil)
                return nil
            }
            return event
        }
    }

    required init?(coder: NSCoder) { nil }

    deinit { if let keyMonitor { NSEvent.removeMonitor(keyMonitor) } }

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
}
