import Foundation

/// A completed Flowline played as a run (`replay-flowline.js` `flowlineRuns`).
struct FlowlineRun: Equatable, Identifiable, Sendable {
    let id: String
    let fartlekId: String
    let name: String
    /// Turned to the direction ridden, so the first point is the start line.
    let coordinates: [ReplayCoordinate]
    let lengthMeters: Double
    let startMs: Double
    let endMs: Double
    let elapsedS: Double
    let averageSpeedMps: Double
    let previousBestS: Double?
    let hiddenFound: Bool
    let xp: Double?
    let playSeconds: Double
}

/// Flowline runs in the replay: approach → run → result, with live numbers. Pure functions only.
enum ReplayFlowlineRuns {
    /// Wall-clock seconds the gate shows before the start, and the result stays after the finish.
    static let approachSeconds = 2.4
    static let resultSeconds = 2.4
    /// Extra wall-clock seconds the replay slows down for right at the start line.
    static let startHoldSeconds = 0.0
    static let gainThresholdM = 3.0
    static let speedWindowMs = 4_000.0
    static let metresPerDegree = 111_320.0

    enum Phase: Equatable { case approach, run, result }

    struct Active: Equatable {
        let run: FlowlineRun
        let phase: Phase
        /// Wall-clock seconds from the start / finish (negative before).
        let sinceStart: Double
        let sinceFinish: Double
    }

    /// Wall-clock seconds a run plays for: 4 s for short ones up to 8 s for long ones.
    static func playSeconds(lengthMeters: Double) -> Double { ReplayMath.clamp(2 + lengthMeters / 1000 * 1.5, 4, 8) }

    /// Ride time after the finish over which playback speeds back up to normal (1.5 to 4 min).
    static func easeOutMs(_ run: FlowlineRun) -> Double { easeOutMs(elapsedS: run.elapsedS) }
    static func easeOutMs(elapsedS: Double) -> Double { ReplayMath.clamp(elapsedS * 1000, 90_000, 240_000) }

    /// The stretch right at the start line that the replay slows down for.
    static func startWindow(_ run: FlowlineRun) -> (startMs: Double, endMs: Double) {
        let afterMs = ReplayMath.clamp(run.elapsedS * 1000 * 0.08, 10_000, 25_000)
        return (run.startMs - 2_000, min(run.endMs, run.startMs + afterMs))
    }

    static func runs(_ completions: [ReplayFlowline]) -> [FlowlineRun] {
        completions.enumerated().compactMap { index, completion -> FlowlineRun? in
            guard completion.completedAtTimestampMs.isFinite, let elapsed = completion.elapsedTimeS, elapsed.isFinite, elapsed > 0 else { return nil }
            let coordinates = (completion.fartlekGeometry?.coordinates ?? []).compactMap { pair in
                pair.count >= 2 ? ReplayCoordinate(latitude: pair[1], longitude: pair[0]) : nil
            }
            let snapshot = completion.fartlekLengthMSnapshot ?? 0
            let lengthMeters = snapshot.isFinite && snapshot > 0 ? snapshot : lineLength(coordinates)
            let best = completion.previousBestElapsedTimeS
            let id = completion.fartlekId ?? completion.fartlekName
            return FlowlineRun(
                id: "\(id):\(index)",
                fartlekId: id,
                name: completion.fartlekName.isEmpty ? id : completion.fartlekName,
                coordinates: completion.traversalDirection == "b_to_a" ? coordinates.reversed() : coordinates,
                lengthMeters: lengthMeters,
                startMs: completion.completedAtTimestampMs - elapsed * 1000,
                endMs: completion.completedAtTimestampMs,
                elapsedS: elapsed,
                averageSpeedMps: completion.averageSpeedMps ?? (lengthMeters / elapsed),
                previousBestS: best.flatMap { $0.isFinite && $0 > 0 ? $0 : nil },
                hiddenFound: completion.hiddenFound ?? false,
                xp: completion.xp,
                playSeconds: playSeconds(lengthMeters: lengthMeters)
            )
        }
        .sorted { $0.startMs < $1.startMs }
    }

