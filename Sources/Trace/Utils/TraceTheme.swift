import AppKit
import SwiftUI

enum AppThemePreset: String, CaseIterable, Identifiable {
    case light
    case dark
    case paper
    case dune

    static let defaultValue: AppThemePreset = .dark

    var id: String { rawValue }

    var title: String {
        switch self {
        case .light:
            return "Light"
        case .dark:
            return "Dark"
        case .paper:
            return "Paper"
        case .dune:
            return "Dune"
        }
    }

    var summary: String {
        switch self {
        case .light: return L10n.themeLightSummary
        case .dark: return L10n.themeDarkSummary
        case .paper: return L10n.themePaperSummary
        case .dune: return L10n.themeDuneSummary
        }
    }

    var iconName: String {
        switch self {
        case .light:
            return "sun.max"
        case .dark:
            return "moon.stars"
        case .paper:
            return "doc.text"
        case .dune:
            return "sun.haze"
        }
    }

    static func resolved(fromStoredRawValue rawValue: String?) -> AppThemePreset? {
        switch rawValue {
        case AppThemePreset.light.rawValue, "classicLight":
            return .light
        case AppThemePreset.dark.rawValue, "classicDark", "obsidian", "linear", "cursor":
            return .dark
        case AppThemePreset.paper.rawValue, "notion":
            return .paper
        case AppThemePreset.dune.rawValue, "anthropic":
            return .dune
        default:
            return nil
        }
    }

    static func migrated(fromLegacyCaptureAppearance rawValue: String?) -> AppThemePreset? {
        switch rawValue {
        case "light":
            return .light
        case "dark":
            return .dark
        default:
            return nil
        }
    }

    var theme: TraceTheme {
        TraceTheme.make(for: self)
    }
}

struct TraceTheme {
    struct CapturePalette {
        let panelBackground: Color
        let chromeBackground: Color
        let surface: Color
        let border: Color
        let textPrimary: Color
        let textSecondary: Color
        let caption: Color
        let iconMuted: Color
        let accent: Color
        let accentStrong: Color
        let selectedSurface: Color
        let selectedText: Color
    }

    let preset: AppThemePreset
    let capture: CapturePalette
    let editor: CaptureTextEditor.Theme

    static func make(for preset: AppThemePreset) -> TraceTheme {
        switch preset {
        case .light:
            return TraceTheme(
                preset: preset,
                capture: CapturePalette(
                    panelBackground: Color(hex: 0xF4F3F8),
                    chromeBackground: Color(hex: 0xF8F7FC),
                    surface: Color(hex: 0xFFFFFF),
                    border: Color(hex: 0xD9D3E8),
                    textPrimary: Color(hex: 0x1D1A26),
                    textSecondary: Color(hex: 0x5C546E),
                    caption: Color(hex: 0x877E99),
                    iconMuted: Color(hex: 0x6F6684),
                    accent: Color(hex: 0xA079FF),
                    accentStrong: Color(hex: 0x6C31E3),
                    selectedSurface: Color(hex: 0x6C31E3),
                    selectedText: .white
                ),
                editor: makeEditorTheme(
                    text: 0x1F2328,
                    placeholder: 0xA79FBC,
                    insertion: 0x1F2328
                )
            )
        case .dark:
            return TraceTheme(
                preset: preset,
                capture: CapturePalette(
                    panelBackground: Color(hex: 0x101010),
                    chromeBackground: Color(hex: 0x141414),
                    surface: Color(hex: 0x1B1B1B),
                    border: Color(hex: 0x343434),
                    textPrimary: Color(hex: 0xF5F5F5),
                    textSecondary: Color(hex: 0xDFDFDF),
                    caption: Color(hex: 0xA8A8A8),
                    iconMuted: Color(hex: 0xC8C8C8),
                    accent: Color(hex: 0xF5F5F5),
                    accentStrong: Color(hex: 0xFFFFFF),
                    selectedSurface: Color(hex: 0xF5F5F5),
                    selectedText: Color(hex: 0x101010)
                ),
                editor: makeEditorTheme(
                    text: 0xF5F5F5,
                    placeholder: 0xB0B0B0,
                    insertion: 0xFFFFFF
                )
            )
        case .paper:
            return TraceTheme(
                preset: preset,
                capture: CapturePalette(
                    panelBackground: Color(hex: 0xF7F6F3),
                    chromeBackground: Color(hex: 0xFAF9F6),
                    surface: Color(hex: 0xFFFCF7),
                    border: Color(hex: 0xE7E1D8),
                    textPrimary: Color(hex: 0x191919),
                    textSecondary: Color(hex: 0x4F4A45),
                    caption: Color(hex: 0x7A746C),
                    iconMuted: Color(hex: 0x68635D),
                    accent: Color(hex: 0x383836),
                    accentStrong: Color(hex: 0x191919),
                    selectedSurface: Color(hex: 0x191919),
                    selectedText: Color(hex: 0xF0EFED)
                ),
                editor: makeEditorTheme(
                    text: 0x191919,
                    placeholder: 0x9E968E,
                    insertion: 0x191919
                )
            )
        case .dune:
            return TraceTheme(
                preset: preset,
                capture: CapturePalette(
                    panelBackground: Color(hex: 0xF0EEE6),
                    chromeBackground: Color(hex: 0xF5F2EA),
                    surface: Color(hex: 0xFFFBF3),
                    border: Color(hex: 0xDED6C8),
                    textPrimary: Color(hex: 0x2F2D29),
                    textSecondary: Color(hex: 0x5D5952),
                    caption: Color(hex: 0x87837B),
                    iconMuted: Color(hex: 0x706C65),
                    accent: Color(hex: 0xD97757),
                    accentStrong: Color(hex: 0xB85F3F),
                    selectedSurface: Color(hex: 0xB85F3F),
                    selectedText: .white
                ),
                editor: makeEditorTheme(
                    text: 0x2F2D29,
                    placeholder: 0xA6A197,
                    insertion: 0xD97757
                )
            )
        }
    }
}

private func makeEditorTheme(
    text: UInt32,
    placeholder: UInt32,
    insertion: UInt32
) -> CaptureTextEditor.Theme {
    CaptureTextEditor.Theme(
        textColor: nsColor(text),
        placeholderColor: nsColor(placeholder),
        insertionPointColor: nsColor(insertion),
        editorFont: NSFont(name: "Lora-Regular", size: 15)
            ?? NSFont(name: "Lora", size: 15)
            ?? NSFont.systemFont(ofSize: 15, weight: .regular)
    )
}

private func nsColor(_ hex: UInt32, alpha: CGFloat = 1.0) -> NSColor {
    let red = CGFloat((hex >> 16) & 0xff) / 255.0
    let green = CGFloat((hex >> 8) & 0xff) / 255.0
    let blue = CGFloat(hex & 0xff) / 255.0
    return NSColor(srgbRed: red, green: green, blue: blue, alpha: alpha)
}
