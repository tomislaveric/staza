import SwiftUI

/// Design tokens mirroring the Figma `Staza iOS / Color` and `Staza iOS / Layout`
/// variable collections. The app is dark only, matching the web canvas.
enum StazaColor {
    static let canvas = hex(0x0D0E10)
    static let surface = hex(0x15171C)
    static let surfaceRaised = hex(0x1C1F26)
    static let track = hex(0x262A33)
    static let map = hex(0x0B0C0F)

    static let textPrimary = hex(0xEDE9E2)
    static let textMuted = hex(0x9AA0AA)
    /// Lightest text step; stays above 4.5:1 on every surface.
    static let textSubtle = hex(0x888D96)
    static let onAccent = hex(0x0D0E10)

    /// Staza yellow. Reserved for XP, rewards, the player's position and primary actions.
    static let accent = hex(0xF5C823)
    static let accentPressed = hex(0xE8B80A)
    static let success = hex(0x34C76F)
    static let danger = hex(0xFF5C5C)

    static let border = hex(0x2C3039)
    static let borderStrong = hex(0x3C3F48)

    static let rarityCommon = hex(0x8C919A)
    static let rarityRare = hex(0x5B9BD5)
    static let rarityEpic = hex(0x9B6BFF)
    /// Ember orange, kept apart from the accent so legendary finds don't read as buttons.
    static let rarityLegendary = hex(0xFF9A3D)

    static let markerRing = hex(0x7FBAD0)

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
    // scales with Dynamic Type. The level hero is `HeroNumber` (72 pt, scaled relative to
    // largeTitle). Matches the web's condensed display face (Barlow Condensed) in spirit.
    static let metricLarge = Font.largeTitle.weight(.semibold).width(.condensed).monospacedDigit()
    /// Stat tiles, XP rewards and the level XP count.
    static let metricMedium = Font.title3.weight(.semibold).width(.condensed).monospacedDigit()
    static let metric = Font.subheadline.weight(.medium).width(.condensed).monospacedDigit()
    static let metricSmall = Font.caption.weight(.medium).width(.condensed).monospacedDigit()
    /// Smallest readouts, such as badge counts and HUD labels.
    static let metricTiny = Font.caption2.weight(.medium).width(.condensed).monospacedDigit()
}
