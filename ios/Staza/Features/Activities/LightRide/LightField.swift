import Foundation
import simd

/// When the light arrives at each place: the ridden distance at which the wave from the route gets
/// there, and how far the place is from the route. Sampled by the shaders as a texture.
///
/// A ride can come by twice. Each place keeps the first pass and the closest later one, so the far
/// side of a loop does not light up kilometres early.
struct LightField {
    /// Metres ridden while the wave runs one metre. Below 1 it is faster than the rider, so the road
    /// ahead already glows, at most a fifth of `margin`.
    static let spread: Float = 0.8
    static let margin: Float = 900
    private static let maximumCells: Float = 1_400
    private static let step = 12
    private static let unset = UInt16.max

    let cell: Float
    let minimum: SIMD2<Float>
    let size: SIMD2<Float>
    let width: Int
    let height: Int
    /// Metres that a stored value of 65 535 stands for.
    let arrivalScale: Float
    let distanceScale: Float
    /// First pass (arrival, distance), closest later pass (arrival, distance), row by row.
    let values: [SIMD4<UInt16>]

    init(route: LightRideRoute) {
        let line = route.line
        var low = line[0], high = line[0]
        for point in line {
            low = simd_min(low, point)
            high = simd_max(high, point)
        }
        let extent = high - low + 2 * Self.margin
        let cell = max(20, max(extent.x, extent.y) / Self.maximumCells)
        let minimum = low - Self.margin
        let width = Int((extent.x / cell).rounded(.up)) + 1, height = Int((extent.y / cell).rounded(.up)) + 1
        let arrivalScale = route.length + Self.margin * 2
        let distanceScale = Self.margin * 1.2

        var first = [SIMD2<Float>](repeating: SIMD2(repeating: .infinity), count: width * height)
        var later = first, current = first
        var seen = [Int32](repeating: -1, count: width * height)
        first.withUnsafeMutableBufferPointer { first in
            later.withUnsafeMutableBufferPointer { later in
                current.withUnsafeMutableBufferPointer { current in
                    seen.withUnsafeMutableBufferPointer { seen in
                        var piece: Int32 = 0
                        for stretch in route.stretches {
                            for from in stride(from: stretch.lowerBound, to: stretch.upperBound - 1, by: Self.step) {
                                let to = min(from + Self.step, stretch.upperBound - 1)
                                let a = line[from], along = line[to] - a
                                let squared = max(simd_length_squared(along), 0.01)
                                let meters = Float(from) * LightRideRoute.spacing, ridden = Float(to - from) * LightRideRoute.spacing
                                let lower = (simd_min(a, line[to]) - Self.margin - minimum) / cell
                                let upper = (simd_max(a, line[to]) + Self.margin - minimum) / cell
                                for row in max(0, Int(lower.y))...min(height - 1, max(0, Int(upper.y))) {
                                    for column in max(0, Int(lower.x))...min(width - 1, max(0, Int(upper.x))) {
                                        let offset = minimum + SIMD2(Float(column) + 0.5, Float(row) + 0.5) * cell - a
                                        let t = min(1, max(0, simd_dot(offset, along) / squared))
                                        let distance = simd_length(offset - along * t)
                                        guard distance < Self.margin else { continue }
                                        let value = SIMD2(meters + ridden * t + distance * Self.spread, distance)
                                        let index = row * width + column
                                        let isNewPass = seen[index] >= 0 && piece - seen[index] > 1
                                        seen[index] = piece
                                        if isNewPass {
                                            current[index] = value
                                        } else if current[index].x == .infinity {
                                            first[index] = simd_min(first[index], value)
                                            continue
                                        } else {
                                            current[index] = simd_min(current[index], value)
                                        }
                                        // Only worth keeping when it comes clearly closer.
                                        if current[index].y <= later[index].y, current[index].y < first[index].y - 60 { later[index] = current[index] }
                                    }
                                }
                                piece += 1
                            }
                            // The next stretch is always a new pass.
                            piece += 2
                        }
                    }
                }
            }
        }
        func packed(_ value: SIMD2<Float>) -> SIMD2<UInt16> {
            guard value.x.isFinite else { return SIMD2(repeating: Self.unset) }
            return SIMD2(UInt16(min(1, value.x / arrivalScale) * 65_535), UInt16(min(1, value.y / distanceScale) * 65_535))
        }
        values = first.indices.map { index in
            let a = packed(first[index]), b = later[index].x.isFinite ? packed(later[index]) : a
            return SIMD4(lowHalf: a, highHalf: b)
        }
        self.cell = cell
        self.minimum = minimum
        self.width = width
        self.height = height
        self.arrivalScale = arrivalScale
        self.distanceScale = distanceScale
        size = SIMD2(Float(width), Float(height)) * cell
    }

    private func value(at place: SIMD2<Float>) -> SIMD4<UInt16>? {
        let position = (place - minimum) / cell
        guard position.x >= 0, position.y >= 0, position.x < Float(width), position.y < Float(height) else { return nil }
        return values[Int(position.y) * width + Int(position.x)]
    }

    /// How close the route comes to a place, infinite beyond the light's reach.
    func distance(at place: SIMD2<Float>) -> Float {
        guard let value = value(at: place), value.y != Self.unset else { return .infinity }
        return Float(min(value.y, value.w)) / 65_535 * distanceScale
    }

    /// Ridden distance at which the light first gets to a place.
    func arrival(at place: SIMD2<Float>) -> Float {
        guard let value = value(at: place), value.x != Self.unset else { return .infinity }
        return Float(value.x) / 65_535 * arrivalScale
    }
}
