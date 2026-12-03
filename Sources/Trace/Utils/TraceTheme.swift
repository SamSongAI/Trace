import AppKit
import SwiftUI

enum AppThemePreset: String, CaseIterable, Identifiable {
    case light
    case paper
    case dark

    static let defaultValue: AppThemePreset = .paper

    var id: String { rawValue }

    var title: String {
        title(for: AppSettings.shared.appLanguage)
    }

    func title(for language: AppLanguage) -> String {
        switch self {
        case .light:
            return L10n.themeLightTitle(language)
        case .paper:
            return L10n.themePaperTitle(language)
        case .dark:
            return L10n.themeDarkTitle(language)
        }
    }

    var summary: String {
        summary(for: AppSettings.shared.appLanguage)
    }

    func summary(for language: AppLanguage) -> String {
        switch self {
        case .light: return L10n.themeLightSummary(language)
        case .paper: return L10n.themePaperSummary(language)
        case .dark: return L10n.themeDarkSummary(language)
        }
    }

    var iconName: String {
        switch self {
        case .light:
            return "sun.max"
        case .paper:
            return "doc.text"
        case .dark:
            return "moon.stars"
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
                    panelBackground: Color(hex: 0xFFFFFF),
                    chromeBackground: Color(hex: 0xF7F8FA),
                    surface: Color(hex: 0xFFFFFF),
                    border: Color(hex: 0xE5E7EB),
                    textPrimary: Color(hex: 0x18181B),
                    textSecondary: Color(hex: 0x52525B),
                    caption: Color(hex: 0x8E8E93),
                    iconMuted: Color(hex: 0x71717A),
                    accent: Color(hex: 0x27272A),
                    accentStrong: Color(hex: 0x18181B),
                    selectedSurface: Color(hex: 0x1F2328),
                    selectedText: .white
                ),
                editor: makeEditorTheme(
                    text: 0x18181B,
                    placeholder: 0xA1A1AA,
                    insertion: 0x18181B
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
        case .dark:
            return TraceTheme(
                preset: preset,
                capture: CapturePalette(
                    panelBackground: Color(hex: 0x1C1C1E),
                    chromeBackground: Color(hex: 0x232326),
                    surface: Color(hex: 0x2A2A2E),
                    border: Color(hex: 0x38383D),
                    textPrimary: Color(hex: 0xF2F2F5),
                    textSecondary: Color(hex: 0xC7C7CC),
                    caption: Color(hex: 0x8E8E93),
                    iconMuted: Color(hex: 0x98989F),
                    accent: Color(hex: 0xE5E5EA),
                    accentStrong: Color(hex: 0xF2F2F5),
                    selectedSurface: Color(hex: 0xEDEDEF),
                    selectedText: Color(hex: 0x18181A)
                ),
                editor: makeEditorTheme(
                    text: 0xF2F2F5,
                    placeholder: 0xB4B4BA,
                    insertion: 0xF2F2F5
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
