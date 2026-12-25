import Foundation
import simd

/// The city around the route as triangles, built from vector tiles.
struct LightRideCity {
    /// Layout shared with `BuildingVertex` in the shaders.
    struct BuildingVertex {
        var position: SIMD3<Float>
        /// Building centre (xy), so a building lights up as one; z is its seed.
        var center: SIMD3<Float>
        /// Along the wall, height on the wall, wall length, building height.
        var wall: SIMD4<Float>
        /// Outward normal; zero on roofs.
        var normal: SIMD2<Float>
    }

    /// Layout shared with `RoadVertex`.
    struct RoadVertex {
        /// Position xy, side (-1...1), distance along the road.
        var place: SIMD4<Float>
        /// Brightness of the road class, seed.
        var look: SIMD2<Float>
    }

    struct TileID: Hashable {
        var z = 14
        var x: Int
        var y: Int
    }

    private(set) var buildings: [BuildingVertex] = []
    private(set) var buildingIndices: [UInt32] = []
    private(set) var roads: [RoadVertex] = []
    private(set) var roadIndices: [UInt32] = []
    private(set) var water: [SIMD2<Float>] = []
    /// Street lamps: xyz and seed. A negative seed is a firefly over a park or wood.
    private(set) var lamps: [SIMD4<Float>] = []

    static let layers: Set<String> = ["building", "transportation", "water", "landcover", "park"]
    static let reach: Float = 850
    private static let maximumLamps = 14_000

    static func tileCoordinate(_ coordinate: LightRideRoute.Coordinate, zoom: Int) -> SIMD2<Double> {
        let scale = Double(1 << zoom), latitude = coordinate.latitude * .pi / 180
        return SIMD2((coordinate.longitude + 180) / 360 * scale, (1 - asinh(tan(latitude)) / .pi) / 2 * scale)
    }

    static func coordinate(tile: SIMD2<Double>, zoom: Int) -> LightRideRoute.Coordinate {
        let scale = Double(1 << zoom)
        return .init(latitude: atan(sinh(.pi * (1 - 2 * tile.y / scale))) * 180 / .pi, longitude: tile.x / scale * 360 - 180)
    }

    /// Every tile the light can reach from the route.
    static func tiles(for route: LightRideRoute, zoom: Int = 14) -> [TileID] {
        let center = tileCoordinate(route.origin, zoom: zoom)
        let perMeter = Double(1 << zoom) / (2 * .pi * 6_378_137 * cos(route.origin.latitude * .pi / 180))
        var tiles = Set<TileID>()
        for index in stride(from: 0, to: route.line.count, by: 20) {
            for dx in [-reach, 0, reach] {
                for dy in [-reach, 0, reach] {
                    let place = route.line[index] + SIMD2(dx, dy)
                    tiles.insert(TileID(z: zoom, x: Int(center.x + Double(place.x) * perMeter), y: Int(center.y - Double(place.y) * perMeter)))
                }
            }
        }
        return tiles.sorted { ($0.y, $0.x) < ($1.y, $1.x) }
    }

