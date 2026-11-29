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
    static let draftText = "trace.draftText"
    static let sectionTitles = "trace.sectionTitles"
    static let lastUsedSectionIndex = "trace.lastUsedSectionIndex"
}

enum LegacySettingKeys {
    static let bundleIdentifier = "com.flashnote.app"
    static let vaultPath = "flashnote.vaultPath"
    static let hotKeyCode = "flashnote.hotKeyCode"
    static let hotKeyModifiers = "flashnote.hotKeyModifiers"
    static let launchAtLogin = "flashnote.launchAtLogin"
    static let panelOriginX = "flashnote.panel.originX"
    static let panelOriginY = "flashnote.panel.originY"
    static let panelWidth = "flashnote.panel.width"
    static let panelHeight = "flashnote.panel.height"
    static let appThemePreset = "flashnote.appThemePreset"
    static let captureAppearance = "flashnote.captureAppearance"
}

enum VaultPathValidationIssue: Equatable {
    case empty
    case doesNotExist
    case notDirectory
    case notWritable

    var message: String {
        switch self {
        case .empty: return L10n.vaultEmpty
        case .doesNotExist: return L10n.vaultNotExist
        case .notDirectory: return L10n.vaultNotDirectory
        case .notWritable: return L10n.vaultNotWritable
        }
    }
}

final class AppSettings: ObservableObject {
    static let shared = AppSettings()
    private static let defaultGlobalHotKeyCode = UInt32(kVK_ANSI_N)
    private static let defaultGlobalHotKeyModifiers = UInt32(cmdKey)

    private let defaults: UserDefaults
    private let fileManager: FileManager
    private var isSyncingLaunchAtLogin = false

    @Published var vaultPath: String {
        didSet {
            defaults.set(vaultPath, forKey: SettingKeys.vaultPath)
        }
    }

    @Published var dailyFolderName: String {
        didSet {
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
            defaults.set(appThemePreset.rawValue, forKey: SettingKeys.appThemePreset)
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
        legacyDefaults: UserDefaults? = nil,
        fileManager: FileManager = .default
    ) {
        self.defaults = defaults
        self.fileManager = fileManager

        Self.migrateLegacyDefaultsIfNeeded(
            into: defaults,
            legacyDefaults: legacyDefaults ?? Self.defaultLegacyDefaults(for: defaults)
        )

        vaultPath = defaults.string(forKey: SettingKeys.vaultPath) ?? ""
        dailyFolderName = defaults.object(forKey: SettingKeys.dailyFolderName) as? String ?? "Daily"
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
        let storedThemeRawValue = defaults.string(forKey: SettingKeys.appThemePreset)
        if let storedThemePreset = AppThemePreset.resolved(fromStoredRawValue: storedThemeRawValue) {
            appThemePreset = storedThemePreset
            if storedThemeRawValue != storedThemePreset.rawValue {
                defaults.set(storedThemePreset.rawValue, forKey: SettingKeys.appThemePreset)
            }
        } else {
            appThemePreset = .defaultValue
            defaults.set(AppThemePreset.defaultValue.rawValue, forKey: SettingKeys.appThemePreset)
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
            ?? NoteSection.defaultTitle(for: nextIndex)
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
        return trimmed.isEmpty ? NoteSection.defaultTitle(for: index) : trimmed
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

    private static func defaultLegacyDefaults(for defaults: UserDefaults) -> UserDefaults? {
        defaults === UserDefaults.standard ? UserDefaults(suiteName: LegacySettingKeys.bundleIdentifier) : nil
    }

    private static func migrateLegacyDefaultsIfNeeded(
        into defaults: UserDefaults,
        legacyDefaults: UserDefaults?
    ) {
        let legacyPairs = [
            (SettingKeys.hotKeyCode, LegacySettingKeys.hotKeyCode),
            (SettingKeys.hotKeyModifiers, LegacySettingKeys.hotKeyModifiers),
            (SettingKeys.launchAtLogin, LegacySettingKeys.launchAtLogin),
            (SettingKeys.panelOriginX, LegacySettingKeys.panelOriginX),
            (SettingKeys.panelOriginY, LegacySettingKeys.panelOriginY),
            (SettingKeys.panelWidth, LegacySettingKeys.panelWidth),
            (SettingKeys.panelHeight, LegacySettingKeys.panelHeight),
        ]

        for (newKey, oldKey) in legacyPairs {
            migrateLegacyValueIfNeeded(into: defaults, newKey: newKey, oldKey: oldKey, legacyDefaults: legacyDefaults)
        }

        if defaults.object(forKey: SettingKeys.appThemePreset) == nil {
            if let legacyThemeRawValue = legacyString(
                forKey: LegacySettingKeys.appThemePreset,
                in: defaults,
                legacyDefaults: legacyDefaults
            ), let resolvedThemePreset = AppThemePreset.resolved(fromStoredRawValue: legacyThemeRawValue) {
                defaults.set(resolvedThemePreset.rawValue, forKey: SettingKeys.appThemePreset)
            } else if let migratedThemePreset = AppThemePreset.migrated(
                fromLegacyCaptureAppearance: legacyString(
                    forKey: LegacySettingKeys.captureAppearance,
                    in: defaults,
                    legacyDefaults: legacyDefaults
                )
            ) {
                defaults.set(migratedThemePreset.rawValue, forKey: SettingKeys.appThemePreset)
            }
        }
    }

    private static func migrateLegacyValueIfNeeded(
        into defaults: UserDefaults,
        newKey: String,
        oldKey: String,
        legacyDefaults: UserDefaults?
    ) {
        guard defaults.object(forKey: newKey) == nil else { return }
        guard let legacyValue = legacyObject(forKey: oldKey, in: defaults, legacyDefaults: legacyDefaults) else { return }
        defaults.set(legacyValue, forKey: newKey)
    }

    private static func legacyObject(
        forKey key: String,
        in defaults: UserDefaults,
        legacyDefaults: UserDefaults?
    ) -> Any? {
        defaults.object(forKey: key) ?? legacyDefaults?.object(forKey: key)
    }

    private static func legacyString(
        forKey key: String,
        in defaults: UserDefaults,
        legacyDefaults: UserDefaults?
    ) -> String? {
        legacyObject(forKey: key, in: defaults, legacyDefaults: legacyDefaults) as? String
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
