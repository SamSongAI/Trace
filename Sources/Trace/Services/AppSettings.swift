import AppKit
import Combine
import Carbon
import Foundation
import ServiceManagement

enum DailyFileDateFormat: String, CaseIterable, Identifiable {
    case isoDate = "yyyy-MM-dd"
    case isoDateWeekday = "yyyy-MM-dd EEEE"
    case chineseShort = "yyyy M月d日"
    case chineseFull = "yyyy M月d日 EEEE"
    case slashDate = "yyyy/MM/dd"

    var id: String { rawValue }

    func formattedFileName(for date: Date = Date()) -> String {
        let formatter = DateFormatter()
        switch self {
        case .isoDate, .slashDate:
            formatter.locale = Locale(identifier: "en_US_POSIX")
        case .isoDateWeekday, .chineseShort, .chineseFull:
            formatter.locale = Locale(identifier: "zh_CN")
        }
        formatter.dateFormat = rawValue
        return formatter.string(from: date) + ".md"
    }

    var displayTitle: String {
        "\(rawValue)  →  \(formattedFileName())"
    }

    static func resolved(fromStored value: String?) -> DailyFileDateFormat {
        guard let value, let format = DailyFileDateFormat(rawValue: value) else {
            return .isoDate
        }
        return format
    }
}

enum SettingKeys {
    static let vaultPath = "trace.vaultPath"
    static let dailyFolderName = "trace.dailyFolderName"
    static let dailyFileDateFormat = "trace.dailyFileDateFormat"
    static let imageAssetsFolderName = "trace.imageAssetsFolderName"
    static let hotKeyCode = "trace.hotKeyCode"
    static let hotKeyModifiers = "trace.hotKeyModifiers"
    static let launchAtLogin = "trace.launchAtLogin"
    static let panelOriginX = "trace.panel.originX"
    static let panelOriginY = "trace.panel.originY"
    static let panelWidth = "trace.panel.width"
    static let panelHeight = "trace.panel.height"
    static let appThemePreset = "trace.appThemePreset"
    static let appLanguage = "trace.appLanguage"
    static let draftText = "trace.draftText"
    static let sectionTitles = "trace.sectionTitles"
    static let lastUsedSectionIndex = "trace.lastUsedSectionIndex"
}

enum VaultPathValidationIssue: Equatable {
    case empty
    case doesNotExist
    case notDirectory
    case notWritable

    var message: String {
        message(for: AppSettings.shared.appLanguage)
    }

    func message(for language: AppLanguage) -> String {
        switch self {
        case .empty: return L10n.vaultEmpty(language)
        case .doesNotExist: return L10n.vaultNotExist(language)
        case .notDirectory: return L10n.vaultNotDirectory(language)
        case .notWritable: return L10n.vaultNotWritable(language)
        }
    }
}

final class AppSettings: ObservableObject {
    static let shared = AppSettings()
    private static let defaultGlobalHotKeyCode = UInt32(kVK_ANSI_N)
    private static let defaultGlobalHotKeyModifiers = UInt32(cmdKey)

    private let defaults: UserDefaults
    private let fileManager: FileManager
    private let storagePathLock = NSLock()
    private var _lockedVaultPath: String
    private var _lockedDailyFolderName: String
    private var _lockedThemePreset: AppThemePreset
    private var _lockedLanguage: AppLanguage
    private var isSyncingLaunchAtLogin = false

    @Published var vaultPath: String {
        didSet {
            storagePathLock.lock()
            _lockedVaultPath = vaultPath
            storagePathLock.unlock()
            defaults.set(vaultPath, forKey: SettingKeys.vaultPath)
        }
    }

    @Published var dailyFolderName: String {
        didSet {
            storagePathLock.lock()
            _lockedDailyFolderName = dailyFolderName
            storagePathLock.unlock()
            defaults.set(dailyFolderName, forKey: SettingKeys.dailyFolderName)
        }
    }

    @Published var dailyFileDateFormat: DailyFileDateFormat {
        didSet {
            defaults.set(dailyFileDateFormat.rawValue, forKey: SettingKeys.dailyFileDateFormat)
        }
    }

    @Published var imageAssetsFolderName: String {
        didSet {
            defaults.set(imageAssetsFolderName, forKey: SettingKeys.imageAssetsFolderName)
        }
    }

