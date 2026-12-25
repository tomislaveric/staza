import Foundation
import simd

/// The part of a ride the light runs through, in metres around its own origin (x east, y north).
/// Start and finish are cut off, so a shared picture does not show where someone lives.
struct LightRideRoute {
    struct Coordinate: Equatable {
        var latitude: Double
        var longitude: Double
    }

    /// Nothing within this distance of the ride's start or finish is drawn as route.
    static let privacyMeters = 500.0
    static let maximumMeters = 2_800.0
    static let minimumMeters = 400.0
    static let spacing: Float = 5

    let origin: Coordinate
    /// Points every `spacing` metres.
    let line: [SIMD2<Float>]
    /// The same line with corners rounded off, for the camera.
    let cameraLine: [SIMD2<Float>]

    var length: Float { Float(line.count - 1) * Self.spacing }

    /// `highlights` are places worth passing (finds, Flowlines): the stretch with most of them wins.
    init?(coordinates: [Coordinate], highlights: [Coordinate] = []) {
        let valid = coordinates.filter { abs($0.latitude) < 85 && abs($0.longitude) <= 180 }
        guard let first = valid.first, let last = valid.last else { return nil }
        let origin = valid[valid.count / 2]
        let start = Self.project(first, origin), finish = Self.project(last, origin)
        let radius = Float(Self.privacyMeters)

        // Stretches that stay outside both private circles; a gap in the recording also ends one.
        var stretches: [[SIMD2<Float>]] = [[]]
        for coordinate in valid {
            let point = Self.project(coordinate, origin)
            let hidden = simd_distance(point, start) < radius || simd_distance(point, finish) < radius
            if hidden || (stretches[stretches.count - 1].last.map { simd_distance($0, point) > 400 } ?? false) {
                if !stretches[stretches.count - 1].isEmpty { stretches.append([]) }
            }
            if !hidden { stretches[stretches.count - 1].append(point) }
        }
        let lines = stretches.map { Self.resample($0) }.filter { Float($0.count - 1) * Self.spacing >= Float(Self.minimumMeters) }
        let places = highlights.map { Self.project($0, origin) }

        var best: (score: Double, line: [SIMD2<Float>])?
        let window = Int(Float(Self.maximumMeters) / Self.spacing)
        for line in lines {
            let passes = places.compactMap { place -> Int? in
                guard let index = line.indices.min(by: { simd_distance_squared(line[$0], place) < simd_distance_squared(line[$1], place) }),
                      simd_distance(line[index], place) < 150 else { return nil }
                return index
            }
            for from in stride(from: 0, through: max(0, line.count - 1 - window), by: 40) {
                let to = min(line.count - 1, from + window)
                let middle = Double(from + to) / 2 / Double(line.count)
                let score = Double(passes.filter { $0 > from + window / 10 && $0 < to }.count)
                    + Double(to - from) / Double(window) * 0.5 - abs(middle - 0.5) * 0.1
                if score > best?.score ?? -.infinity { best = (score, Array(line[from...to])) }
            }
        }
        guard let best else { return nil }
        self.origin = origin
        line = Self.smooth(best.line, radius: 4)
        cameraLine = Self.smooth(Self.smooth(best.line, radius: 24), radius: 24)
    }

    static func project(_ coordinate: Coordinate, _ origin: Coordinate) -> SIMD2<Float> {
        let metersPerDegree = 6_371_008.8 * Double.pi / 180
        return SIMD2(Float((coordinate.longitude - origin.longitude) * metersPerDegree * cos(origin.latitude * .pi / 180)),
                     Float((coordinate.latitude - origin.latitude) * metersPerDegree))
    }

    func project(_ coordinate: Coordinate) -> SIMD2<Float> { Self.project(coordinate, origin) }

    /// Position on a line at a distance; runs straight on past both ends.
    static func position(on line: [SIMD2<Float>], at meters: Float) -> SIMD2<Float> {
        let exact = meters / spacing
        let index = max(0, min(line.count - 2, Int(exact.rounded(.down))))
        return line[index] + (line[index + 1] - line[index]) * (exact - Float(index))
    }

    private static func resample(_ points: [SIMD2<Float>]) -> [SIMD2<Float>] {
        guard var previous = points.first else { return [] }
        var result = [previous], carried: Float = 0
        for point in points.dropFirst() {
            var gap = simd_distance(previous, point)
            while carried + gap >= spacing {
                previous += (point - previous) * ((spacing - carried) / gap)
                result.append(previous)
                carried = 0
                gap = simd_distance(previous, point)
            }
            carried += gap
            previous = point
        }
        return result
    }

    private static func smooth(_ line: [SIMD2<Float>], radius: Int) -> [SIMD2<Float>] {
        line.indices.map { index in
            // A window that shrinks at the ends keeps the first and last point in place.
            let reach = min(radius, index, line.count - 1 - index)
            var sum = SIMD2<Float>.zero
            for offset in -reach...reach { sum += line[index + offset] }
            return sum / Float(2 * reach + 1)
        }
    }
}

/// When the light arrives at each place: the ridden distance at which the wave from the route gets
/// there, and how far the place is from the route. Sampled by the shaders as a texture.
struct LightField {
    static let cell: Float = 20
    /// The wave spreads sideways a little slower than the rider moves.
    static let spread: Float = 0.8
    static let margin: Float = 900

    let minimum: SIMD2<Float>
    let size: SIMD2<Float>
    let width: Int
    let height: Int
    /// (arrival, distance) in kilometres, row by row.
    let values: [SIMD2<Float>]

    init(line: [SIMD2<Float>]) {
        var low = line[0], high = line[0]
        for point in line {
            low = simd_min(low, point)
            high = simd_max(high, point)
        }
        minimum = low - Self.margin
        width = Int(((high.x - low.x + 2 * Self.margin) / Self.cell).rounded(.up)) + 1
        height = Int(((high.y - low.y + 2 * Self.margin) / Self.cell).rounded(.up)) + 1
        size = SIMD2(Float(width), Float(height)) * Self.cell
        let samples = stride(from: 0, to: line.count, by: 3).map { (line[$0], Float($0) * LightRideRoute.spacing) }
        var values = [SIMD2<Float>](repeating: .zero, count: width * height)
        for row in 0..<height {
            for column in 0..<width {
                let place = minimum + (SIMD2(Float(column), Float(row)) + 0.5) * Self.cell
                var arrival = Float.infinity, nearest = Float.infinity
                for (point, meters) in samples {
                    let distance = simd_distance(point, place)
                    arrival = min(arrival, meters + distance * Self.spread)
                    nearest = min(nearest, distance)
                }
                values[row * width + column] = SIMD2(arrival, nearest) / 1000
            }
        }
        self.values = values
    }

    func distance(at place: SIMD2<Float>) -> Float {
        let cell = (place - minimum) / Self.cell
        guard cell.x >= 0, cell.y >= 0, Int(cell.x) < width, Int(cell.y) < height else { return .infinity }
        return values[Int(cell.y) * width + Int(cell.x)].y * 1000
    }
}
