import Foundation

/// A collectible moment: one collection event joined with its collectible (`replay-moment.js`).
struct CollectibleMoment: Equatable, Identifiable, Sendable {
    let id: String
    let timestampMs: Double
    let coordinate: ReplayCoordinate
    let name: String
    let category: String
    let elevationMeters: Double?
    let description: String?
    let xp: Double
    let isRepeat: Bool
}

/// The collectible moment of the replay: anticipation → collect → settle, timed in wall-clock
/// seconds from the collection (`replay-moment.js`). Pure functions only.
enum ReplayMoments {
    static let anticipationSeconds = 3.0
    static let collectSeconds = 1.8
    static let settleSeconds = 1.2
    static let pulseSeconds = 1.1

    enum Phase: Equatable { case anticipation, collect, settle }

    struct Active: Equatable {
        let moment: CollectibleMoment
        let seconds: Double
        let phase: Phase
    }

    struct Visuals: Equatable {
        var presence: Double
        var collected: Bool
        var iconScale: Double
        var ringScale: Double
        var ringOpacity: Double
        var labelOpacity: Double
        var descriptionOpacity: Double
        var xpOpacity: Double
        var xpRise: Double
    }

    /// "Col du Pigeonnier · 432 m"; the name alone when the elevation is unknown.
    static func label(_ name: String, elevationMeters: Double?, format: (Double) -> String = { String(Int($0)) }) -> String {
        guard let elevationMeters, elevationMeters.isFinite else { return name }
        return "\(name) · \(format(elevationMeters.rounded())) m"
    }

    /// The Wikidata description in the app language, else English, else German.
    static func description(_ descriptions: [String: String]?, locale: String = "en") -> String? {
        for language in [locale, "en", "de"] {
            if let value = descriptions?[language]?.trimmingCharacters(in: .whitespacesAndNewlines), !value.isEmpty { return value }
        }
        return nil
    }

    /// Every collection event as a moment. Prefers the collectible's own position over the event's.
    static func moments(events: [ReplayEvent], collectibles: [ReplayCollectible], locale: String = "en") -> [CollectibleMoment] {
        let byId = Dictionary(collectibles.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        return events.enumerated().compactMap { index, event in
            guard let timestamp = event.activityTimestamp, timestamp.isFinite else { return nil }
            let collectible = byId[event.sourceId]
            guard let latitude = collectible?.latitude ?? event.latitude,
                  let longitude = collectible?.longitude ?? event.longitude,
                  latitude.isFinite, longitude.isFinite else { return nil }
            let value = event.value ?? 0
            return CollectibleMoment(
                id: "\(event.sourceId):\(index)",
                timestampMs: timestamp,
                coordinate: ReplayCoordinate(latitude: latitude, longitude: longitude),
                name: collectible?.name ?? event.collectible?.name ?? event.sourceId,
                category: collectible?.primaryCategory ?? event.collectible?.type ?? "coin",
                elevationMeters: collectible?.elevationMeters,
                description: description(collectible?.wikidataDescriptions, locale: locale),
                xp: value.isFinite ? value : 0,
                isRepeat: event.isRepeat
            )
        }
    }

    /// The moment at the current playback position; when windows overlap, the one nearest its collection.
    static func active(_ moments: [CollectibleMoment], secondsFrom: (Double) -> Double) -> Active? {
        var best: (moment: CollectibleMoment, seconds: Double)?
        for moment in moments {
            let seconds = secondsFrom(moment.timestampMs)
            if seconds < -anticipationSeconds || seconds > collectSeconds + settleSeconds { continue }
            if best == nil || abs(seconds) < abs(best!.seconds) { best = (moment, seconds) }
        }
        guard let best else { return nil }
        let phase: Phase = best.seconds < 0 ? .anticipation : best.seconds < collectSeconds ? .collect : .settle
        return Active(moment: best.moment, seconds: best.seconds, phase: phase)
    }

    /// Numbers for one frame of the moment, all 0..1 or scale factors.
    static func visuals(seconds: Double, reduceMotion: Bool = false) -> Visuals {
        let collected = seconds >= 0
        let end = collectSeconds + settleSeconds
        let presence = ReplayMath.smoothstep(-anticipationSeconds, -anticipationSeconds + 0.8, seconds)
            * (1 - ReplayMath.smoothstep(end - 0.5, end, seconds))

        if !collected {
            let approach = ReplayMath.smoothstep(-anticipationSeconds, 0, seconds)
            let pulse = reduceMotion ? 0.5 : (seconds + anticipationSeconds).truncatingRemainder(dividingBy: pulseSeconds) / pulseSeconds
            return Visuals(
                presence: presence,
                collected: false,
                iconScale: 1 + 0.5 * approach,
                ringScale: reduceMotion ? 1.3 : 1 + 0.8 * ReplayMath.easeOut(pulse),
                ringOpacity: presence * (reduceMotion ? 0.6 : 0.85 * (1 - pulse)),
                labelOpacity: presence * 0.85 * ReplayMath.smoothstep(-1.6, -0.6, seconds),
                descriptionOpacity: 0,
                xpOpacity: 0,
                xpRise: 0
            )
        }

        let pop = reduceMotion ? 1 : ReplayMath.easeOut(seconds / 0.35)
        let settle = ReplayMath.smoothstep(collectSeconds, end, seconds)
        let burst = ReplayMath.clamp(seconds / 0.9)
        let xpProgress = ReplayMath.clamp(seconds / collectSeconds)
        let peak = 1.5 + 0.6 * pop
        return Visuals(
            presence: presence,
            collected: true,
            iconScale: peak + (1 - peak) * settle,
            ringScale: reduceMotion ? 1.3 : 1 + 2.2 * ReplayMath.easeOut(burst),
            ringOpacity: presence * (reduceMotion ? 0.8 * (1 - settle) : 0.95 * (1 - burst)),
            labelOpacity: presence * (1 - settle),
            descriptionOpacity: presence * (reduceMotion ? 1 : ReplayMath.smoothstep(0.2, 0.5, seconds)) * (1 - settle),
            xpOpacity: presence * ReplayMath.smoothstep(0, 0.2, seconds) * (1 - ReplayMath.smoothstep(collectSeconds * 0.7, collectSeconds, seconds)),
            xpRise: reduceMotion ? 0.5 : ReplayMath.easeOut(xpProgress)
        )
    }
}
