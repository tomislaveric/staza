import Foundation
import simd

/// The ride the light runs through, in metres around its own origin (x east, y north).
/// Start and finish are cut off, so a shared picture does not show where someone lives.
struct LightRideRoute {
    struct Coordinate: Equatable {
        var latitude: Double
        var longitude: Double
    }

    /// What is left out around start and finish.
    enum Privacy {
        /// A circle of `privacyMeters` around them.
        case onScreen
        /// For a video that leaves the phone. With the circle above, start and finish at home would put
        /// the home exactly in its middle. This one is centred on a fixed square of the map and large
        /// enough to still hide `privacyMeters` around any place in it. Every ride from the same place
        /// gets the same circle; a random one could be averaged out over several videos.
        case shared
    }

    /// Nothing within this distance of the ride's start or finish is drawn as route.
    static let privacyMeters = 500.0
    /// Side of the map squares for `Privacy.shared`.
    static let privacySquare = 500.0
    static let minimumMeters = 400.0
    static let spacing: Float = 5
    /// A longer hole in the recording ends a stretch (a train, a broken recording).
    private static let maximumGap: Float = 1_500
    private static let maximumStretches = 5

    let origin: Coordinate
    /// Points every `spacing` metres, all stretches one after the other: index × `spacing` is the ridden distance.
    let line: [SIMD2<Float>]
    /// The same line with corners rounded off, for the camera.
    let cameraLine: [SIMD2<Float>]
    /// When the rider was at each point, in the unit of the recording.
    let times: [Double]
    /// The parts of `line` ridden without a cut.
    let stretches: [Range<Int>]
    /// Middles of the hidden circles around start and finish of the recording.
    let homes: [SIMD2<Float>]
    let privacyRadius: Float

    var length: Float { Float(line.count - 1) * Self.spacing }

    init?(coordinates: [Coordinate], times recorded: [Double] = [], privacy: Privacy = .onScreen) {
        let valid = coordinates.indices.filter { abs(coordinates[$0].latitude) < 85 && abs(coordinates[$0].longitude) <= 180 }
        guard let first = valid.first, let last = valid.last else { return nil }
        let latitudes = valid.map { coordinates[$0].latitude }, longitudes = valid.map { coordinates[$0].longitude }
        let origin = Coordinate(latitude: (latitudes.min()! + latitudes.max()!) / 2, longitude: (longitudes.min()! + longitudes.max()!) / 2)
        let ends = [coordinates[first], coordinates[last]]
        let homes = (privacy == .onScreen ? ends : ends.map(Self.square)).map { Self.project($0, origin) }
        let radius = Float(Self.privacyMeters + (privacy == .onScreen ? 0 : Self.privacySquare * 0.5.squareRoot() + 5))

        var parts: [[(place: SIMD2<Float>, time: Double)]] = [[]]
        for index in valid {
            let place = Self.project(coordinates[index], origin)
            let hidden = homes.contains { simd_distance($0, place) < radius }
            let cut = parts[parts.count - 1].last.map { previous in
                simd_distance(previous.place, place) > Self.maximumGap || homes.contains { Self.distance($0, previous.place, place) < radius }
            } ?? false
            if hidden || cut, !parts[parts.count - 1].isEmpty { parts.append([]) }
            if !hidden { parts[parts.count - 1].append((place, recorded.count == coordinates.count ? recorded[index] : Double(index))) }
        }
        var lines = parts.map(Self.resample).filter { Float($0.count - 1) * Self.spacing >= Float(Self.minimumMeters) }
        if lines.count > Self.maximumStretches {
            let shortest = lines.map(\.count).sorted(by: >)[Self.maximumStretches - 1]
            lines = Array(lines.filter { $0.count >= shortest }.prefix(Self.maximumStretches))
        }
        guard !lines.isEmpty else { return nil }

        var line: [SIMD2<Float>] = [], cameraLine: [SIMD2<Float>] = [], times: [Double] = [], stretches: [Range<Int>] = []
        for part in lines {
            let places = part.map(\.place)
            stretches.append(line.count..<line.count + part.count)
            line += Self.smooth(places, radius: 4)
            cameraLine += Self.smooth(Self.smooth(places, radius: 24), radius: 24)
            times += part.map(\.time)
        }
        self.origin = origin
        self.line = line
        self.cameraLine = cameraLine
        self.times = times
        self.stretches = stretches
        self.homes = homes
        privacyRadius = radius
    }

