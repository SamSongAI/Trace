import XCTest
@testable import Trace

final class AppThemeTests: XCTestCase {
    func testDarkCaptureThemesKeepReadableEditorContrast() {
        let darkPresets: [AppThemePreset] = [.dark]

        for preset in darkPresets {
            let theme = preset.theme

            XCTAssertGreaterThan(perceivedBrightness(theme.editor.textColor), 0.86, "\(preset.title) text is too dim")
            XCTAssertGreaterThan(perceivedBrightness(theme.editor.placeholderColor), 0.68, "\(preset.title) placeholder is too dim")
        }
    }

    func testEveryThemePreservesItsPresetIdentity() {
        for preset in AppThemePreset.allCases {
            let theme = preset.theme

            XCTAssertEqual(theme.preset, preset)
        }
    }

    func testFreshInstallDefaultsToPaperAndPersistsValue() {
        let defaults = makeDefaults(suffix: #function)
        let settings = AppSettings(defaults: defaults, fileManager: .default)

        XCTAssertEqual(settings.appThemePreset, .paper)
        XCTAssertEqual(defaults.string(forKey: SettingKeys.appThemePreset), AppThemePreset.paper.rawValue)
    }

    func testUnknownStoredThemeFallsBackToDefaultValue() {
        let defaults = makeDefaults(suffix: #function)
        defaults.set("nonexistent-theme", forKey: SettingKeys.appThemePreset)

        let settings = AppSettings(defaults: defaults, fileManager: .default)

        XCTAssertEqual(settings.appThemePreset, .defaultValue)
        XCTAssertEqual(defaults.string(forKey: SettingKeys.appThemePreset), AppThemePreset.defaultValue.rawValue)
    }

    func testUpdatingThemePresetPersistsRawValue() {
        let defaults = makeDefaults(suffix: #function)
        let settings = AppSettings(defaults: defaults, fileManager: .default)

        settings.appThemePreset = .dark

        XCTAssertEqual(settings.appThemePreset, .dark)
        XCTAssertEqual(defaults.string(forKey: SettingKeys.appThemePreset), AppThemePreset.dark.rawValue)
    }

    func testLanguageSettingPersistsAndLocalizesThemeTitles() {
        let defaults = makeDefaults(suffix: #function)
        let settings = AppSettings(defaults: defaults, fileManager: .default)

        XCTAssertEqual(settings.appLanguage, .zhHans)
        XCTAssertEqual(AppThemePreset.allCases.map { $0.title(for: .zhHans) }, ["纯白", "暖纸", "炭黑"])
        XCTAssertEqual(AppThemePreset.allCases.map { $0.title(for: .en) }, ["Pure", "Paper", "Carbon"])

        settings.appLanguage = .en
        XCTAssertEqual(defaults.string(forKey: SettingKeys.appLanguage), AppLanguage.en.rawValue)
    }

    private func makeDefaults(suffix: String) -> UserDefaults {
        let suiteName = "TraceTests.AppThemeTests.\(suffix)"
        guard let defaults = UserDefaults(suiteName: suiteName) else {
            fatalError("Unable to create test defaults suite: \(suiteName)")
        }

        defaults.removePersistentDomain(forName: suiteName)
        return defaults
    }

    private func perceivedBrightness(_ color: NSColor) -> CGFloat {
        let rgbColor = color.usingColorSpace(.sRGB) ?? color
        return (0.299 * rgbColor.redComponent) + (0.587 * rgbColor.greenComponent) + (0.114 * rgbColor.blueComponent)
    }
}