    mutating func add(_ tile: VectorTile, id: TileID, route: LightRideRoute, field: LightField) {
        let corner = route.project(Self.coordinate(tile: SIMD2(Double(id.x), Double(id.y)), zoom: id.z))
        let opposite = route.project(Self.coordinate(tile: SIMD2(Double(id.x + 1), Double(id.y + 1)), zoom: id.z))
        func placer(_ extent: Double) -> (VectorTile.Point) -> SIMD2<Float> {
            { corner + (opposite - corner) * SIMD2(Float(Double($0.x) / extent), Float(Double($0.y) / extent)) }
        }
        // Tiles overlap at their borders: each building and road piece belongs to one tile only.
        func owns(_ place: SIMD2<Float>) -> Bool {
            place.x >= corner.x && place.x < opposite.x && place.y <= corner.y && place.y > opposite.y
        }

        if let layer = tile.layer("water") {
            let place = placer(layer.extent)
            for feature in layer.features where feature.type == .polygon {
                for polygon in Self.polygons(feature.parts.map { $0.map(place) }) where polygon.reduce(0, { $0 + $1.count }) < 3_000 {
                    water += PolygonTriangulator.triangulate(outer: polygon[0], holes: Array(polygon.dropFirst()))
                }
            }
        }
        for layer in tile.layers where layer.name == "landcover" || layer.name == "park" {
            let place = placer(layer.extent)
            let density: Float = layer.name == "park" ? 1_100 : 700
            for feature in layer.features where feature.type == .polygon && ["wood", "grass", "farmland", "wetland", nil].contains(feature.strings["class"]) {
                for polygon in Self.polygons(feature.parts.map { $0.map(place) }) where polygon.reduce(0, { $0 + $1.count }) < 1_500 {
                    addFireflies(PolygonTriangulator.triangulate(outer: polygon[0], holes: Array(polygon.dropFirst())), squareMeters: density, field: field)
                }
            }
        }
        if let layer = tile.layer("transportation") {
            let place = placer(layer.extent)
            for feature in layer.features where feature.type == .line && feature.strings["brunnel"] != "tunnel" {
                guard let look = Self.roadLook(feature.strings["class"] ?? "") else { continue }
                for part in feature.parts {
                    addRoad(part.map(place), halfWidth: look.halfWidth, brightness: look.brightness, lamps: look.lamps, field: field, owns: owns)
                }
            }
        }
        if let layer = tile.layer("building") {
            let place = placer(layer.extent)
            for feature in layer.features where feature.type == .polygon && feature.tags["hide_3d"] != 1 {
                let height = Float(max(3, min(300, feature.tags["render_height"] ?? 6)))
                let base = Float(max(0, feature.tags["render_min_height"] ?? 0))
                for polygon in Self.polygons(feature.parts.map { $0.map(place) }) {
                    let center = polygon[0].reduce(.zero, +) / Float(polygon[0].count)
                    guard owns(center), field.distance(at: center) < Self.reach else { continue }
                    addBuilding(polygon, center: center, base: min(base, height - 1), height: height)
                }
            }
        }
    }

    /// Groups rings into polygons: a ring wound like the first one starts a new polygon, others are holes.
    static func polygons(_ rings: [[SIMD2<Float>]]) -> [[[SIMD2<Float>]]] {
        var result: [[[SIMD2<Float>]]] = []
        var outerSign: Float = 0
        for ring in rings where ring.count > 2 {
            let area = PolygonTriangulator.signedArea(ring)
            guard area != 0 else { continue }
            if outerSign == 0 { outerSign = area.sign == .plus ? 1 : -1 }
            if area * outerSign > 0 { result.append([ring]) } else { result[result.count - 1].append(ring) }
        }
        return result
    }

    private static func roadLook(_ kind: String) -> (halfWidth: Float, brightness: Float, lamps: Bool)? {
        switch kind {
        case "motorway", "trunk": (9, 1, true)
        case "primary", "secondary": (6, 0.9, true)
        case "tertiary": (4.5, 0.7, true)
        case "minor": (3.2, 0.45, true)
        case "service": (2, 0.22, false)
        case "track", "path": (1.2, 0.16, false)
        case "rail", "transit": (1.4, 0.2, false)
        default: nil
        }
    }

    private static func seed(_ place: SIMD2<Float>) -> Float {
        let value = sin(place.x * 12.9898 + place.y * 78.233) * 43758.547
        return value - value.rounded(.down)
    }

