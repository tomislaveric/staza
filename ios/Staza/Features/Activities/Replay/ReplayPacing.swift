import Foundation

/// Base length and rate of the replay (`public/replay.js`).
enum ReplayClock {
    /// Replay units advanced per wall-clock second: a long ride's 30 units play in 150 s
    /// (before collectibles and Flowlines add hold time).
    static let playbackRate = 0.2

    /// Base length in replay units, from the activity's duration in seconds.
    static func durationUnits(_ durationSeconds: Double) -> Double { min(30, max(12, durationSeconds / 120)) }

    /// Wall-clock seconds of the base length (without hold time).
    static func wallSeconds(_ durationSeconds: Double) -> Double { durationUnits(durationSeconds) / playbackRate }
}

/// Event-based pacing (`replay-camera.js` `replayPacing`). Playback progress maps to activity time
/// through a weight curve: Gaussian focus bumps add hold time at moments, stops fold into a fixed
/// beat, stretches (Flowline runs) get at least their playback time, and `maxSeconds` caps it all.
struct ReplayPacing {
    struct Focus: Equatable { var timestampMs: Double; var holdSeconds: Double }
    struct Fold: Equatable { var startMs: Double; var endMs: Double; var holdSeconds: Double }
    struct Stretch: Equatable {
        var startMs: Double
        var endMs: Double
        var playSeconds: Double = 0
        var holdSeconds: Double = 0
        var easeOutMs: Double = 0
    }

    static let grid = 4000
    static let defaultSigma = 0.012

    let startedAt: Double
    let endedAt: Double
    let durationSeconds: Double
    /// Activity milliseconds per playback second on an ordinary stretch (no hold, no stop).
    let baseActivityMsPerSecond: Double
    private let span: Double
    private let sigma: Double
    private let bumpPositions: [Double]
    private let cumulative: [Double]
    private let total: Double

    init(startedAt: Double, endedAt: Double, baseSeconds: Double, focus: [Focus] = [], stops: [Fold] = [],
         stretches: [Stretch] = [], maxSeconds: Double = .infinity, sigma: Double = ReplayPacing.defaultSigma) {
        let span = max(1, endedAt - startedAt)
        let clamp = { (value: Double) in ReplayMath.clamp(value) }
        let bumps = focus
            .filter { $0.timestampMs.isFinite && $0.holdSeconds > 0 }
            .map { (p: clamp(($0.timestampMs - startedAt) / span), amplitude: $0.holdSeconds / (baseSeconds * sigma * Double.pi.squareRoot())) }

        let folds = stops
            .map { (from: clamp(($0.startMs - startedAt) / span), to: clamp(($0.endMs - startedAt) / span), hold: $0.holdSeconds) }
            .filter { $0.to > $0.from && $0.hold > 0 }
            .map { (from: $0.from, to: $0.to, weight: $0.hold / (baseSeconds * ($0.to - $0.from))) }
        let baseWeight = { (p: Double) -> Double in
            for fold in folds where p >= fold.from && p <= fold.to { return min(1, fold.weight) }
            return 1
        }

        var slows: [(from: Double, to: Double, tail: Double, extra: Double)] = []
        for stretch in stretches {
            let from = clamp((stretch.startMs - startedAt) / span)
            let to = clamp((stretch.endMs - startedAt) / span)
            guard to > from, stretch.playSeconds > 0 || stretch.holdSeconds > 0 else { continue }
            let share: Double = baseSeconds * (to - from)
            let extra: Double = max(0, stretch.playSeconds / share - 1) + stretch.holdSeconds / share
            guard extra > 0 else { continue }
            slows.append((from, to, max(0, stretch.easeOutMs / span), extra))
        }
        let slowSum = { (p: Double, scale: Double) -> Double in
            var sum = 0.0
            for slow in slows {
                if p >= slow.from && p <= slow.to {
                    sum += scale * slow.extra
                } else if p > slow.to && p < slow.to + slow.tail {
                    // Ease out: the playback rate (1 / weight) climbs back to normal smoothly, no jump.
                    let rateInside = 1 / (1 + scale * slow.extra)
                    let rate = rateInside + (1 - rateInside) * ReplayMath.smoothstep(0, 1, (p - slow.to) / slow.tail)
                    sum += 1 / rate - 1
                }
            }
            return sum
        }
        let bumpSum = { (p: Double, scale: Double) -> Double in
            var sum = slowSum(p, scale)
            for bump in bumps { sum += scale * bump.amplitude * exp(-pow((p - bump.p) / sigma, 2)) }
            return sum
        }
        let grid = Self.grid
        let integrate = { (scale: Double) -> [Double] in
            var cumulative = [Double](repeating: 0, count: grid + 1)
            var previous = baseWeight(0) + bumpSum(0, scale)
            for i in 1...grid {
                let p = Double(i) / Double(grid)
                let current = baseWeight(p) + bumpSum(p, scale)
                cumulative[i] = cumulative[i - 1] + (previous + current) / (2 * Double(grid))
                previous = current
            }
            return cumulative
        }

        var cumulative = integrate(1)
        let baseTotal = integrate(0)[grid]
        if baseSeconds * cumulative[grid] > maxSeconds && cumulative[grid] > baseTotal {
            let scale = max(0, (maxSeconds / baseSeconds - baseTotal) / (cumulative[grid] - baseTotal))
            cumulative = integrate(scale)
        }
        let total = cumulative[grid]
        self.startedAt = startedAt
        self.endedAt = endedAt
        self.span = span
        self.sigma = sigma
        self.bumpPositions = bumps.map(\.p)
        self.cumulative = cumulative
        self.total = total
        self.durationSeconds = (min(maxSeconds, baseSeconds * total) * 1000).rounded() / 1000
        self.baseActivityMsPerSecond = span / baseSeconds
    }

    private func progressAtFraction(_ p: Double) -> Double {
        let x = ReplayMath.clamp(p) * Double(Self.grid)
        let i = min(Self.grid - 1, Int(x.rounded(.down)))
        return (cumulative[i] + (cumulative[i + 1] - cumulative[i]) * (x - Double(i))) / total
    }

    private func fractionAtProgress(_ u: Double) -> Double {
        let target = ReplayMath.clamp(u) * total
        var low = 0, high = Self.grid
        while high - low > 1 {
            let mid = (low + high) >> 1
            if cumulative[mid] < target { low = mid } else { high = mid }
        }
        let segment = cumulative[high] - cumulative[low]
        return (Double(low) + (target - cumulative[low]) / (segment != 0 ? segment : 1)) / Double(Self.grid)
    }

    /// Activity timestamp at playback progress `u` (0..1).
    func timestampAt(_ u: Double) -> Double {
        if u >= 1 { return endedAt }
        if u <= 0 { return startedAt }
        return startedAt + span * fractionAtProgress(u)
    }

    /// Playback progress (0..1) at an activity timestamp.
    func progressAt(_ timestampMs: Double) -> Double { progressAtFraction((timestampMs - startedAt) / span) }

    /// 0 far from any focus moment, 1 right at one. Drives camera zoom and pitch.
    func focusAt(_ timestampMs: Double) -> Double {
        let p = (timestampMs - startedAt) / span
        return min(1, bumpPositions.reduce(0) { $0 + exp(-pow((p - $1) / sigma, 2)) })
    }

    /// Activity milliseconds that pass per playback second at progress `u`.
    func activityMsPerSecondAt(_ u: Double) -> Double {
        let delta = 0.002
        let from = max(0, u - delta), to = min(1, u + delta)
        return (timestampAt(to) - timestampAt(from)) / ((to - from) * durationSeconds)
    }
}
