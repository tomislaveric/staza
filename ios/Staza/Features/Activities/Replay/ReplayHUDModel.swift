import Foundation

/// Metres ridden by a moment, scaled so the end of the route matches the stated distance
/// (`replay-hud.js` `routeDistanceAt`).
struct ReplayRouteDistance {
    private let route: [ReplayTrackPoint]
    private let cumulative: [Double]
    private let scale: Double

    init(route: [ReplayTrackPoint], totalMeters: Double? = nil) {
        var cumulative = [Double](repeating: 0, count: route.count)
        for i in route.indices.dropFirst() {
            cumulative[i] = cumulative[i - 1] + ReplayMath.distanceMeters(route[i - 1].coordinate, route[i].coordinate)
        }
        let measured = cumulative.last ?? 0
        self.route = route
        self.cumulative = cumulative
        if let totalMeters, totalMeters.isFinite, totalMeters > 0, measured > 0 {
            scale = totalMeters / measured
        } else {
            scale = 1
        }
    }

    func callAsFunction(_ timestampMs: Double) -> Double {
        guard let first = route.first, let last = route.last, timestampMs > first.timestampMs else { return 0 }
        if timestampMs >= last.timestampMs { return cumulative[route.count - 1] * scale }
        let low = ReplayRoute.indexAtOrBefore(route, timestampMs), high = low + 1
        let span = route[high].timestampMs - route[low].timestampMs
        let fraction = (timestampMs - route[low].timestampMs) / (span != 0 ? span : 1)
        return (cumulative[low] + (cumulative[high] - cumulative[low]) * fraction) * scale
    }
}

/// A marker on the replay timeline, placed by activity time (0..1).
struct ReplayTimelineMark: Equatable, Identifiable {
    enum Kind: String, Equatable { case `break`, stop, flowline, collectible, revisit }
    let id: String
    let kind: Kind
    let at: Double
    /// Flowlines span from their start to their finish.
    var endAt: Double? = nil
    let timestampMs: Double
    let label: String
}

/// Level state after `gainedXp` more XP than at import (`activity-outcome.js` `levelStateAt`).
struct ReplayLevelState: Equatable {
    let level: Int
    let progressToNextLevel: Double
    let totalXp: Double
}

/// One XP gain of the ride, in activity time, for the HUD's running total (`replayRewardItems`).
struct ReplayRewardItem: Equatable {
    enum Kind: String, Comparable {
        case base, collectible, distance, flowline, quest
        static func < (lhs: Kind, rhs: Kind) -> Bool { lhs.rawValue < rhs.rawValue }
    }
    let kind: Kind
    let timestampMs: Double
    let xpGain: Double
    let order: Int
}

/// Numbers for the replay HUD, timeline and result (`replay-hud.js`, `replay-tab.js`). Pure functions.
enum ReplayHUD {
    static func timelineMarks(startedAt: Double, endedAt: Double, events: [ReplayEvent], completions: [ReplayFlowline], stops: [ReplayStop]) -> [ReplayTimelineMark] {
        let span = max(1, endedAt - startedAt)
        let at = { (timestamp: Double) in ReplayMath.clamp((timestamp - startedAt) / span) }
        let stopMarks = stops.enumerated().filter { $0.element.kind != .short }.map { index, stop in
            ReplayTimelineMark(id: "stop:\(index)", kind: stop.kind == .break ? .break : .stop, at: at(stop.startMs),
                               timestampMs: stop.startMs, label: stop.kind == .break ? "Break" : "Stop")
        }
        let flowlineMarks = completions.enumerated().filter { $0.element.completedAtTimestampMs.isFinite }.map { index, completion in
            let elapsed = completion.elapsedTimeS.flatMap { $0.isFinite ? $0 : nil } ?? 0
            let startMs = completion.completedAtTimestampMs - elapsed * 1000
            return ReplayTimelineMark(id: "flowline:\(index)", kind: .flowline, at: at(startMs), endAt: at(completion.completedAtTimestampMs),
                                      timestampMs: startMs, label: completion.fartlekName)
        }
        let eventMarks = events.enumerated().compactMap { index, event -> ReplayTimelineMark? in
            guard let timestamp = event.activityTimestamp, timestamp.isFinite else { return nil }
            return ReplayTimelineMark(id: "event:\(index)", kind: event.isRepeat ? .revisit : .collectible, at: at(timestamp),
                                      timestampMs: timestamp, label: event.collectible?.name ?? event.sourceId)
        }
        return stopMarks + flowlineMarks + eventMarks
    }

    /// "64.2 km" (one decimal below 100 km, none above).
    static func distanceLabel(_ meters: Double, locale: Locale = Locale(identifier: "en")) -> String {
        let km = meters / 1000
        return "\(StazaFormat.number(km, locale: locale, fractionDigits: km < 100 ? 1 : 0)) km"
    }

    static func levelState(_ outcome: ReplayOutcome, gainedXp: Double = 0) -> ReplayLevelState {
        let levels = outcome.progression.levels
        let total = outcome.progression.previousTotalXp + max(0, gainedXp)
        guard !levels.isEmpty else { return ReplayLevelState(level: outcome.progression.previousLevel, progressToNextLevel: 0, totalXp: total) }
        var index = 0
        while index + 1 < levels.count && levels[index + 1].totalXpRequired <= total { index += 1 }
        let current = levels[index]
        let nextLevelXp = index + 1 < levels.count ? levels[index + 1].totalXpRequired - current.totalXpRequired : 1
        let progress = ReplayMath.clamp((total - current.totalXpRequired) / nextLevelXp)
        return ReplayLevelState(level: current.level, progressToNextLevel: progress, totalXp: total)
    }

