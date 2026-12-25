import Foundation
import simd

/// The part of the world a picture shows.
struct LitWorldFrame: Sendable {
    /// Top left corner, Web Mercator 0...1.
    let origin: SIMD2<Double>
    let zoom: Int
    /// Without the margin, in points; a map tile is 512.
    let points: SIMD2<Double>
    /// Pixels per point.
    let scale: Double

    /// Drawn around the picture and cut off, so glow runs on across tiles.
    static let margin = 96.0
    static let tilePoints = 512.0

    init(origin: SIMD2<Double>, zoom: Int, points: SIMD2<Double>, scale: Double) {
        self.origin = origin
        self.zoom = zoom
        self.points = points
        self.scale = scale
    }

    init(tile: LightRideCity.TileID, scale: Double) {
        self.init(origin: SIMD2(Double(tile.x), Double(tile.y)) / Double(1 << tile.z), zoom: tile.z, points: SIMD2(repeating: Self.tilePoints), scale: scale)
    }

    /// Pixels for the whole world.
    var world: Double { Self.tilePoints * scale * Double(1 << zoom) }
    var pixels: SIMD2<Double> { (points + 2 * Self.margin) * scale }
    var low: SIMD2<Double> { origin - Self.margin * scale / world }
    var high: SIMD2<Double> { low + pixels / world }

    var pixelsPerMeter: Double {
        let latitude = atan(sinh(.pi * (1 - 2 * (low.y + high.y) / 2)))
        return world / (2 * .pi * 6_378_137 * cos(latitude))
    }

    func pixel(_ position: SIMD2<Double>) -> SIMD2<Float> { SIMD2<Float>((position - low) * world) }

    /// Map data ends at zoom 14; closer in, its tiles are enlarged.
    var sources: [LightRideCity.TileID] {
        let z = min(zoom, 14), count = Double(1 << z)
        let from = low * count, to = high * count, last = (1 << z) - 1
        let rows = max(0, Int(from.y))...max(0, min(last, Int(to.y))), columns = max(0, Int(from.x))...max(0, min(last, Int(to.x)))
        return rows.flatMap { y in columns.map { .init(z: z, x: $0, y: y) } }
    }
}

/// Everything one picture draws, as triangles in its own pixels.
struct LitWorldScene {
    struct RoadVertex { var place: SIMD4<Float>, look: SIMD4<Float> }
    struct TrailVertex { var place: SIMD4<Float>, look: SIMD4<Float> }
    struct BuildingVertex { var place: SIMD4<Float>, center: SIMD4<Float>, wall: SIMD4<Float> }

    static let layers: Set<String> = ["transportation", "water", "landuse", "building"]
    /// How far a ride lights the land: as in the video, and the same on the ground at every zoom.
    static let reachMeters = 820.0
    /// From very far away 820 metres are less than a pixel. The light is then as wide as the line of the ride, never wider.
    static let leastReachPoints = trailPoints(zoom: 0)

    let frame: LitWorldFrame
    /// In pixels of this picture.
    let reach: Float
    /// Pieces of the rides, grouped so that neighbours in time with the same style are drawn at once.
    private(set) var pieces: [SIMD4<Float>] = []
    private(set) var groups: [(style: Int, pieces: Range<Int>)] = []
    private(set) var trail: [TrailVertex] = []
    private(set) var strips: [Range<Int>] = []
    private(set) var marks: [SIMD4<Float>] = []
    private(set) var roads: [RoadVertex] = []
    private(set) var water: [SIMD2<Float>] = []
    private(set) var lamps: [SIMD4<Float>] = []
    private(set) var buildings: [BuildingVertex] = []

    /// Half the width of a ride's line with its glow.
    static func trailPoints(zoom: Int) -> Float { zoom < 9 ? 4.5 : zoom < 12 ? 6 : zoom < 15 ? 8 : 12 }

    private let size: SIMD2<Float>
    private let scale: Float, perMeter: Float

