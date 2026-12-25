import Foundation
import simd

/// Where rider and camera are at a clip time. Pure: the same time always gives the same frame, so
/// the live view and an exported video cannot drift apart.
///
/// The ride is a list of shots. Within a shot the rider flies between moments and slows down at
/// them; the camera's height follows the speed. The last shot rises until the whole ride is in view.
struct LightRideTimeline {
    enum Mode: String, CaseIterable {
        /// The whole ride in at most a minute.
        case full
        /// Only the best moments, joined by short dips into the dark.
        case highlights
    }

    static let maximumDuration = 60.0
    static let maximumHighlights = 4
    /// The clip opens with light already burning; a black first frame gets scrolled past.
    static let headStart: Float = 150
    /// Speed at which the camera stays low, in metres per second.
    static let cruise: Float = 220
    static let lowHeight: Float = 62
    private static let opening = 2.0
    /// From the end of the ride to the end of the clip.
    private static let outro = 5.0
    private static let riseLead = 1.0
    private static let riseSeconds = 3.6
    private static let rate = 60.0
    private static let dip = 0.3
    /// Tangent of half the vertical field of view.
    private static let slope = tan(Float(62) * .pi / 360)
    /// How far the final view leans from straight down. Little, so the ride keeps its shape.
    private static let finalTilt = Float(18) * .pi / 180

    struct Frame {
        var ridden: Float
        var rider: SIMD2<Float>
        var eye: SIMD3<Float>
        var target: SIMD3<Float>
        /// 0 while riding, 1 when the whole ride is in view.
        var rise: Float
        /// How much wider the wave is than at cruise speed.
        var pace: Float
        /// 1 is the full picture, 0 is dark (between two shots).
        var fade: Float
        /// Tangent of half the vertical field of view.
        var slope: Float
    }

    /// A stretch of constant-ish movement: from one speed to another, faster (or slower) between.
    struct Piece: Equatable {
        var from: Float
        var to: Float
        var startSpeed: Float
        var endSpeed: Float
        var seconds: Double
    }

    fileprivate struct Sample {
        var ridden: Float
        var position: SIMD2<Float>
        var forward: SIMD2<Float>
        var height: Float
        var pace: Float
        /// 1 close behind the rider at a start gate.
        var close: Float
        /// Where the camera looks aside to, relative to the rider, already weighted.
        var aside: SIMD2<Float>
    }

    struct Shot {
        var start: Double
        var seconds: Double
        var pieces: [Piece]
        fileprivate var samples: [Sample] = []
    }

    let route: LightRideRoute
    let mode: Mode
    let moments: [LightRideMoment]
    /// Indices of the moments with their own slow scene, in riding order.
    let staged: [Int]
    /// Clip time at which each moment happens; nil when the clip never rides past it.
    let times: [Double?]
    let shots: [Shot]
    let duration: Double
    let rideEnd: Double
    var riseStart: Double { rideEnd - Self.riseLead }
    /// When the ride's name appears over the final view.
    var titleStart: Double { rideEnd + 2 }

    /// The whole ride from above. North is up, so its shape is the one people know from maps.
    private let overview: (extent: SIMD2<Float>, center: SIMD2<Float>)
    /// How far the rider's heading turns to the left on the way to north, the short way round.
    private let turnToNorth: Float

