import AppKit
import Combine
import Foundation
import SwiftUI

final class AppDelegate: NSObject, NSApplicationDelegate {
    static let defaultActivationPolicy: NSApplication.ActivationPolicy = .regular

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
        UserDefaults.standard.removeObject(forKey: "NSWindow Frame com_apple_SwiftUI_Settings_window")
        NSWindow.allowsAutomaticWindowTabbing = false
        NSApp.setActivationPolicy(Self.defaultActivationPolicy)
        if let icon = BrandAssets.appIcon() {
            NSApp.applicationIconImage = icon
        }
        setupMainMenu()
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
            .dropFirst()
            .sink { [weak self] _, _ in
                guard let self else { return }
                self.updateCaptureMenuItemTitle()
                guard !self.isUpdatingHotKey else { return }
                self.registerCurrentHotKey()
            }
            .store(in: &cancellables)

        settings.$appThemePreset
            .dropFirst()
            .receive(on: RunLoop.main)
            .sink { [weak self] preset in
                guard let self, let window = self.settingsWindowController?.window else { return }
                window.appearance = NSAppearance(named: preset == .dark ? .darkAqua : .aqua)
                window.backgroundColor = self.settingsWindowBackgroundColor(for: preset)
            }
            .store(in: &cancellables)

        settings.$appLanguage
            .dropFirst()
            .receive(on: RunLoop.main)
            .sink { [weak self] lang in
                guard let self else { return }
                self.setupMainMenu()
                self.rebuildStatusMenu()
                self.settingsWindowController?.window?.title = L10n.settingsWindowTitle(lang)
            }
            .store(in: &cancellables)
    }

    @objc private func showCaptureFromMenu() {
        showCapturePanel()
    }

    private func setupMainMenu() {
        let lang = settings.appLanguage
        let mainMenu = NSMenu()

        // Application menu
        let appMenuItem = NSMenuItem()
        let appMenu = NSMenu()
        appMenu.addItem(
            withTitle: L10n.menuAbout(BrandAssets.displayName, lang),
            action: #selector(NSApplication.orderFrontStandardAboutPanel(_:)),
            keyEquivalent: ""
        )
        appMenu.addItem(.separator())
        let settingsItem = NSMenuItem(
            title: L10n.menuSettings(lang),
            action: #selector(openSettingsFromMenu),
            keyEquivalent: ","
        )
        settingsItem.target = self
        appMenu.addItem(settingsItem)
        appMenu.addItem(.separator())
        appMenu.addItem(
            withTitle: L10n.menuHide(BrandAssets.displayName, lang),
            action: #selector(NSApplication.hide(_:)),
            keyEquivalent: "h"
        )
        let hideOthersItem = NSMenuItem(
            title: L10n.menuHideOthers(lang),
            action: #selector(NSApplication.hideOtherApplications(_:)),
            keyEquivalent: "h"
        )
        hideOthersItem.keyEquivalentModifierMask = [.command, .option]
        appMenu.addItem(hideOthersItem)
        appMenu.addItem(
            withTitle: L10n.menuShowAll(lang),
            action: #selector(NSApplication.unhideAllApplications(_:)),
            keyEquivalent: ""
        )
        appMenu.addItem(.separator())
        appMenu.addItem(
            withTitle: L10n.menuQuit(BrandAssets.displayName, lang),
            action: #selector(NSApplication.terminate(_:)),
            keyEquivalent: "q"
        )
        appMenuItem.submenu = appMenu
        mainMenu.addItem(appMenuItem)

        // File menu
        let fileMenuItem = NSMenuItem()
        let fileMenu = NSMenu(title: L10n.menuFile(lang))
        let quickCaptureItem = NSMenuItem(
            title: L10n.menuQuickCapture(lang),
            action: #selector(showCaptureFromMenu),
            keyEquivalent: "n"
        )
        quickCaptureItem.target = self
        fileMenu.addItem(quickCaptureItem)
        let openTimelineItem = NSMenuItem(
            title: L10n.menuOpenTimeline(lang),
            action: #selector(openMempool),
            keyEquivalent: "o"
        )
        openTimelineItem.target = self
        fileMenu.addItem(openTimelineItem)
        fileMenu.addItem(.separator())
        fileMenu.addItem(
            withTitle: L10n.menuCloseWindow(lang),
            action: #selector(NSWindow.performClose(_:)),
            keyEquivalent: "w"
        )
        fileMenuItem.submenu = fileMenu
        mainMenu.addItem(fileMenuItem)

        // Edit menu (required for standard ⌘Z / ⌘X / ⌘C / ⌘V / ⌘A responder chain)
        let editMenuItem = NSMenuItem()
        let editMenu = NSMenu(title: L10n.menuEdit(lang))
        editMenu.addItem(withTitle: L10n.menuUndo(lang), action: Selector(("undo:")), keyEquivalent: "z")
        let redoItem = NSMenuItem(title: L10n.menuRedo(lang), action: Selector(("redo:")), keyEquivalent: "Z")
        redoItem.keyEquivalentModifierMask = [.command, .shift]
        editMenu.addItem(redoItem)
        editMenu.addItem(.separator())
        editMenu.addItem(withTitle: L10n.menuCut(lang), action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        editMenu.addItem(withTitle: L10n.menuCopy(lang), action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        editMenu.addItem(withTitle: L10n.menuPaste(lang), action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        editMenu.addItem(withTitle: L10n.menuSelectAll(lang), action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        editMenuItem.submenu = editMenu
        mainMenu.addItem(editMenuItem)

        NSApp.mainMenu = mainMenu
    }

    private func setupStatusItem() {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        self.statusItem = item

        if let button = item.button {
            button.image = BrandAssets.menuBarLogo()
            button.imagePosition = .imageOnly
            button.title = ""
        }

        rebuildStatusMenu()
    }

    private func rebuildStatusMenu() {
        guard let item = statusItem else { return }
        let lang = settings.appLanguage
        let menu = NSMenu()
        let captureItem = NSMenuItem(title: captureMenuTitle(), action: #selector(toggleCapturePanel), keyEquivalent: "")
        self.captureMenuItem = captureItem
        menu.addItem(captureItem)
        menu.addItem(NSMenuItem(title: L10n.menuOpenTodayNote(lang), action: #selector(openTodayNote), keyEquivalent: ""))
        menu.addItem(NSMenuItem(title: L10n.menuOpenTimeline(lang), action: #selector(openMempool), keyEquivalent: ""))
        menu.addItem(NSMenuItem.separator())
        menu.addItem(NSMenuItem(title: L10n.menuSettings(lang), action: #selector(openSettingsFromMenu), keyEquivalent: ""))
        menu.addItem(NSMenuItem.separator())
        menu.addItem(NSMenuItem(title: L10n.menuQuit(BrandAssets.displayName, lang), action: #selector(quitApplication), keyEquivalent: "q"))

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
            window.title = L10n.settingsWindowTitle(settings.appLanguage)
            window.titleVisibility = .hidden
            window.titlebarAppearsTransparent = true
            window.styleMask = [.titled, .closable, .miniaturizable, .resizable]
            window.setContentSize(NSSize(width: 560, height: 640))
            window.minSize = NSSize(width: 500, height: 520)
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
        NSColor(preset.theme.capture.panelBackground)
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
        return L10n.menuQuickCaptureWithShortcut(shortcut.displayLabel, settings.appLanguage)
    }

    private func updateCaptureMenuItemTitle() {
        captureMenuItem?.title = captureMenuTitle()
    }

    private func presentMempoolErrorAlert(message: String) {
        let lang = settings.appLanguage
        let alert = NSAlert()
        alert.messageText = L10n.cannotOpenTimeline(lang)
        alert.informativeText = message
        alert.alertStyle = .warning
        alert.addButton(withTitle: L10n.ok(lang))
        NSApp.activate(ignoringOtherApps: true)
        alert.runModal()
    }

    private func presentHotKeyRegistrationFailureAlertIfNeeded() {
        guard !hasShownHotKeyRegistrationAlert else { return }
        hasShownHotKeyRegistrationAlert = true

        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            let lang = self.settings.appLanguage

            let alert = NSAlert()
            alert.messageText = L10n.hotkeyRegistrationFailed(lang)
            alert.informativeText = L10n.hotkeyConflictMessage(lang)
            alert.alertStyle = .warning
            alert.addButton(withTitle: L10n.openSettings(lang))
            alert.addButton(withTitle: L10n.later(lang))

            NSApp.activate(ignoringOtherApps: true)
            let response = alert.runModal()

            if response == .alertFirstButtonReturn {
                self.showSettingsWindow()
            }
        }
    }
}