    /// Nil when no ride lights any of it.
    init?(frame: LitWorldFrame, rides: LitWorldRides) {
        self.frame = frame
        scale = Float(frame.scale)
        perMeter = Float(frame.pixelsPerMeter)
        size = SIMD2<Float>(frame.pixels)
        reach = max(Float(Self.reachMeters) * perMeter, Self.leastReachPoints * scale)
        let margin = Double(reach) / frame.world, low = frame.low - margin, high = frame.high + margin
        for ride in rides.rides where ride.low.x < high.x && ride.low.y < high.y && ride.high.x > low.x && ride.high.y > low.y {
            add(ride)
        }
        guard !pieces.isEmpty else { return nil }
        let star = Float(frame.zoom < 9 ? 9 : frame.zoom < 12 ? 15 : 24) * scale
        for place in rides.places {
            let at = frame.pixel(place.position)
            guard at.x > -star, at.y > -star, at.x < size.x + star, at.y < size.y + star else { continue }
            marks.append(SIMD4(at.x, at.y, star, Float(place.style)))
        }
    }

    private mutating func add(_ ride: LitWorldRides.Ride) {
        let first = pieces.count
        for line in ride.lines { add(line, style: ride.style) }
        guard pieces.count > first else { return }
        if let last = groups.last, last.style == ride.style {
            groups[groups.count - 1].pieces = last.pieces.lowerBound..<pieces.count
        } else {
            groups.append((ride.style, first..<pieces.count))
        }
    }

    private mutating func add(_ line: [SIMD2<Double>], style: Int) {
        let apart = 1.5 * scale
        var run: [SIMD2<Float>] = []
        func flush(_ scene: inout LitWorldScene) {
            scene.addStrip(run, style: style)
            run = []
        }
        var previous = frame.pixel(line[0])
        for index in line.indices.dropFirst() {
            let point = frame.pixel(line[index])
            guard simd_distance(point, previous) >= apart || index == line.count - 1 else { continue }
            let low = simd_min(point, previous), high = simd_max(point, previous)
            if low.x < size.x + reach, low.y < size.y + reach, high.x > -reach, high.y > -reach {
                pieces.append(SIMD4(lowHalf: previous, highHalf: point))
                if run.isEmpty { run = [previous] }
                run.append(point)
            } else {
                flush(&self)
            }
            previous = point
        }
        flush(&self)
    }

    private mutating func addStrip(_ line: [SIMD2<Float>], style: Int) {
        guard line.count > 1 else { return }
        let first = trail.count
        for index in line.indices {
            let direction = simd_normalize(line[min(index + 1, line.count - 1)] - line[max(index - 1, 0)] + SIMD2(1e-4, 0))
            for side in [Float(-1), 1] {
                trail.append(.init(place: SIMD4(line[index].x, line[index].y, -direction.y, direction.x), look: SIMD4(side, Float(style), 0, 0)))
            }
        }
        strips.append(first..<trail.count)
    }

    // MARK: Map

    private static func roadLook(_ kind: String) -> (meters: Float, points: Float, brightness: Float)? {
        switch kind {
        case "motorway", "trunk": (9, 1.5, 1)
        case "primary": (6, 1.3, 0.85)
        case "secondary": (6, 1.1, 0.7)
        case "tertiary": (4.5, 1.0, 0.5)
        case "minor": (3.2, 0.8, 0.30)
        case "service": (2, 0.6, 0.15)
        case "track", "path": (1.2, 0.6, 0.10)
        default: nil
        }
    }

    private static func seed(_ x: Double, _ y: Double) -> Float {
        let value = sin(x * 12.9898 + y * 78.233) * 43758.547
        return Float(value - value.rounded(.down))
    }