    init(route: LightRideRoute, moments: [LightRideMoment] = [], mode: Mode = .full) {
        self.route = route
        self.mode = mode
        let moments = moments.filter { $0.meters >= 0 && $0.meters <= route.length }.sorted { $0.meters < $1.meters }
        self.moments = moments
        let (staged, plans) = mode == .full ? Self.fullPlan(route, moments) : Self.highlightPlan(route, moments)
        self.staged = staged.sorted()

        var shots: [Shot] = [], start = 0.0
        for pieces in plans where !pieces.isEmpty {
            let seconds = pieces.reduce(0) { $0 + $1.seconds }
            shots.append(Shot(start: start, seconds: seconds, pieces: pieces))
            start += seconds
        }
        for index in shots.indices {
            shots[index].samples = Self.samples(shots[index], route: route, moments: staged.map { moments[$0] })
        }
        self.shots = shots
        rideEnd = start
        duration = start + Self.outro
        times = moments.map { moment in
            for shot in shots {
                guard let index = shot.samples.firstIndex(where: { $0.ridden >= moment.meters - 0.5 }), shot.samples[0].ridden <= moment.meters else { continue }
                return shot.start + Double(index) / Self.rate
            }
            return nil
        }
        var low = route.line[0], high = low
        for place in route.line {
            low = simd_min(low, place)
            high = simd_max(high, place)
        }
        overview = (high - low, (low + high) / 2)
        // Decided once, or a ride that ends towards the south could change its mind halfway.
        turnToNorth = remainder(.pi / 2 - Self.angle(shots[shots.count - 1].samples.last!.forward), 2 * .pi)
    }

    private static func angle(_ direction: SIMD2<Float>) -> Float { atan2(direction.y, direction.x) }

    static func smootherstep(_ t: Double) -> Double {
        let x = min(1, max(0, t))
        return x * x * x * (x * (x * 6 - 15) + 10)
    }

    // MARK: Plan

    /// The slow pieces of a moment. `from` cuts off what the clip has already passed.
    private static func scene(_ moment: LightRideMoment, from: Float, end: Float) -> [Piece] {
        let m = moment.meters
        var steps: [(from: Float, to: Float, start: Float, end: Float, seconds: Double?)]
        switch moment.kind {
        case .find:
            steps = [(m - 240, m - 70, cruise, 85, nil), (m - 70, m + 40, 85, 85, nil), (m + 40, m + 190, 85, cruise, nil)]
        case .city:
            steps = [(m - 260, m + 260, cruise, cruise, nil)]
        case .highlight:
            // Dive to the gate, stand still, shoot through.
            let length = moment.sceneLength, launch = min(200, length * 0.6), top = max(cruise, launch * 2 / 0.95)
            steps = [(m - 420, m - 60, 330, 90, nil), (m - 60, m - 3, 90, 6, nil), (m - 3, m + launch, 6, top, nil)]
            let rest = length - launch
            if rest > 20 { steps.append((m + launch, m + length, top, max(cruise, top * 0.7), Double(min(2.4, max(0.5, rest / 600))))) }
        }
        return steps.compactMap { step in
            let from = max(step.from, from), to = min(step.to, end)
            guard to - from > 1 else { return nil }
            let steady = Double(2 * (to - from) / (step.start + step.end))
            return Piece(from: from, to: to, startSpeed: step.start, endSpeed: step.end, seconds: min(step.seconds ?? steady, steady))
        }
    }

    /// The ridden metres a scene covers.
    private static func window(_ moment: LightRideMoment) -> ClosedRange<Float> {
        switch moment.kind {
        case .find: (moment.meters - 240)...(moment.meters + 190)
        case .city: (moment.meters - 260)...(moment.meters + 260)
        case .highlight: (moment.meters - 420)...(moment.meters + max(moment.sceneLength, 60))
        }
    }

    private static func stage(_ route: LightRideRoute, _ moments: [LightRideMoment], limit: Int, seconds: Double, mixed: Bool = false) -> [Int] {
        var staged: [Int] = [], left = seconds
        for index in LightRideMoment.ranked(moments, mixed: mixed) where staged.count < limit {
            // Built-up places only fill up a ride with few moments of its own.
            if moments[index].kind == .city, staged.count >= 3 { continue }
            let window = window(moments[index])
            guard !staged.contains(where: { Self.window(moments[$0]).overlaps(window) }) else { continue }
            let stretch = route.stretch(at: moments[index].meters)
            let end = Float(stretch.upperBound - 1) * LightRideRoute.spacing
            guard moments[index].meters + (moments[index].isHighlight ? moments[index].sceneLength : 0) <= end + 5 else { continue }
            let cost = scene(moments[index], from: Float(stretch.lowerBound) * LightRideRoute.spacing, end: end).reduce(0) { $0 + $1.seconds }
            guard cost <= left else { continue }
            left -= cost
            staged.append(index)
        }
        return staged.sorted()
    }