    /// Skill Points earned by the levels gained up to `level`.
    static func skillPointsEarned(_ outcome: ReplayOutcome, upToLevel level: Int) -> Int {
        outcome.progression.levels
            .filter { $0.level > outcome.progression.previousLevel && $0.level <= level }
            .reduce(0) { $0 + ($1.skillPointsAwarded ?? 0) }
    }

    /// The ride's XP gains in activity order: base, collectibles, distance milestones, Flowlines
    /// (their persisted share) and the quest bonus, reconciled to `persistedXp`.
    static func rewardItems(startedAt: Double?, endedAt: Double?, result: ActivityDetail.Replay.Result?, outcome: ReplayOutcome?,
                            events: [ReplayEvent], persistedXp: Double?) -> [ReplayRewardItem] {
        let eventItems = events.enumerated().compactMap { index, event -> ReplayRewardItem? in
            guard let timestamp = event.activityTimestamp, timestamp.isFinite else { return nil }
            let value = event.value ?? 0
            return ReplayRewardItem(kind: .collectible, timestampMs: timestamp, xpGain: value.isFinite ? value : 0, order: index)
        }
        let collectibleXp = eventItems.reduce(0) { $0 + $1.xpGain }
        let distanceXp = result?.distanceXp ?? 0
        let distanceItems = (result?.distanceXpRewards ?? []).enumerated()
            .filter { $0.element.activityTimestampMs.isFinite && $0.element.xpEarned.isFinite }
            .map { ReplayRewardItem(kind: .distance, timestampMs: $0.element.activityTimestampMs, xpGain: $0.element.xpEarned, order: $0.offset) }
        let baseXp = result?.baseXp ?? 0
        let questXp = outcome?.xp.quests ?? 0
        let baseItems = baseXp > 0 ? [ReplayRewardItem(kind: .base, timestampMs: startedAt ?? 0, xpGain: baseXp, order: 0)] : []
        let questItems = questXp > 0 ? [ReplayRewardItem(kind: .quest, timestampMs: endedAt ?? Double(Int.max), xpGain: questXp, order: 0)] : []
        let flowlines = (result?.fartlekCompletions ?? []).filter { $0.completedAtTimestampMs.isFinite }
        let totalXp = persistedXp ?? result?.totalPoints
        var flowlineXp = 0.0
        if !flowlines.isEmpty, let totalXp, totalXp.isFinite {
            let share = outcome?.xp.flowlines ?? (totalXp - baseXp - collectibleXp - distanceXp - questXp)
            flowlineXp = max(0, share) / Double(flowlines.count)
        }
        let flowlineItems = flowlines.enumerated().map {
            ReplayRewardItem(kind: .flowline, timestampMs: $0.element.completedAtTimestampMs, xpGain: flowlineXp, order: eventItems.count + $0.offset)
        }
        return (baseItems + eventItems + distanceItems + flowlineItems + questItems).sorted {
            ($0.timestampMs, $0.kind, $0.order) < ($1.timestampMs, $1.kind, $1.order)
        }
    }

    /// XP earned up to an activity timestamp.
    static func cumulativeXp(_ items: [ReplayRewardItem], at timestampMs: Double) -> Double {
        items.reduce(0) { $1.timestampMs <= timestampMs ? $0 + $1.xpGain : $0 }
    }

    /// Wall-clock playback seconds a row tap lands before its moment, so the approach is seen.
    static let momentLeadSeconds = 3.5

    /// Playback progress for a row tap: a few seconds before the moment, never before 0.
    static func momentSeekProgress(_ momentProgress: Double, playbackSeconds: Double, leadSeconds: Double = momentLeadSeconds) -> Double {
        guard momentProgress.isFinite else { return 0 }
        let lead = playbackSeconds.isFinite && playbackSeconds > 0 ? leadSeconds / playbackSeconds : 0
        return ReplayMath.clamp(momentProgress - lead)
    }
}

/// What the replay's one round button shows, and so what a tap does (`replay-hud.js`
/// `replayButtonState`): the next speed (2×, 4×), then skip to the end; restart once ended;
/// "center on rider" while playing after the map was moved by hand.
enum ReplayButton: Equatable {
    case play
    case speed(next: Int)
    case skip
    case restart
    case center

    static func state(ready: Bool, playing: Bool, ended: Bool, speed: Int, followSuspended: Bool) -> ReplayButton {
        if ended { return .restart }
        if !ready || !playing { return .play }
        if followSuspended { return .center }
        if speed < 2 { return .speed(next: 2) }
        if speed < 4 { return .speed(next: 4) }
        return .skip
    }

    /// The SF Symbol, or nil for a speed ("2×", "4×") shown as text.
    var systemImage: String? {
        switch self {
        case .play: "play.fill"
        case .speed: nil
        case .skip: "forward.end.fill"
        case .restart: "arrow.counterclockwise"
        case .center: "location.fill"
        }
    }

    var accessibilityLabel: LocalizedStringResource {
        switch self {
        case .play: "activityDetail.replay.play"
        case .speed(next: 2): "activityDetail.replay.speed2"
        case .speed: "activityDetail.replay.speed4"
        case .skip: "activityDetail.replay.skip"
        case .restart: "activityDetail.replay.restart"
        case .center: "activityDetail.replay.center"
        }
    }
}
