import AppKit
import Combine
import Foundation
import SwiftUI

final class AppDelegate: NSObject, NSApplicationDelegate {
    static let defaultActivationPolicy: NSApplication.ActivationPolicy = .accessory

    let settings = AppSettings.shared
    let settingsNavigation = SettingsNavigation()

    private lazy var writer = DailyNoteWriter(settings: settings)
    private lazy var libraryModel = MemoLibraryModel(settings: settings)
    private var libraryWindowController: LibraryWindowController?
    private lazy var panelController = CapturePanelController(
        settings: settings,
        writer: writer
    )
    private let hotKeyManager = GlobalHotKeyManager()

    private var statusItem: NSStatusItem?
    private var settingsWindowController: NSWindowController?
    private var cancellables: Set<AnyCancellable> = []
    private var hasShownHotKeyRegistrationAlert = false

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(Self.defaultActivationPolicy)
        if let icon = BrandAssets.appIcon() {
            NSApp.applicationIconImage = icon
        }
        setupStatusItem()
        bindSettings()
        registerCurrentHotKey()

        NotificationCenter.default.addObserver(
            self,
            selector: #selector(openSettingsFromMenu(_:)),
            name: .traceOpenSettings,
            object: nil
        )
        NotificationCenter.default.addObserver(self, selector: #selector(openLibraryFromMenu), name: .traceOpenLibrary, object: nil)

        DispatchQueue.main.async { [weak self] in
            self?.presentInitialSurface()
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        hotKeyManager.unregister()
    }

    func showCapturePanel() {
        panelController.show()
    }

    func showSettingsWindow() {
        openSettingsWindow()
    }

    func showLibraryWindow() {
        panelController.hide(restoreFocus: false)
        if libraryWindowController == nil {
            libraryWindowController = LibraryWindowController(settings: settings, model: libraryModel,
                onQuickCapture: { [weak self] in self?.showCapturePanel() },
                onSettings: { [weak self] in self?.openSettingsWindow() })
        }
        libraryWindowController?.present()
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        showLibraryWindow()
        return true
    }

    @objc private func toggleCapturePanel() {
        panelController.toggle()
    }

    @objc private func openLibraryFromMenu() { showLibraryWindow() }

    @objc private func openSettingsFromMenu(_ notification: Notification) {
        openSettingsWindow(page: notification.object as? SettingsPage)
    }

    @objc private func quitApplication() {
        NSApp.terminate(nil)
    }

    private func bindSettings() {
        settings.$hotKeyCode
            .combineLatest(settings.$hotKeyModifiers)
            .sink { [weak self] _, _ in
                self?.registerCurrentHotKey()
            }
            .store(in: &cancellables)
    }

    private func setupStatusItem() {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        self.statusItem = item

        if let button = item.button {
            button.image = BrandAssets.menuBarLogo()
            button.imagePosition = .imageOnly
            button.title = ""
        }

        let menu = NSMenu()
        menu.addItem(NSMenuItem(title: "打开主窗口", action: #selector(openLibraryFromMenu), keyEquivalent: ""))
        menu.addItem(NSMenuItem(title: "快速捕获", action: #selector(toggleCapturePanel), keyEquivalent: ""))
        menu.addItem(NSMenuItem.separator())
        menu.addItem(NSMenuItem(title: "设置…", action: #selector(openSettingsFromMenu), keyEquivalent: ""))
        menu.addItem(NSMenuItem.separator())
        menu.addItem(NSMenuItem(title: "退出 \(BrandAssets.displayName)", action: #selector(quitApplication), keyEquivalent: "q"))

        menu.items.forEach { $0.target = self }
        item.menu = menu
    }

    private func registerCurrentHotKey() {
        let success = hotKeyManager.register(
            keyCode: settings.hotKeyCode,
            modifiers: settings.hotKeyModifiers
        ) { [weak self] in
            DispatchQueue.main.async {
                self?.panelController.presentFromGlobalHotKey()
            }
        }

        if !success {
            NSLog("Failed to register global hotkey")
            presentHotKeyRegistrationFailureAlertIfNeeded()
        }
    }

    private func presentInitialSurface() {
        showLibraryWindow()
    }

    private func openSettingsWindow(page: SettingsPage? = nil) {
        panelController.hide(restoreFocus: false)
        if let page {
            NSApp.keyWindow?.makeFirstResponder(nil)
            settingsNavigation.selectedPage = page
        }
        NSApp.activate(ignoringOtherApps: true)
        presentFallbackSettingsWindow()
    }

    private func presentFallbackSettingsWindow() {
        if settingsWindowController == nil {
            let rootView = SettingsView(settings: settings, navigation: settingsNavigation)
            let hostingController = NSHostingController(rootView: rootView)
            let window = NSWindow(contentViewController: hostingController)
            window.title = "Trace Settings"
            window.styleMask = [.titled, .closable, .miniaturizable, .resizable]
            window.setContentSize(NSSize(width: 960, height: 720))
            window.contentMinSize = NSSize(width: 860, height: 620)
            window.isReleasedWhenClosed = false
            window.center()
            settingsWindowController = NSWindowController(window: window)
        }

        settingsWindowController?.showWindow(nil)
        settingsWindowController?.window?.makeKeyAndOrderFront(nil)
    }

    private func presentHotKeyRegistrationFailureAlertIfNeeded() {
        guard !hasShownHotKeyRegistrationAlert else { return }
        hasShownHotKeyRegistrationAlert = true

        DispatchQueue.main.async { [weak self] in
            guard let self else { return }

            let alert = NSAlert()
            alert.messageText = L10n.hotkeyRegistrationFailed
            alert.informativeText = L10n.hotkeyConflictMessage
            alert.alertStyle = .warning
            alert.addButton(withTitle: L10n.openSettings)
            alert.addButton(withTitle: L10n.later)

            NSApp.activate(ignoringOtherApps: true)
            let response = alert.runModal()

            if response == .alertFirstButtonReturn {
                self.openSettingsWindow()
            }
        }
    }
}