    /// Pieces from `from` to `to`: scenes at the moments, `nil` seconds (negative) where a flight still needs its time.
    private static func pieces(from: Float, to: Float, moments: [LightRideMoment], opening: Double) -> [Piece] {
        var pieces: [Piece] = [], cursor = from, speed = cruise
        if opening > 0 {
            let end = min(to, moments.first.map { min(window($0).lowerBound, cursor + cruise * Float(opening)) } ?? cursor + cruise * Float(opening))
            if end - cursor > 1 {
                pieces.append(Piece(from: cursor, to: end, startSpeed: cruise, endSpeed: cruise, seconds: Double((end - cursor) / cruise)))
                cursor = end
            }
        }
        for moment in moments {
            let scene = scene(moment, from: cursor, end: to)
            guard let first = scene.first else { continue }
            if first.from - cursor > 1 {
                pieces.append(Piece(from: cursor, to: first.from, startSpeed: speed, endSpeed: first.startSpeed, seconds: -1))
            }
            pieces += scene
            cursor = scene[scene.count - 1].to
            speed = scene[scene.count - 1].endSpeed
        }
        if to - cursor > 1 { pieces.append(Piece(from: cursor, to: to, startSpeed: speed, endSpeed: cruise, seconds: -1)) }
        return pieces
    }

    /// Shares the time that is left between the flights: long ones get more, but fly faster.
    private static func fly(_ plans: [[Piece]], seconds: Double) -> [[Piece]] {
        let flights = plans.joined().filter { $0.seconds < 0 }
        let weights = flights.reduce(0.0) { $0 + pow(Double($1.to - $1.from), 0.6) }
        return plans.map { $0.map { piece in
            guard piece.seconds < 0 else { return piece }
            var piece = piece
            let meters = Double(piece.to - piece.from)
            let steady = 2 * meters / Double(piece.startSpeed + piece.endSpeed)
            piece.seconds = min(steady, meters / 340 + 1, seconds * pow(meters, 0.6) / weights)
            return piece
        } }
    }

    private static func fullPlan(_ route: LightRideRoute, _ moments: [LightRideMoment]) -> ([Int], [[Piece]]) {
        let minimumFlight = min(20, Double(route.length) / 700)
        let staged = stage(route, moments, limit: 9, seconds: maximumDuration - outro - opening - minimumFlight)
        let plans = route.stretches.enumerated().map { index, stretch in
            let from = Float(stretch.lowerBound) * LightRideRoute.spacing, to = Float(stretch.upperBound - 1) * LightRideRoute.spacing
            return pieces(from: from + (index == 0 ? min(headStart, (to - from) / 4) : 0), to: to,
                          moments: staged.map { moments[$0] }.filter { $0.meters >= from && $0.meters <= to }, opening: index == 0 ? opening : 0)
        }
        let used = plans.joined().filter { $0.seconds > 0 }.reduce(0) { $0 + $1.seconds }
        return (staged, fly(plans, seconds: maximumDuration - outro - used))
    }