    /// The run at the current playback position. Overlapping windows: the run being ridden wins,
    /// else the one whose start is nearest.
    static func active(_ runs: [FlowlineRun], timestampMs: Double, secondsFrom: (Double) -> Double) -> Active? {
        var best: Active?
        for run in runs {
            let sinceStart = secondsFrom(run.startMs)
            let sinceFinish = secondsFrom(run.endMs)
            if sinceStart < -approachSeconds || sinceFinish > resultSeconds { continue }
            let phase: Phase = timestampMs < run.startMs ? .approach : timestampMs < run.endMs ? .run : .result
            let candidate = Active(run: run, phase: phase, sinceStart: sinceStart, sinceFinish: sinceFinish)
            if let current = best {
                if (phase == .run && current.phase != .run)
                    || (phase == current.phase && abs(sinceStart) < abs(current.sinceStart)) { best = candidate }
            } else {
                best = candidate
            }
        }
        return best
    }

    /// 0 = ordinary follow, 1 = action mode. Reduced motion keeps the ordinary camera.
    static func actionBlend(_ active: Active?, reduceMotion: Bool = false) -> Double {
        guard let active, !reduceMotion else { return 0 }
        return ReplayMath.smoothstep(-0.5, 0.5, active.sinceStart)
            * (1 - ReplayMath.smoothstep(resultSeconds - 1, resultSeconds, active.sinceFinish))
    }

    /// 0..1 for the gate and the HUD: fades in over the approach, out at the end of the result.
    static func presence(_ active: Active?) -> Double {
        guard let active else { return 0 }
        return ReplayMath.smoothstep(-approachSeconds, -approachSeconds + 0.5, active.sinceStart)
            * (1 - ReplayMath.smoothstep(resultSeconds - 0.5, resultSeconds, active.sinceFinish))
    }

    // MARK: Line helpers

    static func segmentMeters(_ a: ReplayCoordinate, _ b: ReplayCoordinate) -> Double {
        let cosLat = cos((a.latitude + b.latitude) / 2 * .pi / 180)
        return hypot((b.longitude - a.longitude) * cosLat, b.latitude - a.latitude) * metresPerDegree
    }

    static func lineLength(_ coordinates: [ReplayCoordinate]) -> Double {
        guard coordinates.count > 1 else { return 0 }
        return (1..<coordinates.count).reduce(0) { $0 + segmentMeters(coordinates[$1 - 1], coordinates[$1]) }
    }

    /// The point at a 0..1 share of the line's length.
    static func pointAlongLine(_ coordinates: [ReplayCoordinate], _ fraction: Double) -> ReplayCoordinate? {
        guard let first = coordinates.first else { return nil }
        if coordinates.count == 1 { return first }
        let target = ReplayMath.clamp(fraction) * lineLength(coordinates)
        var walked = 0.0
        for i in 1..<coordinates.count {
            let length = segmentMeters(coordinates[i - 1], coordinates[i])
            if walked + length >= target {
                let t = length > 0 ? (target - walked) / length : 0
                let a = coordinates[i - 1], b = coordinates[i]
                return ReplayCoordinate(latitude: a.latitude + (b.latitude - a.latitude) * t,
                                        longitude: a.longitude + (b.longitude - a.longitude) * t)
            }
            walked += length
        }
        return coordinates.last
    }

    /// The line up to a 0..1 share of its length, ending exactly at that point.
    static func lineUpTo(_ coordinates: [ReplayCoordinate], _ fraction: Double) -> [ReplayCoordinate] {
        guard coordinates.count >= 2, fraction > 0 else { return [] }
        let target = ReplayMath.clamp(fraction) * lineLength(coordinates)
        var result = [coordinates[0]]
        var walked = 0.0
        for i in 1..<coordinates.count {
            let length = segmentMeters(coordinates[i - 1], coordinates[i])
            if walked + length >= target {
                if let point = pointAlongLine(coordinates, fraction) { result.append(point) }
                return result
            }
            result.append(coordinates[i])
            walked += length
        }
        return result
    }

