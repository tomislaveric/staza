import Foundation

/// A camera state for the replay map: centre, zoom (web/MapLibre zoom levels), bearing and pitch in degrees.
struct ReplayCameraState: Equatable {
    var center: ReplayCoordinate
    var zoom: Double
    var bearing: Double
    var pitch: Double = 0
}

/// Camera maths for the replay (`replay-camera.js` `followCamera`, `mixCamera`, `introOutroBlend`).
enum ReplayCamera {
    struct FollowOptions {
        var centerWindowMs: Double
        var headingWindowMs: Double
        var metresPerPlaySecond: Double
        var pxPerSecond: Double = 110
        var maxZoom: Double = 15.5
        var headingRange: ClosedRange<Double> = -Double.infinity...Double.infinity
    }

    /// Follows the rider: centred on the route averaged around the moment, facing the direction of
    /// travel over a longer window (limited to `headingRange`, the riding between stops), and zoomed
    /// so the rider covers about `pxPerSecond` of screen per playback second. Pitch is left at 0.
    static func follow(_ route: [ReplayTrackPoint], at timestampMs: Double, _ options: FollowOptions) -> ReplayCameraState {
        var longitude = 0.0, latitude = 0.0
        let samples = 9
        for i in 0..<samples {
            let offset = options.centerWindowMs * (2 * Double(i) / Double(samples - 1) - 1)
            let point = ReplayRoute.position(route, timestampMs + offset)
            longitude += point.longitude
            latitude += point.latitude
        }
        longitude /= Double(samples)
        latitude /= Double(samples)

        let from = ReplayRoute.position(route, max(options.headingRange.lowerBound, timestampMs - options.headingWindowMs))
        let to = ReplayRoute.position(route, min(options.headingRange.upperBound, timestampMs + options.headingWindowMs))
        let cosLat = cos(latitude * .pi / 180)
        let east = (to.longitude - from.longitude) * cosLat, north = to.latitude - from.latitude
        let bearing = east == 0 && north == 0 ? 0 : atan2(east, north) * 180 / .pi

        let metresPerPixel = max(0.05, options.metresPerPlaySecond / options.pxPerSecond)
        let zoom = ReplayMath.clamp(log2(156_543.03 * cosLat / metresPerPixel), 10, options.maxZoom)
        return ReplayCameraState(center: ReplayCoordinate(latitude: latitude, longitude: longitude), zoom: zoom, bearing: bearing)
    }

    /// Linear blend of two camera states; bearing turns the short way round.
    static func mix(_ from: ReplayCameraState, _ to: ReplayCameraState, _ t: Double) -> ReplayCameraState {
        func lerp(_ a: Double, _ b: Double) -> Double { a + (b - a) * t }
        let turn = (((to.bearing - from.bearing).truncatingRemainder(dividingBy: 360) + 540).truncatingRemainder(dividingBy: 360)) - 180
        return ReplayCameraState(
            center: ReplayCoordinate(latitude: lerp(from.center.latitude, to.center.latitude),
                                     longitude: lerp(from.center.longitude, to.center.longitude)),
            zoom: lerp(from.zoom, to.zoom),
            bearing: from.bearing + turn * t,
            pitch: lerp(from.pitch, to.pitch)
        )
    }

    /// The bearing as 0..<360. MapLibre ignores a negative camera heading and keeps the old one,
    /// so a rider heading anywhere between west and north would leave the map turned the wrong way.
    static func compassHeading(_ bearing: Double) -> Double {
        let wrapped = bearing.truncatingRemainder(dividingBy: 360)
        return wrapped < 0 ? wrapped + 360 : wrapped
    }

    /// 0 = route overview, 1 = follow camera. Flies in after the start and back out before the end.
    static func introOutroBlend(playSeconds: Double, durationSeconds: Double) -> Double {
        ReplayMath.smoothstep(0.3, 2.2, playSeconds)
            * (1 - ReplayMath.smoothstep(durationSeconds - 2.2, durationSeconds - 0.2, playSeconds))
    }
}