    private static func highlightPlan(_ route: LightRideRoute, _ moments: [LightRideMoment]) -> ([Int], [[Piece]]) {
        let real = moments.contains { $0.kind != .city }
        let staged = stage(route, moments, limit: real ? maximumHighlights : 2, seconds: 20, mixed: true).filter { !real || moments[$0].kind != .city }
        var spans: [(range: ClosedRange<Float>, moments: [LightRideMoment])] = []
        for index in staged {
            let moment = moments[index], window = window(moment), stretch = route.stretch(at: moment.meters)
            let low = Float(stretch.lowerBound) * LightRideRoute.spacing, high = Float(stretch.upperBound - 1) * LightRideRoute.spacing
            let lead: Float = moment.kind == .city ? 500 : 160
            let range = max(low, window.lowerBound - lead)...min(high, window.upperBound + (moment.kind == .city ? 500 : 60))
            if let last = spans.last, last.range.upperBound > range.lowerBound {
                spans[spans.count - 1] = (last.range.lowerBound...max(range.upperBound, last.range.upperBound), last.moments + [moment])
            } else {
                spans.append((range, [moment]))
            }
        }
        if spans.isEmpty {
            // Nothing to show off: the middle of the longest stretch.
            let stretch = route.stretches.max { $0.count < $1.count }!
            let middle = Float(stretch.lowerBound + stretch.upperBound) / 2 * LightRideRoute.spacing
            let half = min(1_400, Float(stretch.count - 1) / 2 * LightRideRoute.spacing)
            spans = [(max(0, middle - half)...min(route.length, middle + half), [])]
        }
        return (staged, fly(spans.map { pieces(from: $0.range.lowerBound, to: $0.range.upperBound, moments: $0.moments, opening: 0) }, seconds: 14))
    }

    // MARK: Samples

    private static func samples(_ shot: Shot, route: LightRideRoute, moments: [LightRideMoment]) -> [Sample] {
        // Finer than the samples, so a standstill keeps its shape.
        let fine = 4, count = max(2, Int((shot.seconds * rate).rounded(.up)) + 1), step = 1 / rate / Double(fine)
        var ridden = [Float](repeating: shot.pieces[shot.pieces.count - 1].to, count: count), speeds = [Float](repeating: 0, count: count)
        var tick = 0, start = 0.0
        for piece in shot.pieces {
            let steps = max(8, Int(piece.seconds / step)), meters = piece.to - piece.from
            let ramp = min(0.5, 1.5 / piece.seconds)
            let steady = (piece.startSpeed + piece.endSpeed) / 2
            let extra = (meters / Float(piece.seconds) - steady) / Float(1 - ramp)
            func speed(_ x: Double) -> Float {
                let inside = smootherstep(min(x, 1 - x) / ramp)
                return max(3, piece.startSpeed + (piece.endSpeed - piece.startSpeed) * Float(x) + extra * Float(inside))
            }
            var done = [Float](repeating: 0, count: steps + 1)
            for index in 1...steps {
                done[index] = done[index - 1] + (speed(Double(index - 1) / Double(steps)) + speed(Double(index) / Double(steps))) / 2
            }
            let scale = meters / done[steps]
            while tick < count, Double(tick) / rate <= start + piece.seconds {
                let exact = max(0, (Double(tick) / rate - start) / piece.seconds) * Double(steps), index = min(steps - 1, Int(exact))
                ridden[tick] = piece.from + (done[index] + (done[index + 1] - done[index]) * Float(exact - Double(index))) * scale
                speeds[tick] = speed(min(1, exact / Double(steps)))
                tick += 1
            }
            start += piece.seconds
        }
        for index in tick..<max(tick, count) { speeds[index] = speeds[max(0, tick - 1)] }

        let stretch = route.stretch(at: shot.pieces[0].from)
        var positions: [SIMD2<Float>] = [], forwards: [SIMD2<Float>] = [], close: [SIMD2<Float>] = [], asides: [SIMD2<Float>] = []
        for index in 0..<count {
            let meters = ridden[index], reach = max(1, speeds[index] / 260)
            positions.append(LightRideRoute.position(on: route.line, at: meters, within: stretch))
            let behind = LightRideRoute.position(on: route.cameraLine, at: meters - 125 * reach, within: stretch)
            let ahead = LightRideRoute.position(on: route.cameraLine, at: meters + 150 * reach, within: stretch)
            forwards.append(simd_normalize(ahead - behind + SIMD2(0.001, 0)))
            var gate: Float = 0, aside = SIMD2<Float>.zero
            for moment in moments {
                let along = meters - moment.meters
                if moment.isHighlight {
                    if along > -190, along < 260 { gate = 1 }
                } else if moment.isFind, along > -230, along < 90 {
                    aside = (moment.place - positions[index]) * 0.5
                    let length = simd_length(aside)
                    if length > 70 { aside *= 70 / length }
                }
            }
            close.append(SIMD2(gate, 0))
            asides.append(aside)
        }
        positions = smooth(positions, seconds: 0.30)
        forwards = smooth(forwards, seconds: 0.42)
        close = smooth(close, seconds: 0.32)
        asides = smooth(asides, seconds: 0.45)
        let heights = smooth(speeds.map { SIMD2(log(lowHeight * min(38, max(1, $0 / cruise))), max(1, $0 / cruise)) }, seconds: 0.5)
        let lag = Int(0.10 * rate)
        return (0..<count).map { index in
            let camera = max(0, index - lag)
            return Sample(ridden: ridden[index], position: positions[camera], forward: simd_normalize(forwards[index] + SIMD2(1e-5, 0)),
                          height: exp(heights[index].x), pace: heights[index].y, close: close[index].x, aside: asides[index])
        }
    }

