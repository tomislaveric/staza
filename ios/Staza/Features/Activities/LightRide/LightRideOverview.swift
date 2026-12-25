import Foundation
import simd

/// The coarse level for the final view of a long ride: main roads, water and the lights of the
/// towns, from low zoom tiles.
struct LightRideOverview {
    /// Layout shared with `OverviewRoad` in the shaders: position, side, brightness; normal.
    struct RoadVertex {
        var place: SIMD4<Float>
        var normal: SIMD2<Float>
    }

    static let layers: Set<String> = ["transportation", "water", "landuse"]
    private static let maximumTiles = 24
    private static let maximumLights = 16_000

    private(set) var roads: [RoadVertex] = []
    private(set) var water: [SIMD2<Float>] = []
    /// xy, brightness, seed.
    private(set) var lights: [SIMD4<Float>] = []
    /// Built-up areas, to find places worth a closer look.
    private var towns: [[SIMD2<Float>]] = []

    private let samples: [SIMD2<Float>]
    let extent: Float

    init(route: LightRideRoute) {
        var low = route.line[0], high = low
        for point in route.line { low = simd_min(low, point); high = simd_max(high, point) }
        extent = max(high.x - low.x, high.y - low.y, 2_000)
        samples = stride(from: 0, to: route.line.count, by: max(1, route.line.count / 500)).map { route.line[$0] }
    }

    /// The tiles around the whole ride, at the finest zoom that keeps them few.
    static func tiles(for route: LightRideRoute) -> [LightRideCity.TileID] {
        var low = route.line[0], high = low
        for point in route.line { low = simd_min(low, point); high = simd_max(high, point) }
        let margin = max(3_000, max(high.x - low.x, high.y - low.y) * 0.25)
        let a = LightRideTilePlan.coordinate(low - margin, route), b = LightRideTilePlan.coordinate(high + margin, route)
        for zoom in stride(from: 13, through: 5, by: -1) {
            let from = LightRideCity.tileCoordinate(a, zoom: zoom), to = LightRideCity.tileCoordinate(b, zoom: zoom)
            let columns = Int(from.x)...Int(to.x), rows = Int(to.y)...Int(from.y)
            guard columns.count * rows.count <= maximumTiles || zoom == 5 else { continue }
            return rows.flatMap { y in columns.map { LightRideCity.TileID(z: zoom, x: $0, y: y) } }
        }
        return []
    }

    /// The light of the ride fades out into the country.
    private func brightness(_ place: SIMD2<Float>) -> Float {
        var nearest = Float.infinity
        for sample in samples { nearest = min(nearest, simd_distance_squared(sample, place)) }
        let away = nearest.squareRoot() / (extent * 0.11)
        return exp(-away * away)
    }

    mutating func add(_ tile: VectorTile, id: LightRideCity.TileID, route: LightRideRoute) {
        let corner = route.project(LightRideCity.coordinate(tile: SIMD2(Double(id.x), Double(id.y)), zoom: id.z))
        let opposite = route.project(LightRideCity.coordinate(tile: SIMD2(Double(id.x + 1), Double(id.y + 1)), zoom: id.z))
        func placer(_ extent: Double) -> (VectorTile.Point) -> SIMD2<Float> {
            { corner + (opposite - corner) * SIMD2(Float(Double($0.x) / extent), Float(Double($0.y) / extent)) }
        }
        func owns(_ place: SIMD2<Float>) -> Bool {
            place.x >= corner.x && place.x < opposite.x && place.y <= corner.y && place.y > opposite.y
        }
        if let layer = tile.layer("water") {
            let place = placer(layer.extent)
            for feature in layer.features where feature.type == .polygon {
                for polygon in LightRideCity.polygons(feature.parts.map { $0.map(place) }) where polygon.reduce(0, { $0 + $1.count }) < 1_500 {
                    water += PolygonTriangulator.triangulate(outer: polygon[0], holes: Array(polygon.dropFirst()))
                }
            }
        }
        if let layer = tile.layer("transportation") {
            let place = placer(layer.extent)
            for feature in layer.features where feature.type == .line {
                let look: Float
                switch feature.strings["class"] {
                case "motorway", "trunk": look = 1
                case "primary": look = 0.75
                case "secondary": look = 0.55
                case "tertiary": look = 0.35
                default: continue
                }
                for part in feature.parts {
                    let line = part.map(place)
                    for (a, b) in zip(line, line.dropFirst()) {
                        let length = simd_distance(a, b)
                        guard length > 1, owns((a + b) / 2) else { continue }
                        let light = [look * brightness(a), look * brightness(b)]
                        guard max(light[0], light[1]) > 0.02 else { continue }
                        let normal = SIMD2(a.y - b.y, b.x - a.x) / length
                        let corners = [(a, Float(-1), light[0]), (a, 1, light[0]), (b, -1, light[1]), (b, 1, light[1])]
                            .map { RoadVertex(place: SIMD4($0.0.x, $0.0.y, $0.1, $0.2), normal: normal) }
                        roads += [corners[0], corners[2], corners[1], corners[1], corners[2], corners[3]]
                    }
                }
            }
        }
        if let layer = tile.layer("landuse") {
            let place = placer(layer.extent)
            // Lights per area, fewer for a larger ride so that the picture stays equally dense.
            let squareMeters = pow(extent / 260, 2) * 0.55
            for feature in layer.features where feature.type == .polygon && ["residential", "commercial", "industrial", "retail"].contains(feature.strings["class"]) {
                for polygon in LightRideCity.polygons(feature.parts.map { $0.map(place) }) where polygon.reduce(0, { $0 + $1.count }) < 1_500 {
                    if feature.strings["class"] == "residential" { towns.append(polygon[0]) }
                    let triangles = PolygonTriangulator.triangulate(outer: polygon[0], holes: Array(polygon.dropFirst()))
                    addLights(triangles, squareMeters: squareMeters, owns: owns)
                }
            }
        }
    }