    mutating func add(_ tile: VectorTile, id: LightRideCity.TileID) {
        let count = Double(1 << id.z), corner = SIMD2(Double(id.x), Double(id.y)) / count
        func placer(_ extent: Double) -> (VectorTile.Point) -> SIMD2<Float> {
            let frame = frame
            return { frame.pixel(corner + SIMD2(Double($0.x), Double($0.y)) / (extent * count)) }
        }
        let from = frame.pixel(corner), to = frame.pixel(corner + 1 / count)
        func owns(_ place: SIMD2<Float>) -> Bool { place.x >= from.x && place.y >= from.y && place.x < to.x && place.y < to.y }
        let edge = 24 * scale, size = size
        func shows(_ ring: [SIMD2<Float>]) -> Bool {
            var low = ring[0], high = ring[0]
            for point in ring { low = simd_min(low, point); high = simd_max(high, point) }
            return low.x < size.x + edge && low.y < size.y + edge && high.x > -edge && high.y > -edge
        }

        if let layer = tile.layer("water") {
            let place = placer(layer.extent)
            for feature in layer.features where feature.type == .polygon {
                for polygon in LightRideCity.polygons(feature.parts.map { $0.map(place) }) where shows(polygon[0]) && polygon.reduce(0, { $0 + $1.count }) < 3_000 {
                    water += PolygonTriangulator.triangulate(outer: polygon[0], holes: Array(polygon.dropFirst()))
                }
            }
        }
        if let layer = tile.layer("transportation") {
            let place = placer(layer.extent)
            for feature in layer.features where feature.type == .line && feature.strings["brunnel"] != "tunnel" {
                guard let look = Self.roadLook(feature.strings["class"] ?? "") else { continue }
                let half = max(look.meters * perMeter, look.points * scale)
                for part in feature.parts {
                    let line = part.map(place)
                    guard line.count > 1, shows(line) else { continue }
                    if frame.zoom >= 14, look.brightness >= 0.3 { addStreetLamps(line, half: half, owns: owns) }
                    addRoad(line, half: half, brightness: look.brightness, owns: owns)
                }
            }
        }
        if frame.zoom < 14, let layer = tile.layer("landuse") {
            let place = placer(layer.extent)
            for feature in layer.features where feature.type == .polygon && ["residential", "commercial", "industrial", "retail"].contains(feature.strings["class"]) {
                for polygon in LightRideCity.polygons(feature.parts.map { $0.map(place) }) where shows(polygon[0]) && polygon.reduce(0, { $0 + $1.count }) < 1_500 {
                    addLamps(PolygonTriangulator.triangulate(outer: polygon[0], holes: Array(polygon.dropFirst())), owns: owns)
                }
            }
        }
        if frame.zoom >= 14, let layer = tile.layer("building") {
            let place = placer(layer.extent)
            for feature in layer.features where feature.type == .polygon && feature.tags["hide_3d"] != 1 {
                let height = Float(max(3, min(120, feature.tags["render_height"] ?? 6))), base = Float(max(0, feature.tags["render_min_height"] ?? 0))
                for polygon in LightRideCity.polygons(feature.parts.map { $0.map(place) }) where shows(polygon[0]) {
                    let center = polygon[0].reduce(.zero, +) / Float(polygon[0].count)
                    guard owns(center) else { continue }
                    addBuilding(polygon, center: center, base: min(base, height - 1), height: height)
                }
            }
        }
    }

    private mutating func addRoad(_ line: [SIMD2<Float>], half: Float, brightness: Float, owns: (SIMD2<Float>) -> Bool) {
        var along: Float = 0
        for (a, b) in zip(line, line.dropFirst()) {
            let length = simd_distance(a, b)
            guard length > 0.05 else { continue }
            defer { along += length / perMeter }
            guard owns((a + b) / 2) else { continue }
            let direction = (b - a) / length, normal = SIMD2(-direction.y, direction.x) * half
            let corners = [(a, Float(-1), along), (a, 1, along), (b, -1, along + length / perMeter), (b, 1, along + length / perMeter)].map { point, side, meters in
                let at = point + normal * side
                return RoadVertex(place: SIMD4(at.x, at.y, side, meters), look: SIMD4(brightness, half, 0, 0))
            }
            roads += [corners[0], corners[2], corners[1], corners[1], corners[2], corners[3]]
        }
    }