    @Published var hotKeyCode: UInt32 {
        didSet {
            defaults.set(Int(hotKeyCode), forKey: SettingKeys.hotKeyCode)
        }
    }

    @Published var hotKeyModifiers: UInt32 {
        didSet {
            let normalized = KeyboardShortcut.sanitizedCarbonModifiers(hotKeyModifiers)
            if normalized != hotKeyModifiers {
                hotKeyModifiers = normalized
                return
            }
            defaults.set(Int(hotKeyModifiers), forKey: SettingKeys.hotKeyModifiers)
        }
    }

    @Published var launchAtLogin: Bool {
        didSet {
            guard !isSyncingLaunchAtLogin else { return }
            defaults.set(launchAtLogin, forKey: SettingKeys.launchAtLogin)
            if canManageSystemLoginItem {
                updateLaunchAtLogin()
            }
        }
    }

    @Published var appThemePreset: AppThemePreset {
        didSet {
            storagePathLock.lock()
            _lockedThemePreset = appThemePreset
            storagePathLock.unlock()
            defaults.set(appThemePreset.rawValue, forKey: SettingKeys.appThemePreset)
        }
    }

    @Published var appLanguage: AppLanguage {
        didSet {
            storagePathLock.lock()
            _lockedLanguage = appLanguage
            storagePathLock.unlock()
            defaults.set(appLanguage.rawValue, forKey: SettingKeys.appLanguage)
        }
    }

    @Published var sectionTitles: [String] {
        didSet {
            let normalized = Self.normalizedSectionTitles(sectionTitles)
            if normalized != sectionTitles {
                sectionTitles = normalized
                return
            }
            defaults.set(sectionTitles, forKey: SettingKeys.sectionTitles)
            if lastUsedSectionIndex >= sectionTitles.count {
                lastUsedSectionIndex = max(0, sectionTitles.count - 1)
            }
        }
    }

    var lastUsedSectionIndex: Int {
        get {
            let stored = defaults.integer(forKey: SettingKeys.lastUsedSectionIndex)
            return min(max(stored, 0), max(0, sectionTitles.count - 1))
        }
        set {
            let clamped = min(max(newValue, 0), max(0, sectionTitles.count - 1))
            objectWillChange.send()
            defaults.set(clamped, forKey: SettingKeys.lastUsedSectionIndex)
        }
    }

    var draftText: String {
        get { defaults.string(forKey: SettingKeys.draftText) ?? "" }
        set {
            if newValue.isEmpty {
                defaults.removeObject(forKey: SettingKeys.draftText)
            } else {
                defaults.set(newValue, forKey: SettingKeys.draftText)
            }
        }
    }

    private var canManageSystemLoginItem: Bool {
        defaults === UserDefaults.standard && Bundle.main.bundleURL.pathExtension == "app"
    }

