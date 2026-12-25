import Foundation
import simd

/// What the player has lit so far: every ride with its style, oldest first, and the places visited.
/// Positions are Web Mercator, 0...1 from the north-west corner of the world.
struct LitWorldRides: Sendable {
    struct Ride: Sendable {
        let line: [SIMD2<Double>]
        /// Index into `LightStyle.all`.
        let style: Int
        let low: SIMD2<Double>, high: SIMD2<Double>

        init?(coordinates: [LightRideRoute.Coordinate], style: LightStyle) {
            let line = coordinates.filter { abs($0.latitude) < 85 && abs($0.longitude) <= 180 }.map(LitWorldRides.mercator)
            guard line.count > 1, let index = LightStyle.all.firstIndex(of: style) else { return nil }
            self.line = line
            self.style = index
            low = line.reduce(line[0], simd_min)
            high = line.reduce(line[0], simd_max)
        }
    }

    struct Place: Sendable {
        let position: SIMD2<Double>
        let style: Int
    }

    var rides: [Ride]
    var places: [Place]

    static func mercator(_ coordinate: LightRideRoute.Coordinate) -> SIMD2<Double> { LightRideCity.tileCoordinate(coordinate, zoom: 0) }
}
