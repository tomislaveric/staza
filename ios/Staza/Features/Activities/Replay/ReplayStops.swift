import Foundation

/// A place where the rider stayed within a small radius for a while (`replay-stops.js`).
struct ReplayStop: Equatable, Sendable {
    enum Kind: String, Equatable, Sendable { case short, pause, `break` }

    let startMs: Double
    let endMs: Double
    let durationMs: Double
    let coordinate: ReplayCoordinate
    let kind: Kind
}

/// Stops in the route. Presentation only: the replay folds them into a short beat.
enum ReplayStops {
    static let radiusMeters = 40.0
    static let minStopMs = 2.0 * 60_000
    /// From this length a stop gets a visible beat (pause sign); from `breakMs` a coffee cup.
    static let markedStopMs = 5.0 * 60_000
    static let breakMs = 10.0 * 60_000
    /// Seconds of playback before a stop's beat appears and after it fades.
    static let beatLeadSeconds = 0.4
    static let beatTailSeconds = 0.8

    /// Wall-clock seconds a stop takes in the replay, by kind.
    static func seconds(_ kind: ReplayStop.Kind) -> Double {
        switch kind {
        case .short: 0.5
        case .pause: 1.4
        case .break: 2.2
        }
    }

    static func kind(durationMs: Double) -> ReplayStop.Kind {
        durationMs >= breakMs ? .break : durationMs >= markedStopMs ? .pause : .short
    }

    /// Walks the route once: from each point, extends while the next points stay within the radius
    /// of it. A run lasting at least `minMs` is a stop, placed at the run's centroid.
    static func detect(_ route: [ReplayTrackPoint], radiusMeters: Double = radiusMeters, minMs: Double = minStopMs) -> [ReplayStop] {
        var stops: [ReplayStop] = []
        var i = 0
        while i < route.count - 1 {
            var end = i
            while end + 1 < route.count && ReplayMath.distanceMeters(route[i].coordinate, route[end + 1].coordinate) <= radiusMeters { end += 1 }
            let durationMs = route[end].timestampMs - route[i].timestampMs
            if durationMs >= minMs {
                var latitude = 0.0, longitude = 0.0
                for k in i...end { latitude += route[k].latitude; longitude += route[k].longitude }
                let count = Double(end - i + 1)
                stops.append(ReplayStop(startMs: route[i].timestampMs, endMs: route[end].timestampMs, durationMs: durationMs,
                                        coordinate: ReplayCoordinate(latitude: latitude / count, longitude: longitude / count),
                                        kind: kind(durationMs: durationMs)))
                i = end
            } else {
                i += 1
            }
        }
        return stops
    }

    /// The stop the activity is in at `timestampMs`.
    static func stop(_ stops: [ReplayStop], at timestampMs: Double) -> ReplayStop? {
        stops.first { timestampMs >= $0.startMs && timestampMs <= $0.endMs }
    }

    /// The riding time around a moment: from the end of the previous stop to the start of the next.
    static func ridingRange(_ stops: [ReplayStop], at timestampMs: Double) -> ClosedRange<Double> {
        let from = stops.last { $0.endMs <= timestampMs }?.endMs ?? -.infinity
        let to = stops.first { $0.startMs >= timestampMs }?.startMs ?? .infinity
        return from...max(from, to)
    }

    /// "38 min", or "1 h 05 min" for long breaks.
    static func durationLabel(_ durationMs: Double) -> String {
        let minutes = Int((durationMs / 60_000).rounded())
        if minutes < 60 { return "\(minutes) min" }
        return "\(minutes / 60) h \(String(format: "%02d", minutes % 60)) min"
    }

    struct Beat: Equatable {
        let stop: ReplayStop
        /// 0..1 through the stop's real duration, like a clock hand.
        let fill: Double
        let presence: Double
    }

    /// The beat of a marked stop at the current playback position (`replay-stop-overlay.js` `activeStopBeat`).
    static func activeBeat(_ stops: [ReplayStop], timestampMs: Double, secondsFrom: (Double) -> Double) -> Beat? {
        for stop in stops where stop.kind != .short {
            let fromStart = secondsFrom(stop.startMs)
            let fromEnd = secondsFrom(stop.endMs)
            if fromStart < -beatLeadSeconds || fromEnd > beatTailSeconds { continue }
            return Beat(
                stop: stop,
                fill: ReplayMath.clamp((timestampMs - stop.startMs) / max(1, stop.endMs - stop.startMs)),
                presence: ReplayMath.smoothstep(-beatLeadSeconds, 0, fromStart)
                    * (1 - ReplayMath.smoothstep(beatTailSeconds * 0.4, beatTailSeconds, fromEnd))
            )
        }
        return nil
    }
}
