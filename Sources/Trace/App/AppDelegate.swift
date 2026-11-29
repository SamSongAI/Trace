import AppKit
import Combine
import Foundation
import SwiftUI

final class AppDelegate: NSObject, NSApplicationDelegate {
    static let defaultActivationPolicy: NSApplication.ActivationPolicy = .accessory

    let settings = AppSettings.shared

    private lazy var writer = DailyNoteWriter(settings: settings)
    private lazy var panelController = CapturePanelController(
        settings: settings,
        writer: writer
    )
    private lazy var mempoolServer = MempoolServer(settings: settings)
    private let hotKeyManager = GlobalHotKeyManager()

    private var statusItem: NSStatusItem?
    private var captureMenuItem: NSMenuItem?
    private var settingsWindowController: NSWindowController?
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

        NotificationCenter.default.addObserver(
            self,
            selector: #selector(openSettingsFromMenu),
            name: .traceOpenSettings,
            object: nil
        )
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(openMempool),
            name: .traceOpenMempool,
            object: nil
        )

        DispatchQueue.main.async { [weak self] in
            self?.presentInitialSurface()
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        hotKeyManager.unregister()
        mempoolServer.stop()
    }

    func showCapturePanel() {
        panelController.show()
    }

    func showSettingsWindow() {
        openSettingsWindow()
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if !flag {
            showCapturePanel()
        }
        return true
    }

    @objc private func toggleCapturePanel() {
        panelController.toggle()
    }

    @objc private func openTodayNote() {
        guard settings.hasValidVaultPath else {
            openSettingsWindow()
            return
        }
        do {
            let todayURL = try writer.dailyNoteFileURL()
            let folderURL = todayURL.deletingLastPathComponent()
            if FileManager.default.fileExists(atPath: todayURL.path) {
                NSWorkspace.shared.open(todayURL)
            } else if FileManager.default.fileExists(atPath: folderURL.path) {
                NSWorkspace.shared.open(folderURL)
            } else {
                NSWorkspace.shared.open(URL(fileURLWithPath: settings.vaultPath, isDirectory: true))
            }
        } catch {
            openSettingsWindow()
        }
    }

    @objc private func openMempool() {
        guard settings.hasValidVaultPath else {
            openSettingsWindow()
            return
        }

        mempoolServer.ensureRunning { [weak self] result in
            DispatchQueue.main.async {
                guard let self else { return }
                switch result {
                case .success(let url):
                    NSWorkspace.shared.open(url)
                case .failure(let error):
                    self.presentMempoolErrorAlert(message: error.localizedDescription)
                }
            }
        }
    }

    @objc private func openSettingsFromMenu() {
        openSettingsWindow()
    }

    @objc private func quitApplication() {
        NSApp.terminate(nil)
    }

    private func bindSettings() {
        settings.$hotKeyCode
            .combineLatest(settings.$hotKeyModifiers)
            .sink { [weak self] _, _ in
                guard let self else { return }
                self.updateCaptureMenuItemTitle()
                guard !self.isUpdatingHotKey else { return }
                self.registerCurrentHotKey()
            }
            .store(in: &cancellables)

        settings.$appThemePreset
            .receive(on: RunLoop.main)
            .sink { [weak self] preset in
                guard let self, let window = self.settingsWindowController?.window else { return }
                window.appearance = NSAppearance(named: preset == .dark ? .darkAqua : .aqua)
                window.backgroundColor = self.settingsWindowBackgroundColor(for: preset)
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
        let captureItem = NSMenuItem(title: captureMenuTitle(), action: #selector(toggleCapturePanel), keyEquivalent: "")
        self.captureMenuItem = captureItem
        menu.addItem(captureItem)
        menu.addItem(NSMenuItem(title: "打开今日日记", action: #selector(openTodayNote), keyEquivalent: ""))
        menu.addItem(NSMenuItem(title: "打开时间链", action: #selector(openMempool), keyEquivalent: ""))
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
        if !settings.hasValidVaultPath {
            showSettingsWindow()
            return
        }

        showCapturePanel()
    }

    private func openSettingsWindow() {
        panelController.hide(restoreFocus: false)
        if settingsWindowController == nil {
            let rootView = SettingsView(settings: settings) { [weak self] shortcut in
                self?.applyCaptureShortcut(shortcut) ?? false
            }
            let window = NSWindow(contentViewController: NSHostingController(rootView: rootView))
            window.title = "Trace 设置"
            window.titleVisibility = .hidden
            window.titlebarAppearsTransparent = true
            window.styleMask = [.titled, .closable, .miniaturizable, .resizable]
            window.setContentSize(NSSize(width: 560, height: 640))
            window.minSize = NSSize(width: 480, height: 500)
            window.isReleasedWhenClosed = false
            window.center()
            settingsWindowController = NSWindowController(window: window)
        }
        let preset = settings.appThemePreset
        settingsWindowController?.window?.appearance = NSAppearance(
            named: preset == .dark ? .darkAqua : .aqua
        )
        settingsWindowController?.window?.backgroundColor = settingsWindowBackgroundColor(for: preset)
        NSApp.activate(ignoringOtherApps: true)
        settingsWindowController?.showWindow(nil)
        settingsWindowController?.window?.makeKeyAndOrderFront(nil)
    }

    private func settingsWindowBackgroundColor(for preset: AppThemePreset) -> NSColor {
        NSColor(preset.theme.capture.chromeBackground)
    }

    private func applyCaptureShortcut(_ shortcut: KeyboardShortcut) -> Bool {
        let success = hotKeyManager.register(keyCode: shortcut.keyCode, modifiers: shortcut.modifiers) { [weak self] in
            DispatchQueue.main.async {
                self?.panelController.presentFromGlobalHotKey()
            }
        }
        guard success else {
            registerCurrentHotKey()
            return false
        }
        isUpdatingHotKey = true
        settings.hotKeyCode = shortcut.keyCode
        settings.hotKeyModifiers = shortcut.modifiers
        isUpdatingHotKey = false
        updateCaptureMenuItemTitle()
        return true
    }

    private func captureMenuTitle() -> String {
        let shortcut = KeyboardShortcut(keyCode: settings.hotKeyCode, modifiers: settings.hotKeyModifiers)
        return "快速捕获  (\(shortcut.displayLabel))"
    }

    private func updateCaptureMenuItemTitle() {
        captureMenuItem?.title = captureMenuTitle()
    }

    private func presentMempoolErrorAlert(message: String) {
        let alert = NSAlert()
        alert.messageText = "无法打开本地时间链"
        alert.informativeText = message
        alert.alertStyle = .warning
        alert.addButton(withTitle: "好")
        NSApp.activate(ignoringOtherApps: true)
        alert.runModal()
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
                self.showSettingsWindow()
            }
        }
    }
}