    private mutating func addStreetLamps(_ line: [SIMD2<Float>], half: Float, owns: (SIMD2<Float>) -> Bool) {
        let apart: Float = 42 * perMeter
        var next = apart / 2, along: Float = 0
        for (a, b) in zip(line, line.dropFirst()) {
            let length = simd_distance(a, b)
            guard length > 0.05 else { continue }
            let direction = (b - a) / length
            while next < along + length {
                let edge: Float = Int(next / apart) % 2 == 0 ? 1 : -1
                let place = a + direction * (next - along) + SIMD2(-direction.y, direction.x) * edge * (half + 0.6 * scale)
                // The seed picks a warm colour and which lamps go on first.
                if owns(place) { lamps.append(SIMD4(place.x, place.y, max(1.5 * scale, 2.2 * perMeter), 0.5 + 0.35 * abs(sin(next * 7.7)))) }
                next += apart
            }
            along += length
        }
    }

    /// Lights of a town, equally dense at every zoom.
    private mutating func addLamps(_ triangles: [SIMD2<Float>], owns: (SIMD2<Float>) -> Bool) {
        guard let start = triangles.first else { return }
        // In the world's own numbers, so every tile that shows a lamp puts it in the same place.
        func seed(_ point: SIMD2<Float>, _ salt: Double) -> Float {
            let world = frame.low + SIMD2<Double>(point) / frame.world
            return Self.seed((world.x * 1e6).truncatingRemainder(dividingBy: 997) + salt, (world.y * 1e6).truncatingRemainder(dividingBy: 991))
        }
        let area = (frame.zoom >= 13 ? 30 : frame.zoom >= 12 ? 18 : frame.zoom >= 10 ? 9 : 7) * scale * scale
        var carried = seed(start, 0), number = 0.0
        for corner in stride(from: 0, to: triangles.count - 2, by: 3) {
            let a = triangles[corner], b = triangles[corner + 1], c = triangles[corner + 2]
            carried += abs(PolygonTriangulator.signedArea([a, b, c])) / area
            while carried >= 1, lamps.count < 40_000 {
                carried -= 1
                number += 1
                var u = seed(a, number * 3.1), v = seed(c, number * 1.7 + 11)
                if u + v > 1 { (u, v) = (1 - u, 1 - v) }
                let place = a + (b - a) * u + (c - a) * v
                guard owns(place) else { continue }
                let own = seed(place, 5)
                lamps.append(SIMD4(place.x, place.y, scale * (frame.zoom >= 12 ? 1.5 : 1.15) * (1 + 1.1 * (own * 17).truncatingRemainder(dividingBy: 1)), own))
            }
        }
    }

    private mutating func addBuilding(_ rings: [[SIMD2<Float>]], center: SIMD2<Float>, base: Float, height: Float) {
        let world = frame.low + SIMD2<Double>(center) / frame.world
        let seed = Self.seed((world.x * 4e7).rounded().truncatingRemainder(dividingBy: 997), (world.y * 4e7).rounded().truncatingRemainder(dividingBy: 991))
        for (index, source) in rings.enumerated() {
            // Pixels run down, so the winding is the other way round than in `LightRideCity`.
            let ring = (PolygonTriangulator.signedArea(source) > 0) == (index == 0) ? source : source.reversed()
            for corner in ring.indices {
                let a = ring[corner], b = ring[(corner + 1) % ring.count], length = simd_distance(a, b)
                // Only fronts that face south can be seen.
                guard length > 0.05, a.x > b.x else { continue }
                let meters = length / perMeter, facing = (b.x - a.x) / length
                func vertex(_ point: SIMD2<Float>, _ along: Float, _ z: Float) -> BuildingVertex {
                    .init(place: SIMD4(point.x, point.y, z, 0), center: SIMD4(center.x, center.y, seed, 0), wall: SIMD4(along, meters, height, facing))
                }
                let corners = [vertex(a, 0, base), vertex(a, 0, height), vertex(b, meters, base), vertex(b, meters, height)]
                buildings += [corners[0], corners[2], corners[1], corners[1], corners[2], corners[3]]
            }
        }
        for point in PolygonTriangulator.triangulate(outer: rings[0], holes: Array(rings.dropFirst())) {
            buildings.append(.init(place: SIMD4(point.x, point.y, height, 0), center: SIMD4(center.x, center.y, seed, 1), wall: SIMD4(0, 0, height, 0)))
        }
    }
}