    init(
        defaults: UserDefaults = .standard,
        fileManager: FileManager = .default
    ) {
        self.defaults = defaults
        self.fileManager = fileManager

        let initialVaultPath = defaults.string(forKey: SettingKeys.vaultPath) ?? ""
        let initialDailyFolderName = defaults.object(forKey: SettingKeys.dailyFolderName) as? String ?? "Daily"
        let initialThemePreset: AppThemePreset = {
            if let storedThemeRawValue = defaults.string(forKey: SettingKeys.appThemePreset),
               let storedThemePreset = AppThemePreset(rawValue: storedThemeRawValue) {
                return storedThemePreset
            }
            return .defaultValue
        }()
        let initialLanguage: AppLanguage = {
            if let storedLanguageRaw = defaults.string(forKey: SettingKeys.appLanguage),
               let storedLanguage = AppLanguage(rawValue: storedLanguageRaw) {
                return storedLanguage
            }
            return .defaultValue
        }()
        _lockedVaultPath = initialVaultPath
        _lockedDailyFolderName = initialDailyFolderName
        _lockedThemePreset = initialThemePreset
        _lockedLanguage = initialLanguage

        vaultPath = initialVaultPath
        dailyFolderName = initialDailyFolderName
        dailyFileDateFormat = DailyFileDateFormat.resolved(fromStored: defaults.string(forKey: SettingKeys.dailyFileDateFormat))
        imageAssetsFolderName = defaults.string(forKey: SettingKeys.imageAssetsFolderName) ?? "assets"
        // Use object(forKey:) because kVK_ANSI_A is 0.
        hotKeyCode = {
            guard defaults.object(forKey: SettingKeys.hotKeyCode) != nil else {
                return Self.defaultGlobalHotKeyCode
            }
            let stored = defaults.integer(forKey: SettingKeys.hotKeyCode)
            return stored >= 0 ? UInt32(stored) : Self.defaultGlobalHotKeyCode
        }()
        hotKeyModifiers = {
            guard defaults.object(forKey: SettingKeys.hotKeyModifiers) != nil else {
                return Self.defaultGlobalHotKeyModifiers
            }
            let stored = defaults.integer(forKey: SettingKeys.hotKeyModifiers)
            let sanitized = stored >= 0 ? KeyboardShortcut.sanitizedCarbonModifiers(UInt32(stored)) : 0
            return sanitized != 0 ? sanitized : Self.defaultGlobalHotKeyModifiers
        }()
        if defaults === UserDefaults.standard && Bundle.main.bundleURL.pathExtension == "app" {
            let systemEnabled = SMAppService.mainApp.status == .enabled
            launchAtLogin = systemEnabled
            defaults.set(systemEnabled, forKey: SettingKeys.launchAtLogin)
        } else {
            launchAtLogin = defaults.bool(forKey: SettingKeys.launchAtLogin)
        }
        if let storedThemeRawValue = defaults.string(forKey: SettingKeys.appThemePreset),
           let storedThemePreset = AppThemePreset(rawValue: storedThemeRawValue) {
            appThemePreset = storedThemePreset
        } else {
            appThemePreset = .defaultValue
            defaults.set(AppThemePreset.defaultValue.rawValue, forKey: SettingKeys.appThemePreset)
        }

        if let storedLanguageRaw = defaults.string(forKey: SettingKeys.appLanguage),
           let storedLanguage = AppLanguage(rawValue: storedLanguageRaw) {
            appLanguage = storedLanguage
        } else {
            appLanguage = .defaultValue
            defaults.set(AppLanguage.defaultValue.rawValue, forKey: SettingKeys.appLanguage)
        }

        let storedSections = defaults.stringArray(forKey: SettingKeys.sectionTitles)
        sectionTitles = Self.normalizedSectionTitles(storedSections ?? NoteSection.defaultTitles)
    }

    var hasVaultPath: Bool {
        !vaultPath.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var vaultPathValidationIssue: VaultPathValidationIssue? {
        let trimmedPath = vaultPath.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedPath.isEmpty else { return .empty }

        var isDirectory: ObjCBool = false
        guard fileManager.fileExists(atPath: trimmedPath, isDirectory: &isDirectory) else {
            return .doesNotExist
        }

        guard isDirectory.boolValue else {
            return .notDirectory
        }

        guard fileManager.isWritableFile(atPath: trimmedPath) else {
            return .notWritable
        }

        return nil
    }

    var hasValidVaultPath: Bool {
        vaultPathValidationIssue == nil
    }

    /// Thread-safe read of storage path settings for background services such as MempoolServer.
    func storagePathSnapshot() -> (vaultPath: String, dailyFolderName: String) {
        let config = mempoolConfigSnapshot()
        return (config.vaultPath, config.dailyFolderName)
    }

    func mempoolConfigSnapshot() -> (vaultPath: String, dailyFolderName: String, themePreset: AppThemePreset, language: AppLanguage) {
        storagePathLock.lock()
        defer { storagePathLock.unlock() }
        return (_lockedVaultPath, _lockedDailyFolderName, _lockedThemePreset, _lockedLanguage)
    }

    func languageSnapshot() -> AppLanguage {
        storagePathLock.lock()
        defer { storagePathLock.unlock() }
        return _lockedLanguage
    }

    var appTheme: TraceTheme {
        appThemePreset.theme
    }

    var sections: [NoteSection] {
        sectionTitles.enumerated().map { index, rawTitle in
            NoteSection(index: index, title: normalizedSectionTitle(rawTitle, index: index))
        }
    }

    var canAddSection: Bool {
        sectionTitles.count < NoteSection.maximumCount
    }

    var canRemoveSection: Bool {
        sectionTitles.count > NoteSection.minimumCount
    }

    func title(for section: NoteSection) -> String {
        guard sectionTitles.indices.contains(section.index) else {
            return normalizedSectionTitle(section.title, index: section.index)
        }
        return normalizedSectionTitle(sectionTitles[section.index], index: section.index)
    }

    func section(at index: Int) -> NoteSection? {
        let all = sections
        guard all.indices.contains(index) else { return nil }
        return all[index]
    }

    func addSection(title: String? = nil) {
        guard canAddSection else { return }
        let nextIndex = sectionTitles.count
        let resolvedTitle = title.map { normalizedSectionTitle($0, index: nextIndex) }
            ?? NoteSection.defaultTitle(for: nextIndex, language: appLanguage)
        sectionTitles.append(resolvedTitle)
    }

    func removeSection(at index: Int) {
        guard canRemoveSection, sectionTitles.indices.contains(index) else { return }
        sectionTitles.remove(at: index)
        if lastUsedSectionIndex >= sectionTitles.count {
            lastUsedSectionIndex = max(0, sectionTitles.count - 1)
        }
    }

    func moveSection(at index: Int, by offset: Int) {
        let targetIndex = index + offset
        guard sectionTitles.indices.contains(index),
              sectionTitles.indices.contains(targetIndex),
              index != targetIndex else { return }
        sectionTitles.swapAt(index, targetIndex)
        if lastUsedSectionIndex == index {
            lastUsedSectionIndex = targetIndex
        } else if lastUsedSectionIndex == targetIndex {
            lastUsedSectionIndex = index
        }
    }

    func normalizedSectionTitle(_ raw: String, index: Int) -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? NoteSection.defaultTitle(for: index, language: appLanguage) : trimmed
    }

