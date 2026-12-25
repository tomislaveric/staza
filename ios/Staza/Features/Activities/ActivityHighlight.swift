import Foundation

/// What the light ride celebrates about one activity: a milestone, a record or its best stretch. The server
/// finds it; the words are written here.
struct ActivityHighlight: Decodable, Equatable, Sendable {
    /// A kind this version does not know is left out.
    enum Kind: String, Decodable, Sendable {
        case firstActivity = "first_activity", milestoneDistance = "milestone_distance", firstPlace = "first_place", milestoneCount = "milestone_count"
        case recordDistance = "record_distance", recordElevation = "record_elevation", recordFastestKm = "record_fastest_km"
        case climb, descent, nonstop, fastestKm = "fastest_km"
    }

    let kind: Kind
    /// Metres, seconds for a fastest kilometre, or a count.
    let value: Double
    var group: String? = nil
    var category: String? = nil
    /// When it happened or began, in the clock of the recording.
    var fromMs: Double? = nil
    var toMs: Double? = nil

    /// Has a gate of its own. A first place is celebrated by the place itself.
    var hasGate: Bool { fromMs != nil && kind != .firstPlace }

    /// "Your 100th kilometre on foot"
    func title(locale: Locale) -> String {
        /// `String(localized:locale:)` would only format in that language, not speak it.
        func text(_ resource: LocalizedStringResource) -> String {
            var resource = resource
            resource.locale = locale
            return String(localized: resource)
        }
        let isOnFoot = group == "foot"
        switch kind {
        case .firstActivity: return text("highlight.firstActivity")
        case .milestoneDistance:
            let count = StazaFormat.number(value / 1_000, locale: locale, fractionDigits: 0)
            return isOnFoot ? text("highlight.milestone.foot \(count)") : text("highlight.milestone.bike \(count)")
        case .milestoneCount:
            return text("highlight.milestone.count \(StazaFormat.number(value, locale: locale, fractionDigits: 0))")
        case .firstPlace:
            switch category {
            case "mountain_pass": return text("highlight.first.pass")
            case "peak": return text("highlight.first.peak")
            case "castle": return text("highlight.first.castle")
            case "waterfall": return text("highlight.first.waterfall")
            case "viewpoint": return text("highlight.first.viewpoint")
            default: return text("highlight.first.place")
            }
        case .recordDistance:
            return isOnFoot ? text("highlight.record.distance.foot") : text("highlight.record.distance.bike")
        case .recordElevation: return text("highlight.record.elevation")
        case .recordFastestKm: return text("highlight.record.fastestKm")
        case .climb: return text("highlight.climb")
        case .descent: return text("highlight.descent")
        case .nonstop: return text("highlight.nonstop")
        case .fastestKm: return text("highlight.fastestKm")
        }
    }

    /// The few large characters in the gate: "100 km", "+371 m", "1:32".
    func word(locale: Locale) -> String {
        func number(_ value: Double, _ digits: Int = 0) -> String { StazaFormat.number(value, locale: locale, fractionDigits: digits) }
        switch kind {
        case .firstActivity, .firstPlace, .milestoneCount: return number(value)
        case .milestoneDistance: return "\(number(value / 1_000)) km"
        case .recordDistance, .nonstop: return "\(number(value / 1_000, value < 10_000 ? 1 : 0)) km"
        case .recordElevation: return "\(number(value)) m"
        case .climb: return "+\(number(value)) m"
        case .descent: return "−\(number(value)) m"
        case .recordFastestKm, .fastestKm:
            let seconds = Int(value.rounded())
            return String(format: "%d:%02d", seconds / 60, seconds % 60)
        }
    }

    /// One line for the final picture.
    func summary(locale: Locale) -> String {
        switch kind {
        case .firstActivity, .firstPlace, .milestoneCount, .milestoneDistance: title(locale: locale)
        case .recordDistance: title(locale: locale)
        default: "\(title(locale: locale)): \(word(locale: locale))"
        }
    }
}

/// Never fails the whole activity: an unknown kind drops out.
struct ActivityHighlights: Decodable, Equatable, Sendable {
    var items: [ActivityHighlight]

    init(_ items: [ActivityHighlight] = []) { self.items = items }

    init(from decoder: Decoder) throws { items = (try? Lenient<ActivityHighlight>(from: decoder).values) ?? [] }
}
