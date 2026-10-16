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

struct TraceSettingsNavigationButton: View {
    let title: String
    let icon: String
    let isSelected: Bool
    let palette: TraceTheme.SettingsPalette
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 10) {
                Image(systemName: icon)
                    .frame(width: 18)
                Text(title)
                Spacer(minLength: 0)
            }
            .font(.system(size: 13, weight: .medium))
            .padding(.horizontal, 12)
        }
        .foregroundStyle(isSelected ? palette.primaryButtonText : palette.sectionTitle)
        .buttonStyle(LuminareSurfaceButtonStyle())
        .luminareSurfaceStyle(palette.navigationComponentSurface(isSelected: isSelected))
        .luminareCornerRadius(9)
        .luminareMinHeight(38)
        .frame(height: 38)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

private extension TraceTheme.SettingsPalette {
    func navigationComponentSurface(isSelected: Bool) -> LuminareSurfaceStyle {
        if isSelected {
            return primaryComponentSurface
        }
        return surface(normal: .clear, hovering: chipBackground, pressed: chipBackground)
    }

    var componentSurface: LuminareSurfaceStyle {
        surface(normal: cardBackground, hovering: cardBackground, pressed: cardBackground, border: cardBorder)
    }

    var primaryComponentSurface: LuminareSurfaceStyle {
        surface(normal: accentStrong, hovering: primaryButtonHoverBackground, pressed: primaryButtonHoverBackground.opacity(0.9))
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
