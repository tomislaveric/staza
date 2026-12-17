import Foundation

/// Small shared helpers for the replay ports (`public/replay-*.js`). Pure functions only.
enum ReplayMath {
    static func clamp(_ value: Double, _ low: Double = 0, _ high: Double = 1) -> Double {
        min(high, max(low, value))
    }

    static func smoothstep(_ edge0: Double, _ edge1: Double, _ x: Double) -> Double {
        let t = clamp((x - edge0) / (edge1 - edge0))
        return t * t * (3 - 2 * t)
    }

    static func easeOut(_ t: Double) -> Double { 1 - pow(1 - clamp(t), 3) }

    /// Great-circle distance in metres (haversine).
    static func distanceMeters(_ a: ReplayCoordinate, _ b: ReplayCoordinate) -> Double {
        let radians = Double.pi / 180
        let dLat = (b.latitude - a.latitude) * radians, dLon = (b.longitude - a.longitude) * radians
        let h = pow(sin(dLat / 2), 2) + cos(a.latitude * radians) * cos(b.latitude * radians) * pow(sin(dLon / 2), 2)
        return 2 * 6_371_000 * asin(min(1, sqrt(h)))
    }
}

extension ReplayTrackPoint {
    var coordinate: ReplayCoordinate { ReplayCoordinate(latitude: latitude, longitude: longitude) }
}

/// Position lookups on a route sorted by time (`replay.js` `interpolatePosition`,
/// `replay-trail.js`). Every lookup is a binary search: they run many times per frame.
enum ReplayRoute {
    /// Index of the last point at or before `timestampMs` (-1 before the start).
    static func indexAtOrBefore(_ route: [ReplayTrackPoint], _ timestampMs: Double) -> Int {
        var low = 0, high = route.count - 1
        if high < 0 || timestampMs < route[0].timestampMs { return -1 }
        if timestampMs >= route[high].timestampMs { return high }
        while high - low > 1 {
            let mid = (low + high) >> 1
            if route[mid].timestampMs <= timestampMs { low = mid } else { high = mid }
        }
        return low
    }

    /// Linear position at a moment, held at the ends.
    static func position(_ route: [ReplayTrackPoint], _ timestampMs: Double) -> ReplayCoordinate {
        guard let first = route.first, let last = route.last else { return ReplayCoordinate(latitude: 0, longitude: 0) }
        if timestampMs <= first.timestampMs { return first.coordinate }
        if timestampMs >= last.timestampMs { return last.coordinate }
        let i = indexAtOrBefore(route, timestampMs)
        let a = route[i], b = route[min(i + 1, route.count - 1)]
        let span = b.timestampMs - a.timestampMs
        let t = span != 0 ? (timestampMs - a.timestampMs) / span : 0
        return ReplayCoordinate(latitude: a.latitude + (b.latitude - a.latitude) * t,
                                longitude: a.longitude + (b.longitude - a.longitude) * t)
    }

    /// The rider, averaged over ±`windowMs` with triangular weights (1-2-3-2-1), so GPS points one
    /// second apart don't give the dot a jerk at every point when playback is slow.
    static func smoothedRider(_ route: [ReplayTrackPoint], _ timestampMs: Double, windowMs: Double = 2_000) -> ReplayCoordinate? {
        guard let first = route.first, let last = route.last else { return nil }
        let offsets: [Double] = [-1, -0.5, 0, 0.5, 1]
        let weights: [Double] = [1, 2, 3, 2, 1]
        var longitude = 0.0, latitude = 0.0, total = 0.0
        for (index, offset) in offsets.enumerated() {
            let t = max(first.timestampMs, min(last.timestampMs, timestampMs + offset * windowMs))
            let point = position(route, t)
            longitude += point.longitude * weights[index]
            latitude += point.latitude * weights[index]
            total += weights[index]
        }
        return ReplayCoordinate(latitude: latitude / total, longitude: longitude / total)
    }
}

/// The travelled trail, cheap to update (`replay-trail.js` `createTrail`): a long body that is
/// re-sent only every `chunkPoints` points (or after a jump back), and a short tail to the rider.
struct ReplayTrail {
    struct Update: Equatable {
        /// Set only when the body changed.
        var body: [ReplayCoordinate]?
        var tail: [ReplayCoordinate]
    }

    private let route: [ReplayTrackPoint]
    private let chunkPoints: Int
    private var bodyEnd = 0
    private var bodySent = false

    init(route: [ReplayTrackPoint], chunkPoints: Int = 150) {
        self.route = route
        self.chunkPoints = chunkPoints
    }

    mutating func update(_ timestampMs: Double, head: ReplayCoordinate?) -> Update {
        let index = ReplayRoute.indexAtOrBefore(route, timestampMs)
        var body: [ReplayCoordinate]?
        if index < bodyEnd || index - bodyEnd > chunkPoints || !bodySent {
            bodyEnd = max(0, index)
            body = index < 0 ? [] : route[0...bodyEnd].map(\.coordinate)
            bodySent = true
        }
        var tail = index < 0 ? [] : route[bodyEnd...index].map(\.coordinate)
        if let head, !tail.isEmpty { tail.append(head) }
        return Update(body: body, tail: tail)
    }

    /// Forces the body to be sent on the next update (after the map's sources were rebuilt).
    mutating func reset() { bodySent = false }
}
