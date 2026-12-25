import Foundation
import simd

/// Where rider and camera are at a clip time. Pure: the same time always gives the same frame, so
/// the live view and an exported video cannot drift apart.
struct LightRideTimeline {
    static let duration = 14.0
    /// The clip opens with light already burning; a black first frame gets scrolled past.
    static let headStart: Float = 150
    static let riseStart = 9.2

    struct Frame {
        var ridden: Float
        var rider: SIMD2<Float>
        var eye: SIMD3<Float>
        var target: SIMD3<Float>
        /// 0 while riding, 1 when the whole stretch is in view.
        var rise: Float
    }

    let route: LightRideRoute

    static func smootherstep(_ t: Double) -> Double {
        let x = min(1, max(0, t))
        return x * x * x * (x * (x * 6 - 15) + 10)
    }

    func ridden(at time: Double) -> Float {
        // Starts moving at once, ends softly.
        let t = min(1, max(0, time / 11.5)), eased = t * (1.25 - 0.25 * t * t * t * t)
        return Self.headStart + (route.length - Self.headStart) * Float(min(1, eased))
    }

    func frame(at time: Double, aspect: Float = 9.0 / 16, reduceMotion: Bool = false) -> Frame {
        let meters = ridden(at: time)
        let rider = LightRideRoute.position(on: route.line, at: meters)
        let rise = reduceMotion ? 1 : Float(Self.smootherstep((time - Self.riseStart) / (Self.duration - 0.8 - Self.riseStart)))

        let behind = LightRideRoute.position(on: route.cameraLine, at: meters - 125)
        let ahead = LightRideRoute.position(on: route.cameraLine, at: meters + 150)
        let forward = simd_normalize(ahead - behind + SIMD2(0.001, 0))
        let sway = Float(sin(time * 0.55)) * 22
        let chaseHeight = 62 + 20 * Float(sin(time * 0.4 + 1))
        let chaseEye = SIMD3(rider - forward * 135 + SIMD2(-forward.y, forward.x) * sway, chaseHeight)
        let chaseTarget = SIMD3(rider + forward * 95, 14)

        // From above, the stretch runs up the picture.
        var low = SIMD2<Float>(repeating: .infinity), high = -low
        let axis = simd_normalize(route.line[route.line.count - 1] - route.line[0] + SIMD2(0.001, 0))
        let across = SIMD2(axis.y, -axis.x)
        for point in route.line {
            let place = SIMD2(simd_dot(point, across), simd_dot(point, axis))
            low = simd_min(low, place)
            high = simd_max(high, place)
        }
        let middle = (low + high) / 2, extent = high - low
        let center = across * middle.x + axis * middle.y
        let distance = max(extent.y * 1.02, extent.x / aspect * 1.05, 500)
        let turn = Float(time - Self.duration) * 0.02
        let away = -axis * cos(turn) + across * sin(turn)
        let highEye = SIMD3(center + away * distance * 0.62, distance * 0.92)
        let highTarget = SIMD3(center - away * distance * 0.03, 0)

        return Frame(ridden: meters, rider: rider, eye: simd_mix(chaseEye, highEye, SIMD3(repeating: rise)),
                     target: simd_mix(chaseTarget, highTarget, SIMD3(repeating: min(1, rise * 1.25))), rise: rise)
    }
}
