import Luminare
import SwiftUI

/// Keeps library components on Trace's palette instead of a separate theme.
struct TraceSettingsSection<Content: View>: View {
    let title: String
    let palette: TraceTheme.SettingsPalette
    @ViewBuilder var content: Content

    var body: some View {
        LuminareSection(headerSpacing: 10, outerPadding: 0, clipped: false) {
            content
                .padding(14)
        } header: {
            Text(title)
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(palette.sectionTitle)
        }
        .luminareSectionLayout(.stacked)
        .luminareSectionMaxWidth(.infinity)
        .luminareCornerRadius(12)
        .luminareSurfaceStyle(palette.componentSurface)
        .luminareHasDividers(false)
    }
}

struct TraceSettingsButtonStyle: PrimitiveButtonStyle {
    enum Emphasis {
        case primary
        case secondary
    }

    let emphasis: Emphasis
    let palette: TraceTheme.SettingsPalette

    init(_ emphasis: Emphasis, palette: TraceTheme.SettingsPalette) {
        self.emphasis = emphasis
        self.palette = palette
    }

    func makeBody(configuration: Configuration) -> some View {
        Button(role: configuration.role, action: configuration.trigger) {
            configuration.label
                .font(.system(size: 12, weight: .medium))
                .padding(.horizontal, 12)
        }
        .foregroundStyle(emphasis == .primary ? palette.primaryButtonText : palette.secondaryButtonText)
        .buttonStyle(LuminareSurfaceButtonStyle())
        .luminareSurfaceStyle(emphasis == .primary ? palette.primaryComponentSurface : palette.secondaryComponentSurface)
        .luminareCornerRadius(8)
        .luminareMinHeight(30)
        .frame(height: 30)
        .fixedSize(horizontal: true, vertical: false)
    }
}

private extension TraceTheme.SettingsPalette {
    var componentSurface: LuminareSurfaceStyle {
        surface(normal: cardBackground, hovering: cardBackground, pressed: cardBackground, border: cardBorder)
    }

    var primaryComponentSurface: LuminareSurfaceStyle {
        surface(normal: accentStrong, hovering: accent, pressed: accentStrong.opacity(0.8))
    }

    var secondaryComponentSurface: LuminareSurfaceStyle {
        surface(
            normal: secondaryButtonBackground,
            hovering: chipBackground,
            pressed: chipBackground.opacity(0.8),
            border: secondaryButtonBorder
        )
    }

    func surface(normal: Color, hovering: Color, pressed: Color, border: Color? = nil) -> LuminareSurfaceStyle {
        let style = LuminareSurfaceStyle.Style(
            fillStyle: .init(
                normal: AnyShapeStyle(normal),
                hovering: AnyShapeStyle(hovering),
                pressed: AnyShapeStyle(pressed)
            ),
            borderStyle: border.map { color in
                .init(normal: AnyShapeStyle(color), hovering: AnyShapeStyle(color), pressed: AnyShapeStyle(color))
            }
        )
        return .init(lightStyle: style, darkStyle: style)
    }
}