    private static func normalizedSectionTitles(_ titles: [String]) -> [String] {
        let capped = Array(titles.prefix(NoteSection.maximumCount))
        return capped.isEmpty ? NoteSection.defaultTitles : capped
    }

    func dailyNotePreviewRelativePath(for date: Date = Date()) -> String {
        let trimmedFolder = dailyFolderName.trimmingCharacters(in: .whitespacesAndNewlines)
        let fileName = dailyFileDateFormat.formattedFileName(for: date)
        guard !trimmedFolder.isEmpty else { return fileName }
        return "\(trimmedFolder)/\(fileName)"
    }

    func savedPanelFrame() -> NSRect? {
        guard defaults.object(forKey: SettingKeys.panelOriginX) != nil,
              defaults.object(forKey: SettingKeys.panelOriginY) != nil,
              defaults.object(forKey: SettingKeys.panelWidth) != nil,
              defaults.object(forKey: SettingKeys.panelHeight) != nil else {
            return nil
        }

        let x = defaults.double(forKey: SettingKeys.panelOriginX)
        let y = defaults.double(forKey: SettingKeys.panelOriginY)
        let width = defaults.double(forKey: SettingKeys.panelWidth)
        let height = defaults.double(forKey: SettingKeys.panelHeight)

        return NSRect(x: x, y: y, width: width, height: height)
    }

    func savePanelFrame(_ frame: NSRect) {
        defaults.set(frame.origin.x, forKey: SettingKeys.panelOriginX)
        defaults.set(frame.origin.y, forKey: SettingKeys.panelOriginY)
        defaults.set(frame.size.width, forKey: SettingKeys.panelWidth)
        defaults.set(frame.size.height, forKey: SettingKeys.panelHeight)
    }

    private func updateLaunchAtLogin() {
        guard #available(macOS 13.0, *) else { return }

        do {
            if launchAtLogin {
                if SMAppService.mainApp.status != .enabled {
                    try SMAppService.mainApp.register()
                }
            } else {
                if SMAppService.mainApp.status == .enabled {
                    try SMAppService.mainApp.unregister()
                }
            }
        } catch {
            NSLog("Launch at login update failed: \(error.localizedDescription)")
            let actual = SMAppService.mainApp.status == .enabled
            if launchAtLogin != actual {
                isSyncingLaunchAtLogin = true
                launchAtLogin = actual
                defaults.set(actual, forKey: SettingKeys.launchAtLogin)
                isSyncingLaunchAtLogin = false
            }
        }
    }
}

extension AppSettings: DailyNoteSettingsProviding {}
