import Foundation
import Observation
import QuartzCore

struct Basemap: Decodable, Equatable, Sendable {
    let styleUrl: String
    let attribution: String?
    var palette: MapPalette? = nil

    /// The served overlay palette, or the web defaults for older servers.
    var mapPalette: MapPalette { palette ?? .standard }
}

/// What the map draws for a playback position. The map coordinator implements it; the player calls
/// it once per display frame, camera first, so the rider and overlays stay in step with the map.
@MainActor
protocol ReplayRendering: AnyObject {
    func render(progress: Double, moveCamera: Bool)
    /// Forgets camera smoothing and starts following again (a new replay, or a seek).
    func resetCamera(resumeFollowing: Bool)
    /// Frames the whole route above `bottomInset` points of docked UI.
    func showOverview(bottomInset: CGFloat, animated: Bool)
    /// Keeps the map's logo and attribution clear of the docked UI.
    func setDockHeight(_ height: CGFloat)
}

/// The HUD numbers for one frame (`replay-tab.js` `updateHud`, `updateRunHud`).
struct ReplayHUDState: Equatable {
    struct Run: Equatable {
        var id: String
        var name: String
        var isNew: Bool
        var finished: Bool
        var speedKmh: Double
        var elapsedS: Double
        var gapS: Double?
        var showGap: Bool
        var previousBestS: Double?
        var fraction: Double
        var distanceMeters: Double
        var lengthMeters: Double
        var profile: [ReplayFlowlineRuns.ProfileSample]?
        var elevationM: Double?
        var gainM: Double?
        var verdictKind: ReplayFlowlineRuns.VerdictKind
        var verdictGap: Double?
        var runElapsedS: Double
        var averageSpeedMps: Double
        var xp: Double?
    }

    var xp: Double = 0
    var level: Int?
    var levelProgress: Double = 0
    var distanceMeters: Double = 0
    var timestampMs: Double = 0
    /// Activity time share, for the timeline fill.
    var fraction: Double = 0
    var run: Run?
    /// 0..1 action-mode blend, for the vignette.
    var action: Double = 0
}

/// Plays the replay: a display-link driver over the paced playback (`activity-replay-map.js`
/// `play`/`pause`/`seek`). Progress advances at `ReplayClock.playbackRate` replay units per second.
@MainActor
@Observable
final class ReplayModel {
    static let xpAnimationSeconds = 0.42

    let script: ReplayScript
    private(set) var basemap: Basemap?
    private(set) var basemapFailed = false
    private(set) var isPlaying = false
    /// True once the replay played (or was jumped) to its end; cleared when it plays again.
    private(set) var isEnded = false
    /// The result bar was closed by the person.
    var resultDismissed = false
    private(set) var progress: Double = 0
    private(set) var hud = ReplayHUDState()
    /// Playback speed: 1, 2 or 4.
    private(set) var speed = 1
    /// The person moved the map, so the camera stopped following the rider (set by the renderer).
    var followSuspended = false

    /// What the round button shows and does.
    var button: ReplayButton {
        ReplayButton.state(ready: basemap != nil, playing: isPlaying, ended: isEnded, speed: speed,
                           followSuspended: followSuspended)
    }
    var reduceMotion = false

    @ObservationIgnored weak var renderer: ReplayRendering? {
        didSet {
            guard let renderer else { return }
            renderer.setDockHeight(dockHeight)
            renderer.render(progress: progress, moveCamera: false)
            // Plays once the map is ready, like the web replay.
            if autoplay && progress == 0 && !isPlaying {
                autoplay = false
                play()
            }
        }
    }
    /// Starts playing as soon as the map is ready.
    @ObservationIgnored var autoplay = true
    /// Height of the docked UI at the bottom of the map, so the overview frames the route above it.
    @ObservationIgnored var dockHeight: CGFloat = 0 {
        didSet { if dockHeight != oldValue { renderer?.setDockHeight(dockHeight) } }
    }