    private mutating func addFireflies(_ triangles: [SIMD2<Float>], squareMeters: Float, field: LightField) {
        var carried: Float = 0
        for corner in stride(from: 0, to: triangles.count - 2, by: 3) {
            let a = triangles[corner], b = triangles[corner + 1], c = triangles[corner + 2]
            carried += PolygonTriangulator.signedArea([a, b, c]) / squareMeters
            while carried >= 1, lamps.count < Self.maximumLamps {
                carried -= 1
                var u = Self.seed(a + SIMD2(carried * 3.1, 7)), v = Self.seed(c + SIMD2(11, carried * 5.3))
                if u + v > 1 { (u, v) = (1 - u, 1 - v) }
                let place = a + (b - a) * u + (c - a) * v
                guard field.distance(at: place) < 450 else { continue }
                let seed = max(0.001, Self.seed(place))
                lamps.append(SIMD4(place.x, place.y, 1.5 + 6 * seed, -seed))
            }
        }
    }

    private mutating func addBuilding(_ rings: [[SIMD2<Float>]], center: SIMD2<Float>, base: Float, height: Float) {
        let middle = SIMD3(center, Self.seed(center))
        for (index, source) in rings.enumerated() {
            // Outer rings counter-clockwise, holes clockwise: the outside is always on the right.
            let isCounterClockwise = PolygonTriangulator.signedArea(source) > 0
            let ring = isCounterClockwise == (index == 0) ? source : source.reversed()
            for corner in ring.indices {
                let a = ring[corner], b = ring[(corner + 1) % ring.count]
                let length = simd_distance(a, b)
                guard length > 0.05 else { continue }
                let direction = (b - a) / length, normal = SIMD2(direction.y, -direction.x)
                let first = UInt32(buildings.count)
                for (point, along) in [(a, Float(0)), (b, length)] {
                    for z in [base, height] {
                        buildings.append(.init(position: SIMD3(point, z), center: middle, wall: SIMD4(along, z, length, height), normal: normal))
                    }
                }
                buildingIndices += [first, first + 2, first + 1, first + 1, first + 2, first + 3]
            }
        }
        for point in PolygonTriangulator.triangulate(outer: rings[0], holes: Array(rings.dropFirst())) {
            buildingIndices.append(UInt32(buildings.count))
            buildings.append(.init(position: SIMD3(point, height), center: middle, wall: SIMD4(0, height, 0, height), normal: .zero))
        }
    }

    private mutating func addRoad(_ line: [SIMD2<Float>], halfWidth: Float, brightness: Float, lamps wantsLamps: Bool,
                                  field: LightField, owns: (SIMD2<Float>) -> Bool) {
        guard let start = line.first else { return }
        let seed = Self.seed(start)
        var along: Float = 0, nextLamp: Float = 20
        for (a, b) in zip(line, line.dropFirst()) {
            let length = simd_distance(a, b)
            guard length > 0.1 else { continue }
            defer { along += length }
            let direction = (b - a) / length, side = SIMD2(-direction.y, direction.x)
            guard owns((a + b) / 2), min(field.distance(at: a), field.distance(at: b)) < Self.reach else { continue }
            let first = UInt32(roads.count)
            // Slightly longer than the piece, so bends have no gaps.
            for (point, meters) in [(a - direction * halfWidth * 0.5, along), (b + direction * halfWidth * 0.5, along + length)] {
                for edge in [Float(-1), 1] {
                    let place = point + side * edge * halfWidth
                    roads.append(.init(place: SIMD4(place.x, place.y, edge, meters), look: SIMD2(brightness, seed)))
                }
            }
            roadIndices += [first, first + 2, first + 1, first + 1, first + 2, first + 3]
            guard wantsLamps else { continue }
            while nextLamp < along + length {
                if nextLamp >= along {
                    let edge: Float = Int(nextLamp / 42) % 2 == 0 ? 1 : -1
                    let place = a + direction * (nextLamp - along) + side * edge * (halfWidth + 1)
                    lamps.append(SIMD4(place.x, place.y, 6.5, Self.seed(place)))
                }
                nextLamp += 42
            }
        }
    }
}
