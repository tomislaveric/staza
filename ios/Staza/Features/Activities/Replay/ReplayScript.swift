import Foundation

/// Everything the replay needs, prepared once from the activity detail: the route, the pacing,
/// stops, collectible moments, Flowline runs, timeline marks and XP gains. The engine asks it
/// for the state at a playback progress; it holds no playback state itself.
final class ReplayScript {
    /// Extra wall-clock seconds the replay lingers on each kind of moment (`activity-replay-map.js`).
    enum Hold {
        static let collectible = 4.0
        static let revisit = 2.0
        static let flowline = 1.0
        static let start = 1.5
        static let finish = 1.0
    }

    static let maxReplaySeconds = 240.0

    let route: [ReplayTrackPoint]
    let startedAt: Double
    let endedAt: Double
    let pacing: ReplayPacing
    let stops: [ReplayStop]
    let moments: [CollectibleMoment]
    let runs: [FlowlineRun]
    let events: [ReplayEvent]
    /// The ride's collectibles from the snapshot (shown pending until collected).
    let collectibles: [ReplayCollectible]
    let completions: [ReplayFlowline]
    let marks: [ReplayTimelineMark]
    let rewards: [ReplayRewardItem]
    let outcome: ReplayOutcome?
    /// Metres ridden, scaled to the activity's stated distance (HUD).
    let distanceAt: ReplayRouteDistance
    /// Metres ridden along the route itself (Flowline stats, as on web).
    let runDistanceAt: ReplayRouteDistance
    let persistedXp: Double
    let distanceMeters: Double?
    private var runStats: [String: ReplayFlowlineRuns.RunStats] = [:]

    /// Wall-clock length of the whole replay.
    var playbackSeconds: Double { pacing.durationSeconds / ReplayClock.playbackRate }

    init?(detail: ActivityDetail, locale: String = "en") {
        guard let raw = detail.replay?.activity?.route, raw.count >= 2 else { return nil }
        let route = raw.sorted { $0.timestampMs < $1.timestampMs }
        let startedAt = detail.replay?.activity?.startedAt ?? route[0].timestampMs
        let endedAt = detail.replay?.activity?.endedAt ?? route[route.count - 1].timestampMs
        guard endedAt > startedAt else { return nil }
        let result = detail.replay?.activityResult
        // The replay's own events (with source ids); older payloads only have the detail's list.
        let fallbackEvents: [ReplayEvent] = detail.events.map { event in
            ReplayEvent(sourceId: event.id, activityTimestamp: event.activityTimestamp, value: event.value,
                        latitude: event.latitude, longitude: event.longitude,
                        collectible: .init(name: event.collectible.name, type: event.category), repeatClaim: event.repeatClaim)
        }
        let events: [ReplayEvent] = result?.events ?? fallbackEvents
        let completions = result?.fartlekCompletions ?? []
        let stops = ReplayStops.detect(route)
        let runs = ReplayFlowlineRuns.runs(completions)

        let rate = ReplayClock.playbackRate
        var focus = [ReplayPacing.Focus(timestampMs: startedAt, holdSeconds: Hold.start)]
        focus += events.compactMap { event in
            event.activityTimestamp.map { .init(timestampMs: $0, holdSeconds: event.isRepeat ? Hold.revisit : Hold.collectible) }
        }
        focus += completions.map { .init(timestampMs: $0.completedAtTimestampMs, holdSeconds: Hold.flowline) }
        focus.append(.init(timestampMs: endedAt, holdSeconds: Hold.finish))
        focus = focus.map { .init(timestampMs: $0.timestampMs, holdSeconds: $0.holdSeconds * rate) }

        let stretches = runs.flatMap { run -> [ReplayPacing.Stretch] in
            let window = ReplayFlowlineRuns.startWindow(run)
            return [
                .init(startMs: run.startMs, endMs: run.endMs, playSeconds: run.playSeconds * rate, easeOutMs: ReplayFlowlineRuns.easeOutMs(run)),
                // A sharp slow-down right at the start line ("GO"), then the run picks up its pace.
                .init(startMs: window.startMs, endMs: window.endMs, holdSeconds: ReplayFlowlineRuns.startHoldSeconds * rate)
            ]
        }
        let duration = result?.duration ?? (endedAt - startedAt) / 1000
        pacing = ReplayPacing(
            startedAt: startedAt, endedAt: endedAt,
            baseSeconds: ReplayClock.durationUnits(duration),
            focus: focus,
            stops: stops.map { .init(startMs: $0.startMs, endMs: $0.endMs, holdSeconds: ReplayStops.seconds($0.kind) * rate) },
            stretches: stretches,
            maxSeconds: Self.maxReplaySeconds * rate
        )
        self.route = route
        self.startedAt = startedAt
        self.endedAt = endedAt
        self.stops = stops
        self.runs = runs
        self.events = events
        self.collectibles = result?.collectibles ?? []
        self.completions = completions
        self.moments = ReplayMoments.moments(events: events, collectibles: result?.collectibles ?? [], locale: locale)
        self.marks = ReplayHUD.timelineMarks(startedAt: startedAt, endedAt: endedAt, events: events, completions: completions, stops: stops)
        self.outcome = detail.replay?.outcome
        self.persistedXp = detail.xpEarned
        self.distanceMeters = detail.distanceMeters
        self.rewards = ReplayHUD.rewardItems(startedAt: startedAt, endedAt: endedAt, result: result, outcome: detail.replay?.outcome,
                                             events: events, persistedXp: detail.xpEarned)
        self.distanceAt = ReplayRouteDistance(route: route, totalMeters: detail.distanceMeters)
        self.runDistanceAt = ReplayRouteDistance(route: route)
    }