    /// Gaussian over time; the ends hold their first and last value.
    private static func smooth(_ values: [SIMD2<Float>], seconds: Double) -> [SIMD2<Float>] {
        let sigma = seconds * rate, reach = Int(sigma * 2.5)
        let weights = (-reach...reach).map { Float(exp(-Double($0 * $0) / (2 * sigma * sigma))) }
        let total = weights.reduce(0, +)
        return values.indices.map { index in
            var sum = SIMD2<Float>.zero
            for offset in -reach...reach { sum += values[max(0, min(values.count - 1, index + offset))] * weights[offset + reach] }
            return sum / total
        }
    }

    // MARK: Frames

    private func shot(at time: Double) -> Shot { shots.last { $0.start <= time } ?? shots[0] }

    private func sample(at time: Double) -> Sample {
        let shot = shot(at: time)
        let exact = min(Double(shot.samples.count - 1), max(0, (time - shot.start) * Self.rate))
        let index = min(shot.samples.count - 2, Int(exact)), share = Float(exact - Double(index))
        let a = shot.samples[index], b = shot.samples[index + 1]
        return Sample(ridden: a.ridden + (b.ridden - a.ridden) * share, position: a.position + (b.position - a.position) * share,
                      forward: simd_normalize(a.forward + (b.forward - a.forward) * share + SIMD2(1e-6, 0)),
                      height: a.height + (b.height - a.height) * share, pace: a.pace + (b.pace - a.pace) * share,
                      close: a.close + (b.close - a.close) * share, aside: a.aside + (b.aside - a.aside) * share)
    }

    func ridden(at time: Double) -> Float {
        let ridden = sample(at: time).ridden
        guard time > rideEnd else { return ridden }
        // Highlights end somewhere in the ride: the light runs through the rest while the camera rises.
        return ridden + (route.length - ridden) * Float(Self.smootherstep((time - rideEnd) / 2.6))
    }

    /// The rider's heading against the one at the end of the ride, without a jump at a full turn.
    private func headingBeforeTheEnd(at time: Double) -> Float {
        guard time < rideEnd else { return 0 }
        var angle: Float = 0, last = sample(at: rideEnd).forward
        // Before the camera rises, a full turn makes no difference.
        guard time > riseStart else { return Self.angle(sample(at: time).forward) - Self.angle(last) }
        for back in Array(stride(from: rideEnd - 0.05, to: time, by: -0.05)) + [time] {
            let forward = sample(at: back).forward
            angle += remainder(Self.angle(forward) - Self.angle(last), 2 * .pi)
            last = forward
        }
        return angle
    }

