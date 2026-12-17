import SwiftUI

/// The one place that maps a rarity to its colour, pip count and name.
///
/// Colour alone isn't enough (rare blue and epic purple look alike to many players and in
/// sunlight), so every rarity also carries 1 to 4 pips. Anything that shows a rarity uses
/// both: `StazaChip(rarity:)` for chips and `StazaRarityPips` elsewhere.
enum StazaRarity: Int, CaseIterable, Comparable, Sendable {
    case common = 1, rare, epic, legendary

    var color: Color {
        switch self {
        case .common: StazaColor.rarityCommon
        case .rare: StazaColor.rarityRare
        case .epic: StazaColor.rarityEpic
        case .legendary: StazaColor.rarityLegendary
        }
    }

    /// Filled pips out of `StazaRarity.maxPips`.
    var pips: Int { rawValue }
    static let maxPips = StazaRarity.allCases.count

    var name: LocalizedStringKey {
        switch self {
        case .common: "rarity.common"
        case .rare: "rarity.rare"
        case .epic: "rarity.epic"
        case .legendary: "rarity.legendary"
        }
    }

    /// Rarity-like tier derived from an XP value, since the API no longer carries rarity.
    init(xp: Double) {
        switch xp {
        case 500...: self = .legendary
        case 250..<500: self = .epic
        case 100..<250: self = .rare
        default: self = .common
        }
    }

    static func < (lhs: StazaRarity, rhs: StazaRarity) -> Bool { lhs.rawValue < rhs.rawValue }
}

/// A row of four dots, `rarity.pips` of them filled, so rarities differ by count as well as colour.
/// Decorative: put the rarity name next to it (or in the accessibility label) for VoiceOver.
struct StazaRarityPips: View {
    let rarity: StazaRarity
    var size: CGFloat = 5
    @ScaledMetric(relativeTo: .caption) private var scale: CGFloat = 1

    var body: some View {
        let size = size * scale
        return HStack(spacing: size * 0.5) {
            ForEach(1...StazaRarity.maxPips, id: \.self) { index in
                if index <= rarity.pips {
                    Circle().fill(rarity.color)
                } else {
                    Circle().strokeBorder(rarity.color.opacity(0.55), lineWidth: max(1, size * 0.2))
                }
            }
            .frame(width: size, height: size)
        }
        .accessibilityHidden(true)
    }
}