    private let api: APIClient
    @ObservationIgnored private var displayLink: CADisplayLink?
    @ObservationIgnored private var lastTick: CFTimeInterval?
    @ObservationIgnored private var replayStarted = false
    @ObservationIgnored private var xpFrom: Double = 0
    @ObservationIgnored private var xpTarget: Double = 0
    @ObservationIgnored private var xpStartedAt: CFTimeInterval?
    @ObservationIgnored private var previousProgress: Double?

    init(api: APIClient, script: ReplayScript) {
        self.api = api
        self.script = script
        hud = makeHUD(progress: 0, xp: 0)
    }

    var duration: Double { script.pacing.durationSeconds }
    var playbackSeconds: Double { script.playbackSeconds }
    var timestampMs: Double { script.pacing.timestampAt(progress) }

    func loadBasemap() async {
        guard basemap == nil else { return }
        do {
            basemap = try await api.get("/api/world/basemap")
            basemapFailed = false
        } catch is CancellationError {
            return
        } catch {
            basemapFailed = true
        }
    }

    // MARK: Playback

    func play() {
        guard !isPlaying else { return }
        if progress >= 1 {
            progress = 0
            speed = 1
            replayStarted = false
            renderer?.resetCamera(resumeFollowing: true)
            followSuspended = false
        }
        if !replayStarted {
            replayStarted = true
            previousProgress = nil
            setXP(0, immediate: true)
        }
        isEnded = false
        resultDismissed = false
        isPlaying = true
        lastTick = nil
        let link = CADisplayLink(target: DisplayLinkProxy(self), selector: #selector(DisplayLinkProxy.tick(_:)))
        link.preferredFrameRateRange = CAFrameRateRange(minimum: 30, maximum: 120, preferred: 60)
        link.add(to: .main, forMode: .common)
        displayLink = link
    }

    func pause() {
        displayLink?.invalidate()
        displayLink = nil
        lastTick = nil
        isPlaying = false
    }

    /// The round button: next speed, skip to the end, center again, or play.
    func tapButton() {
        switch button {
        case .speed(let next): speed = next
        case .skip: skipToEnd()
        case .center: recenter()
        case .play, .restart: play()
        }
    }

    /// Jumps to the end: the final state, as if played through.
    func skipToEnd() {
        pause()
        progress = 1
        replayStarted = true
        renderer?.render(progress: 1, moveCamera: false)
        finish()
    }

    /// Follows the rider again after the person moved the map.
    func recenter() {
        renderer?.resetCamera(resumeFollowing: true)
        followSuspended = false
        if !isPlaying { frame(now: CACurrentMediaTime(), moveCamera: true) }
    }

    /// Jumps to a playback progress (0..1); keeps playing if it was playing.
    func seek(to target: Double) {
        progress = ReplayMath.clamp(target)
        lastTick = nil
        replayStarted = true
        renderer?.resetCamera(resumeFollowing: true)
        followSuspended = false
        if progress < 1 { isEnded = false }
        frame(now: CACurrentMediaTime(), moveCamera: true)
    }

    /// Jumps to a few seconds before a collectible moment and plays.
    func playMoment(at timestampMs: Double) {
        seek(to: ReplayHUD.momentSeekProgress(script.pacing.progressAt(timestampMs), playbackSeconds: playbackSeconds))
        speed = 1
        play()
    }

    /// Seeks by activity time (the timeline is drawn by activity time).
    func seek(activityFraction: Double) { seek(to: script.progress(forActivityFraction: activityFraction)) }

    fileprivate func tick(_ link: CADisplayLink) {
        let now = link.timestamp
        let dt = lastTick.map { min(0.1, now - $0) } ?? 0
        lastTick = now
        // Replay units per wall second, as a share of the paced length.
        progress = min(1, progress + dt * ReplayClock.playbackRate * Double(speed) / max(duration, 0.001))
        frame(now: now, moveCamera: true)
        if progress >= 1 {
            pause()
            finish()
        }
    }

    private func finish() {
        isEnded = true
        setXP(script.persistedXp, immediate: true)
        hud = makeHUD(progress: 1, xp: script.persistedXp)
        renderer?.showOverview(bottomInset: dockHeight, animated: !reduceMotion)
    }

    /// Re-frames the finished route after the dock changed height.
    func refitOverview() {
        guard isEnded else { return }
        renderer?.showOverview(bottomInset: dockHeight, animated: !reduceMotion)
    }

    private func frame(now: CFTimeInterval, moveCamera: Bool) {
        renderer?.render(progress: progress, moveCamera: moveCamera)
        let timestamp = script.pacing.timestampAt(progress)
        if progress >= 1 {
            previousProgress = progress
            if !isPlaying { finish() }
            return
        }
        let seeked = previousProgress.map { progress < $0 || progress - $0 > 0.05 } ?? true
        setXP(ReplayHUD.cumulativeXp(script.rewards, at: timestamp), immediate: seeked)
        previousProgress = progress
        hud = makeHUD(progress: progress, xp: animatedXP(now: now))
    }

    // MARK: XP count-up

    private func setXP(_ target: Double, immediate: Bool) {
        guard immediate || target != xpTarget else { return }
        xpFrom = immediate || reduceMotion ? target : hud.xp
        xpTarget = target
        xpStartedAt = immediate || reduceMotion ? nil : CACurrentMediaTime()
    }

    private func animatedXP(now: CFTimeInterval) -> Double {
        guard let started = xpStartedAt else { return xpTarget }
        let t = ReplayMath.clamp((now - started) / Self.xpAnimationSeconds)
        if t >= 1 { xpStartedAt = nil }
        return (xpFrom + (xpTarget - xpFrom) * ReplayMath.easeOut(t)).rounded()
    }

    // MARK: HUD

    private func makeHUD(progress: Double, xp: Double) -> ReplayHUDState {
        let timestamp = script.pacing.timestampAt(progress)
        var state = ReplayHUDState()
        state.xp = xp
        if let outcome = script.outcome {
            let level = ReplayHUD.levelState(outcome, gainedXp: xp)
            state.level = level.level
            state.levelProgress = level.progressToNextLevel
        }
        state.distanceMeters = script.distanceAt(timestamp)
        state.timestampMs = timestamp
        state.fraction = script.activityFraction(timestamp)
        if progress < 1, let frame = script.runFrame(progress: progress, timestampMs: timestamp, reduceMotion: reduceMotion) {
            state.action = frame.action
            // The Flowline HUD shows from the start line through the result.
            if frame.presence > 0.05 && frame.active.phase != .approach {
                let run = frame.active.run, stats = frame.stats, phase = frame.active.phase
                let verdict = ReplayFlowlineRuns.verdict(elapsedS: run.elapsedS, previousBestS: run.previousBestS)
                state.run = .init(
                    id: run.id, name: run.name, isNew: run.hiddenFound, finished: phase == .result,
                    speedKmh: stats.speedMps * 3.6, elapsedS: stats.elapsedS,
                    gapS: stats.gapS, showGap: stats.gapS != nil && phase == .run && stats.fraction > 0.05,
                    previousBestS: run.previousBestS, fraction: stats.fraction, distanceMeters: stats.distanceMeters,
                    lengthMeters: run.lengthMeters, profile: frame.profile, elevationM: stats.elevationM, gainM: stats.gainM,
                    verdictKind: verdict.kind, verdictGap: verdict.gap, runElapsedS: run.elapsedS,
                    averageSpeedMps: run.averageSpeedMps, xp: run.xp
                )
            }
        }
        return state
    }
}

/// Breaks the display link's strong reference to its target.
private final class DisplayLinkProxy: NSObject {
    weak var model: ReplayModel?
    init(_ model: ReplayModel) { self.model = model }

    @MainActor @objc func tick(_ link: CADisplayLink) {
        guard let model else { return link.invalidate() }
        model.tick(link)
    }
}