    /// Compass bearing of the line `aheadMeters` past the share `fraction`, for a calm action camera.
    static func bearingAlongLine(_ coordinates: [ReplayCoordinate], _ fraction: Double, aheadMeters: Double = 150) -> Double? {
        let length = lineLength(coordinates)
        guard length > 0 else { return nil }
        let ahead = aheadMeters / length
        // Near the finish, look at the last stretch instead of a point past the end.
        let fromFraction = max(0, min(ReplayMath.clamp(fraction), 1 - ahead))
        guard let a = pointAlongLine(coordinates, fromFraction), let b = pointAlongLine(coordinates, min(1, fromFraction + ahead)) else { return nil }
        let cosLat = cos(a.latitude * .pi / 180)
        let east = (b.longitude - a.longitude) * cosLat, north = b.latitude - a.latitude
        if east == 0 && north == 0 { return nil }
        return atan2(east, north) * 180 / .pi
    }

    // MARK: Live numbers

    /// Climbed metres along a series of altitudes, ignoring wobbles smaller than the threshold.
    static func elevationGain(_ elevations: [Double], threshold: Double = gainThresholdM) -> [Double] {
        guard var reference = elevations.first else { return [] }
        var gains = [0.0]
        var total = 0.0
        for value in elevations.dropFirst() {
            if value > reference + threshold {
                total += value - reference
                reference = value
            } else if value < reference {
                reference = value
            }
            gains.append(total)
        }
        return gains
    }

    /// Altitude at a timestamp, interpolated between the two route points around it.
    static func elevationAt(_ route: [ReplayTrackPoint], _ timestampMs: Double) -> Double? {
        guard let first = route.first, let last = route.last else { return nil }
        if timestampMs <= first.timestampMs { return first.elevationM }
        if timestampMs >= last.timestampMs { return last.elevationM }
        let low = ReplayRoute.indexAtOrBefore(route, timestampMs), high = low + 1
        guard let a = route[low].elevationM, let b = route[high].elevationM else { return route[low].elevationM ?? route[high].elevationM }
        let span = route[high].timestampMs - route[low].timestampMs
        return a + (b - a) * ((timestampMs - route[low].timestampMs) / (span != 0 ? span : 1))
    }

    struct ProfileSample: Equatable {
        let timestampMs: Double
        let fraction: Double
        let elevationM: Double
        let gainM: Double
    }

    struct Stats: Equatable {
        var elapsedS: Double
        var distanceMeters: Double
        var fraction: Double
        var speedMps: Double
        var elevationM: Double?
        var gainM: Double?
        var gapS: Double?
        var ghostFraction: Double?
        var finished: Bool
    }

    /// The live numbers of one run against the ride's route (`createRunStats`).
    struct RunStats {
        let run: FlowlineRun
        /// Elevation profile for the sparkline; nil when the track has no altitude.
        let profile: [ProfileSample]?
        private let route: [ReplayTrackPoint]
        private let distanceAt: (Double) -> Double
        private let startDistance: Double
        private let ridden: Double

        init(route: [ReplayTrackPoint], run: FlowlineRun, distanceAt: @escaping (Double) -> Double) {
            self.route = route
            self.run = run
            self.distanceAt = distanceAt
            let startDistance = distanceAt(run.startMs)
            let ridden = distanceAt(run.endMs) - startDistance
            self.startDistance = startDistance
            self.ridden = ridden

            let inside = route.filter { $0.timestampMs >= run.startMs && $0.timestampMs <= run.endMs }
            let withElevation = inside.filter { $0.elevationM?.isFinite == true }
            if inside.count >= 2 && Double(withElevation.count) >= Double(inside.count) * 0.8 {
                let samples = [run.startMs] + withElevation.map(\.timestampMs) + [run.endMs]
                let elevations = samples.map { ReplayFlowlineRuns.elevationAt(route, $0) ?? 0 }
                let gains = ReplayFlowlineRuns.elevationGain(elevations)
                let metres = Self.metresAlong(run: run, distanceAt: distanceAt, startDistance: startDistance, ridden: ridden)
                profile = samples.enumerated().map { index, timestamp in
                    ProfileSample(timestampMs: timestamp, fraction: metres(timestamp) / run.lengthMeters,
                                  elevationM: elevations[index], gainM: gains[index])
                }
            } else {
                profile = nil
            }
        }