    private mutating func addLights(_ triangles: [SIMD2<Float>], squareMeters: Float, owns: (SIMD2<Float>) -> Bool) {
        func random(_ x: Float, _ y: Float) -> Float {
            let value = sin(x * 12.9898 + y * 78.233) * 43758.547
            return value - value.rounded(.down)
        }
        var carried = triangles.first.map { random($0.x * 0.01, $0.y * 0.01) } ?? 0
        for corner in stride(from: 0, to: triangles.count - 2, by: 3) {
            let a = triangles[corner], b = triangles[corner + 1], c = triangles[corner + 2]
            carried += PolygonTriangulator.signedArea([a, b, c]) / squareMeters
            while carried >= 1, lights.count < Self.maximumLights {
                carried -= 1
                var u = random(a.x * 0.01 + carried * 3.1, a.y * 0.01), v = random(c.x * 0.01 + carried * 1.7, c.y * 0.01 + 11)
                if u + v > 1 { (u, v) = (1 - u, 1 - v) }
                let place = a + (b - a) * u + (c - a) * v
                let light = brightness(place)
                guard owns(place), light > 0.03 else { continue }
                lights.append(SIMD4(place.x, place.y, light, random(place.x * 0.01, place.y * 0.01)))
            }
        }
    }

    /// Up to three places where the ride goes through a town, well apart from each other. They let a
    /// ride with few moments of its own show the light in a city; nothing about them is invented.
    func cityMoments(route: LightRideRoute) -> [LightRideMoment] {
        let boxes = towns.map { ring in ring.reduce((SIMD2<Float>(repeating: .infinity), SIMD2<Float>(repeating: -.infinity))) { (simd_min($0.0, $1), simd_max($0.1, $1)) } }
        func isTown(_ place: SIMD2<Float>) -> Bool {
            towns.indices.contains { index in
                guard all(place .>= boxes[index].0), all(place .<= boxes[index].1) else { return false }
                let ring = towns[index]
                var isInside = false, previous = ring[ring.count - 1]
                for point in ring {
                    if (point.y > place.y) != (previous.y > place.y),
                       place.x < (previous.x - point.x) * (place.y - point.y) / (previous.y - point.y) + point.x { isInside.toggle() }
                    previous = point
                }
                return isInside
            }
        }
        let step = 20   // 100 m
        let inTown = stride(from: 0, to: route.line.count, by: step).map { isTown(route.line[$0]) ? 1 : 0 }
        let scores = inTown.indices.map { index in inTown[max(0, index - 4)...min(inTown.count - 1, index + 4)].reduce(0, +) }
        var chosen: [Int] = []
        let apart = max(12, inTown.count / 6)
        for index in scores.indices.sorted(by: { (scores[$1], $0) < (scores[$0], $1) }) where scores[index] >= 5 {
            guard chosen.count < 3 else { break }
            if chosen.allSatisfy({ abs($0 - index) >= apart }) { chosen.append(index) }
        }
        return chosen.map { LightRideMoment(kind: .city, meters: Float($0 * step) * LightRideRoute.spacing, place: route.line[$0 * step]) }
    }
}

private func all(_ mask: SIMDMask<SIMD2<Int32>>) -> Bool { mask[0] && mask[1] }
