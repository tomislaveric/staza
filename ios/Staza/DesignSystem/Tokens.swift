import SwiftUI

/// Design tokens mirroring the Figma `Staza iOS / Color` and `Staza iOS / Layout`
/// variable collections. The app is dark only.
enum StazaColor {
    // Darker and more neutral than the light, so that it stands out.
    static let canvas = hex(0x08090B)
    static let surface = hex(0x111215)
    static let surfaceRaised = hex(0x1A1B20)
    static let track = hex(0x25272D)

    static let textPrimary = hex(0xEDE9E2)
    static let textMuted = hex(0x9AA0AA)
    /// Lightest text step; stays above 4.5:1 on every surface.
    static let textSubtle = hex(0x888D96)
    static let onAccent = hex(0x120D04)

    // Staza is gold as light: nearly white inside, gold, amber around it.
    /// Inside a glowing line.
    static let core = hex(0xFFF6E0)
    /// Gold. For primary actions, links, selection and what the player has reached.
    static let accent = hex(0xFFBE4D)
    static let accentPressed = hex(0xEBA636)
    /// Amber. Only as a soft shine, never as a surface or for text.
    static let glow = hex(0xFF9A1F)
    static let success = hex(0x34C76F)
    static let danger = hex(0xFF5C5C)

    static let border = hex(0x292B31)

    private static func hex(_ value: UInt32) -> Color {
        Color(
            red: Double((value >> 16) & 0xFF) / 255,
            green: Double((value >> 8) & 0xFF) / 255,
            blue: Double(value & 0xFF) / 255
        )
    }
}

enum StazaSpacing {
    static let xxs: CGFloat = 2
    static let xs: CGFloat = 4
    static let sm: CGFloat = 8
    static let md: CGFloat = 16
    static let lg: CGFloat = 24
    static let xl: CGFloat = 32
}

enum StazaRadius {
    static let chip: CGFloat = 8
    static let card: CGFloat = 16
    static let panel: CGFloat = 24
}

/// Text styles map to system text styles so they scale with Dynamic Type.
/// Metric styles are condensed with tabular digits so changing numbers don't jitter.
enum StazaFont {
    static let display = Font.largeTitle.weight(.bold)
    static let title = Font.title2.weight(.bold)
    static let title3 = Font.title3.weight(.semibold)
    static let headline = Font.headline
    static let body = Font.body
    static let callout = Font.callout
    static let subheadline = Font.subheadline
    static let footnote = Font.footnote
    static let caption = Font.caption
    /// Small sentence-case label for metadata such as dates and metric names.
    static let overline = Font.caption.weight(.semibold)
    /// Section titles on scrolling screens.
    static let section = Font.title3.weight(.bold)

    // Numbers: one voice, SF Pro Condensed with tabular digits, on text styles so every size
    // scales with Dynamic Type.
    static let metricLarge = Font.largeTitle.weight(.semibold).width(.condensed).monospacedDigit()
    /// Stat tiles.
    static let metricMedium = Font.title3.weight(.semibold).width(.condensed).monospacedDigit()
    static let metric = Font.subheadline.weight(.medium).width(.condensed).monospacedDigit()
}