        /// Metres along the segment: the route's own distance scaled so the finish is exactly its length.
        private static func metresAlong(run: FlowlineRun, distanceAt: @escaping (Double) -> Double, startDistance: Double, ridden: Double) -> (Double) -> Double {
            let totalMs = run.endMs - run.startMs
            return { timestampMs in
                let t = ReplayMath.clamp(timestampMs, run.startMs, run.endMs)
                return ridden > 0
                    ? ReplayMath.clamp((distanceAt(t) - startDistance) / ridden * run.lengthMeters, 0, run.lengthMeters)
                    : run.lengthMeters * ((t - run.startMs) / (totalMs != 0 ? totalMs : 1))
            }
        }

        private func gainAt(_ timestampMs: Double) -> Double? {
            guard let profile else { return nil }
            var gain = 0.0
            for sample in profile {
                if sample.timestampMs > timestampMs { break }
                gain = sample.gainM
            }
            return gain
        }

        func statsAt(_ timestampMs: Double) -> Stats {
            let metresAlong = Self.metresAlong(run: run, distanceAt: distanceAt, startDistance: startDistance, ridden: ridden)
            let t = ReplayMath.clamp(timestampMs, run.startMs, run.endMs)
            let finished = timestampMs >= run.endMs
            let elapsedS = finished ? run.elapsedS : (t - run.startMs) / 1000
            let distanceMeters = finished ? run.lengthMeters : metresAlong(t)
            let fraction = run.lengthMeters > 0 ? distanceMeters / run.lengthMeters : 0
            let from = max(run.startMs, t - ReplayFlowlineRuns.speedWindowMs)
            let to = min(run.endMs, t + ReplayFlowlineRuns.speedWindowMs)
            let speedScale = ridden > 0 ? run.lengthMeters / ridden : 1
            let speedMps = finished || to - from < 1_000
                ? run.averageSpeedMps
                : max(0, (distanceAt(to) - distanceAt(from)) * speedScale / ((to - from) / 1000))
            let best = run.previousBestS
            return Stats(
                elapsedS: elapsedS,
                distanceMeters: distanceMeters,
                fraction: fraction,
                speedMps: speedMps,
                elevationM: profile == nil ? nil : ReplayFlowlineRuns.elevationAt(route, t),
                gainM: gainAt(t),
                // Linear pace model: where the best run would have been at this share of the segment.
                gapS: best.map { finished ? run.elapsedS - $0 : elapsedS - $0 * fraction },
                ghostFraction: best.map { ReplayMath.clamp(elapsedS / $0) },
                finished: finished
            )
        }
    }

    // MARK: Wording

    /// "−0:06" (ahead of the best) or "+0:04" (behind); "±0:00" when level.
    static func formatGap(_ seconds: Double) -> String {
        let value = Int((seconds + 0.5).rounded(.down)) // like JS Math.round: halves round up
        let sign = value < 0 ? "−" : value > 0 ? "+" : "±"
        let total = abs(value)
        return "\(sign)\(total / 60):\(String(format: "%02d", total % 60))"
    }

    enum VerdictKind: String, Equatable { case first, best, slower }

    /// The result line under the time: "New best −0:08", "+0:05 vs best" or "First run".
    static func verdict(elapsedS: Double, previousBestS: Double?) -> (kind: VerdictKind, gap: Double?) {
        guard let best = previousBestS else { return (.first, nil) }
        let gap = elapsedS - best
        let rounded = (gap + 0.5).rounded(.down)
        return (rounded < 0 ? .best : .slower, gap)
    }

    static func verdictLabel(elapsedS: Double, previousBestS: Double?) -> String {
        let verdict = verdict(elapsedS: elapsedS, previousBestS: previousBestS)
        switch verdict.kind {
        case .first: return String(localized: "replay.run.firstRun")
        case .best: return String(localized: "replay.run.newBest \(formatGap(verdict.gap ?? 0))")
        case .slower: return String(localized: "replay.run.vsBest \(formatGap(verdict.gap ?? 0))")
        }
    }

    /// Normalised sparkline points (x 0..1 along the run, y 0..1 from the bottom), with at least a
    /// 10 m range so a flat run stays flat.
    static func profilePoints(_ profile: [ProfileSample]) -> [(x: Double, y: Double)] {
        guard let min = profile.map(\.elevationM).min(), let max = profile.map(\.elevationM).max() else { return [] }
        let range = Swift.max(10, max - min)
        let base = min - (range - (max - min)) / 2
        return profile.map { ($0.fraction, ($0.elevationM - base) / range) }
    }
}