    func frame(at time: Double, aspect: Float = 9.0 / 16, reduceMotion: Bool = false) -> Frame {
        var sample = sample(at: time)
        let ridden = ridden(at: time), shot = shot(at: time)
        if time > rideEnd, shot.samples.count > 7 {
            // The rider has arrived; the camera glides on a little instead of stopping dead.
            let last = shot.samples.count - 1, speed = (shot.samples[last].position - shot.samples[last - 6].position) * Float(Self.rate / 6)
            sample.position += speed * 0.8 * Float(1 - exp(-(time - rideEnd) / 0.8))
        }
        let rider = LightRideRoute.position(on: route.line, at: ridden, within: route.stretch(at: ridden))
        let rise = reduceMotion ? 1 : Float(Self.smootherstep((time - riseStart) / Self.riseSeconds))

        let forward = sample.forward, side = SIMD2(-forward.y, forward.x)
        let lift = sample.height / Self.lowHeight, close = sample.close
        let sway = Float(sin(time * 0.55)) * 22 * sqrt(lift) * (1 - close)
        let height = sample.height * (1 + 0.25 * Float(sin(time * 0.4 + 1)) * (1 - close)) * (1 - 0.55 * close)
        let back = 135 * pow(lift, 0.85) * (1 - 0.30 * close)
        let chaseEye = SIMD3(sample.position - forward * back + side * sway - sample.aside * 0.55, height)
        let chaseTarget = SIMD3(sample.position + forward * 95 * pow(lift, 0.8) + sample.aside, 14 + 10 * close)

        // Behind the ride means south of it: that puts north up. Near enough to fill the picture
        // between title and controls, for the corners of the ride's box.
        let tilt = SIMD2(sin(Self.finalTilt), cos(Self.finalTilt)), narrow = Self.slope
        let distance = [Float(-0.5), 0.5].reduce(Float(500)) { most, half in
            let north = overview.extent.y * half, deeper = north * tilt.x
            return max(most, overview.extent.x / 2 / (0.86 * aspect * narrow) - deeper, abs(north) * tilt.y / (0.55 * narrow) - deeper)
        }
        let highBack = distance * tilt.x, highEye = SIMD3(overview.center - SIMD2(0, highBack), distance * tilt.y)
        let highTarget = SIMD3(overview.center, 0)

        // Heights grow evenly to the eye when their logarithm does. Moving across a little later
        // than up keeps the rider in the picture all the way.
        let altitude = exp(log(chaseEye.z) + (log(highEye.z) - log(chaseEye.z)) * rise)
        let across = max(0, (altitude - chaseEye.z) / max(1, highEye.z - chaseEye.z))
        let target = simd_mix(chaseTarget, highTarget, SIMD3(repeating: pow(across, 1.3)))
        // The camera swings around what it looks at. Mixing the two places instead would lead it
        // right over the target on a ride that ends towards the south, and flip the picture.
        let ahead = SIMD2(chaseTarget.x - chaseEye.x, chaseTarget.y - chaseEye.y)
        let aside = remainder(Self.angle(ahead) - Self.angle(sample.forward), 2 * .pi)
        let left = headingBeforeTheEnd(at: time) + aside - turnToNorth
        let angle = .pi / 2 + left * (1 - rise)
        let reach = simd_length(ahead) + (highBack - simd_length(ahead)) * across
        let eye = SIMD3(target.x - cos(angle) * reach, target.y - sin(angle) * reach, altitude)

        var fade = 1.0
        if !reduceMotion {
            if shot.start > 0 { fade = min(fade, Self.smootherstep((time - shot.start) / Self.dip)) }
            if let next = shots.first(where: { $0.start > time }) { fade = min(fade, Self.smootherstep((next.start - time) / Self.dip)) }
        }
        let wide = 1 + 0.16 * min(1, max(0, (sample.pace - 1) / 2)) * (1 - rise)
        return Frame(ridden: ridden, rider: rider, eye: reduceMotion ? highEye : eye, target: reduceMotion ? highTarget : target, rise: rise,
                     pace: min(14, sample.pace) * (1 - rise) + rise, fade: Float(fade), slope: Self.slope * wide)
    }
}
