import AppKit
import Combine
import Foundation
import SwiftUI

final class AppDelegate: NSObject, NSApplicationDelegate {
    static let defaultActivationPolicy: NSApplication.ActivationPolicy = .accessory

    let settings = AppSettings.shared

    private lazy var writer = DailyNoteWriter(settings: settings)
    private lazy var libraryModel = MemoLibraryModel(settings: settings)
    private var libraryWindowController: LibraryWindowController?
    private lazy var panelController = CapturePanelController(
        settings: settings,
        writer: writer
    )
    private let hotKeyManager = GlobalHotKeyManager()

    private var statusItem: NSStatusItem?
    private var shortcutWindowController: NSWindowController?
    private var cancellables: Set<AnyCancellable> = []
    private var isUpdatingHotKey = false
    private var hasShownHotKeyRegistrationAlert = false

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(Self.defaultActivationPolicy)
        if let icon = BrandAssets.appIcon() {
            NSApp.applicationIconImage = icon
        }
        setupStatusItem()
        bindSettings()
        registerCurrentHotKey()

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

    func showCaptureShortcutWindow() { openCaptureShortcutWindow() }

    func showLibraryWindow() {
        panelController.hide(restoreFocus: false)
        if libraryWindowController == nil {
            libraryWindowController = LibraryWindowController(settings: settings, model: libraryModel,
                onPiConfiguration: { [weak self] in self?.showPiConfiguration() })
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

    @objc private func openCaptureShortcutFromMenu() { openCaptureShortcutWindow() }

    private func showPiConfiguration() {
        let folder = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".pi/agent")
        let alert = NSAlert()
        alert.messageText = "Pi 连接"
        alert.informativeText = "使用本机 Pi 的模型与登录信息。连接或更换模型，请在 Pi 中配置。"
        if FileManager.default.fileExists(atPath: folder.path) { alert.addButton(withTitle: "打开 Pi 配置文件夹") }
        alert.addButton(withTitle: "关闭")
        if alert.runModal() == .alertFirstButtonReturn, FileManager.default.fileExists(atPath: folder.path) {
            NSWorkspace.shared.open(folder)
        }
    }

    @objc private func quitApplication() {
        NSApp.terminate(nil)
    }

    private func bindSettings() {
        settings.$hotKeyCode
            .combineLatest(settings.$hotKeyModifiers)
            .sink { [weak self] _, _ in
                guard let self, !self.isUpdatingHotKey else { return }
                self.registerCurrentHotKey()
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
        menu.addItem(NSMenuItem(title: "快捷捕获快捷键…", action: #selector(openCaptureShortcutFromMenu), keyEquivalent: ""))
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

    private func openCaptureShortcutWindow() {
        panelController.hide(restoreFocus: false)
        if shortcutWindowController == nil {
            let view = CaptureShortcutView(settings: settings, onApply: { [weak self] shortcut in
                self?.applyCaptureShortcut(shortcut) ?? false
            }, onClose: { [weak self] in self?.shortcutWindowController?.close() })
            let window = NSWindow(contentViewController: NSHostingController(rootView: view))
            window.title = "快捷捕获快捷键"
            window.styleMask = [.titled, .closable]
            window.isReleasedWhenClosed = false
            window.center()
            shortcutWindowController = NSWindowController(window: window)
        }
        NSApp.activate(ignoringOtherApps: true)
        shortcutWindowController?.showWindow(nil)
        shortcutWindowController?.window?.makeKeyAndOrderFront(nil)
    }

    private func applyCaptureShortcut(_ shortcut: KeyboardShortcut) -> Bool {
        let success = hotKeyManager.register(keyCode: shortcut.keyCode, modifiers: shortcut.modifiers) { [weak self] in
            DispatchQueue.main.async { self?.panelController.presentFromGlobalHotKey() }
        }
        guard success else { registerCurrentHotKey(); return false }
        isUpdatingHotKey = true
        settings.hotKeyCode = shortcut.keyCode
        settings.hotKeyModifiers = shortcut.modifiers
        isUpdatingHotKey = false
        return true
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
            alert.addButton(withTitle: "修改快捷键")
            alert.addButton(withTitle: L10n.later)

            NSApp.activate(ignoringOtherApps: true)
            let response = alert.runModal()

            if response == .alertFirstButtonReturn {
                self.openCaptureShortcutWindow()
            }
        }
    }
}