    /// The middle of the map square a place is in.
    private static func square(_ place: Coordinate) -> Coordinate {
        let height = privacySquare / (6_371_008.8 * Double.pi / 180)
        let latitude = ((place.latitude / height).rounded(.down) + 0.5) * height
        let width = height / cos(latitude * .pi / 180)
        return Coordinate(latitude: latitude, longitude: ((place.longitude / width).rounded(.down) + 0.5) * width)
    }

    static func project(_ coordinate: Coordinate, _ origin: Coordinate) -> SIMD2<Float> {
        let metersPerDegree = 6_371_008.8 * Double.pi / 180
        return SIMD2(Float((coordinate.longitude - origin.longitude) * metersPerDegree * cos(origin.latitude * .pi / 180)),
                     Float((coordinate.latitude - origin.latitude) * metersPerDegree))
    }

    func project(_ coordinate: Coordinate) -> SIMD2<Float> { Self.project(coordinate, origin) }

    func isPrivate(_ place: SIMD2<Float>) -> Bool { homes.contains { simd_distance($0, place) < privacyRadius } }

    /// Ridden distance at a time of the recording; nil while the rider was in a private zone or a cut.
    func meters(atTime time: Double) -> Float? {
        for stretch in stretches where time >= times[stretch.lowerBound] && time <= times[stretch.upperBound - 1] {
            var low = stretch.lowerBound, high = stretch.upperBound - 1
            while high - low > 1 {
                let middle = (low + high) / 2
                if times[middle] <= time { low = middle } else { high = middle }
            }
            return Float(low) * Self.spacing
        }
        return nil
    }

    func stretch(at meters: Float) -> Range<Int> {
        let index = Int(meters / Self.spacing)
        return stretches.last { $0.lowerBound <= index } ?? stretches[0]
    }

    /// Position on a line at a distance; runs straight on past both ends of the stretch.
    static func position(on line: [SIMD2<Float>], at meters: Float, within stretch: Range<Int>) -> SIMD2<Float> {
        let exact = meters / spacing
        let index = max(stretch.lowerBound, min(stretch.upperBound - 2, Int(exact.rounded(.down))))
        return line[index] + (line[index + 1] - line[index]) * (exact - Float(index))
    }

    /// Heading at a ridden distance, corners rounded off.
    func heading(at meters: Float) -> SIMD2<Float> {
        let stretch = stretch(at: meters)
        let behind = Self.position(on: cameraLine, at: meters - 20, within: stretch), ahead = Self.position(on: cameraLine, at: meters + 20, within: stretch)
        return simd_normalize(ahead - behind + SIMD2(1e-4, 0))
    }

    /// Where a find stands beside the road: at its own place, but not on the road and not out of sight.
    func roadside(_ place: SIMD2<Float>, at meters: Float) -> SIMD2<Float> {
        let rider = Self.position(on: line, at: meters, within: stretch(at: meters)), heading = heading(at: meters)
        let right = SIMD2(heading.y, -heading.x), aside = simd_dot(place - rider, right)
        let distance = min(80, max(50, abs(aside)))
        return rider + right * (aside < 0 ? -distance : distance)
    }

    /// Distance of a point from the piece between two others.
    static func distance(_ point: SIMD2<Float>, _ a: SIMD2<Float>, _ b: SIMD2<Float>) -> Float {
        let along = b - a, squared = simd_length_squared(along)
        let t = squared > 0 ? min(1, max(0, simd_dot(point - a, along) / squared)) : 0
        return simd_distance(point, a + along * t)
    }

    private static func resample(_ points: [(place: SIMD2<Float>, time: Double)]) -> [(place: SIMD2<Float>, time: Double)] {
        guard var previous = points.first else { return [] }
        var result = [previous], carried: Float = 0
        for point in points.dropFirst() {
            var gap = simd_distance(previous.place, point.place)
            while carried + gap >= spacing {
                let share = (spacing - carried) / gap
                previous.place += (point.place - previous.place) * share
                previous.time += (point.time - previous.time) * Double(share)
                result.append(previous)
                carried = 0
                gap = simd_distance(previous.place, point.place)
            }
            carried += gap
            previous = point
        }
        return result
    }

    /// Mean over a window that shrinks at the ends, which keeps the first and last point in place.
    private static func smooth(_ line: [SIMD2<Float>], radius: Int) -> [SIMD2<Float>] {
        var sums = [SIMD2<Double>.zero]
        sums.reserveCapacity(line.count + 1)
        for point in line { sums.append(sums[sums.count - 1] + SIMD2<Double>(point)) }
        return line.indices.map { index in
            let reach = min(radius, index, line.count - 1 - index)
            return SIMD2<Float>((sums[index + reach + 1] - sums[index - reach]) / Double(2 * reach + 1))
        }
    }
}