    /// Wall-clock playback seconds from an activity timestamp to the progress (negative before it).
    func secondsFrom(progress: Double) -> (Double) -> Double {
        let pacing = pacing
        return { timestampMs in (progress - pacing.progressAt(timestampMs)) * pacing.durationSeconds / ReplayClock.playbackRate }
    }

    func stats(for run: FlowlineRun) -> ReplayFlowlineRuns.RunStats {
        if let stats = runStats[run.id] { return stats }
        let distance = runDistanceAt
        let stats = ReplayFlowlineRuns.RunStats(route: route, run: run, distanceAt: { distance($0) })
        runStats[run.id] = stats
        return stats
    }

    /// The Flowline run at this moment, with its live numbers.
    struct RunFrame {
        let active: ReplayFlowlineRuns.Active
        let stats: ReplayFlowlineRuns.Stats
        let profile: [ReplayFlowlineRuns.ProfileSample]?
        let presence: Double
        let action: Double
    }

    func runFrame(progress: Double, timestampMs: Double, reduceMotion: Bool) -> RunFrame? {
        guard let active = ReplayFlowlineRuns.active(runs, timestampMs: timestampMs, secondsFrom: secondsFrom(progress: progress)) else { return nil }
        let stats = stats(for: active.run)
        return RunFrame(active: active, stats: stats.statsAt(timestampMs), profile: stats.profile,
                        presence: ReplayFlowlineRuns.presence(active),
                        action: ReplayFlowlineRuns.actionBlend(active, reduceMotion: reduceMotion))
    }

    /// Activity fraction (0..1) of a timestamp, for the timeline.
    func activityFraction(_ timestampMs: Double) -> Double {
        ReplayMath.clamp((timestampMs - startedAt) / max(1, endedAt - startedAt))
    }

    /// Playback progress for a timeline fraction (by activity time).
    func progress(forActivityFraction fraction: Double) -> Double {
        let clamped = ReplayMath.clamp(fraction)
        return clamped >= 1 ? 1 : pacing.progressAt(startedAt + clamped * (endedAt - startedAt))
    }
}
