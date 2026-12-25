import Foundation
import Metal
import simd

/// Which map tiles a clip needs at which time. Pure, so the live view and an export load the same.
struct LightRideTilePlan {
    struct Entry: Equatable {
        var id: LightRideCity.TileID
        /// Clip times at which the tile can be seen.
        var visible: [ClosedRange<Double>]
    }

    static let zoom = 14
    /// Rides with at most this many tiles keep their real city in the final view.
    static let compactTiles = 45
    /// Detail is dropped above this height; the overview takes over.
    static let detailHeight: Float = 5_500
    private static let step = 0.2

    /// In the order in which they are first needed.
    let entries: [Entry]
    let isCompact: Bool

    init(timeline: LightRideTimeline, gates: [SIMD2<Float>] = [], reduceMotion: Bool = false) {
        let route = timeline.route
        let places = Self.places(route: route, gates: gates)
        isCompact = places.count <= Self.compactTiles

        let end = timeline.duration
        var visible: [LightRideCity.TileID: [ClosedRange<Double>]] = [:]
        for tick in 0...Int((end / Self.step).rounded(.up)) {
            let time = min(end, Double(tick) * Self.step)
            let frame = timeline.frame(at: time, reduceMotion: reduceMotion)
            if frame.eye.z > Self.detailHeight, !isCompact { continue }
            let eye = SIMD2(frame.eye.x, frame.eye.y), forward = simd_normalize(SIMD2(frame.target.x, frame.target.y) - eye + SIMD2(1e-4, 0))
            let range = min(1_900 + 1.7 * frame.eye.z, 7_500)
            for (id, place) in places {
                let offset = place - eye
                // In sight: near enough and not behind the camera.
                let isSeen = simd_length(offset) < range + 1_100 && simd_dot(offset, forward) > -1_300
                guard isSeen || (isCompact && frame.rise > 0) else { continue }
                let from = max(0, time - Self.step), to = time + Self.step
                if let last = visible[id]?.last, last.upperBound >= from - 1 {
                    visible[id]![visible[id]!.count - 1] = last.lowerBound...to
                } else {
                    visible[id, default: []].append(from...to)
                }
            }
        }
        entries = visible.map { Entry(id: $0.key, visible: $0.value) }
            .sorted { ($0.visible[0].lowerBound, $0.id.y, $0.id.x) < ($1.visible[0].lowerBound, $1.id.y, $1.id.x) }
    }

    /// Only the end of a clip, seen through a camera of its own.
    init(endOf timeline: LightRideTimeline, gates: [SIMD2<Float>] = [], camera: TrailCamera) {
        let places = Self.places(route: timeline.route, gates: gates)
        isCompact = places.count <= Self.compactTiles
        entries = isCompact || camera.eye.z <= Self.detailHeight
            ? places.keys.sorted { ($0.y, $0.x) < ($1.y, $1.x) }.map { Entry(id: $0, visible: [0...timeline.duration]) } : []
    }

    /// The tiles the light reaches, with their middles.
    private static func places(route: LightRideRoute, gates: [SIMD2<Float>]) -> [LightRideCity.TileID: SIMD2<Float>] {
        func tile(_ place: SIMD2<Float>) -> LightRideCity.TileID {
            // The map projection is not linear north to south, so go through the coordinate.
            let coordinate = Self.coordinate(place, route)
            let exact = LightRideCity.tileCoordinate(coordinate, zoom: Self.zoom)
            return .init(z: Self.zoom, x: Int(exact.x), y: Int(exact.y))
        }
        var places: [LightRideCity.TileID: SIMD2<Float>] = [:]
        func add(around place: SIMD2<Float>, reach: Float) {
            for dx in [-reach, 0, reach] {
                for dy in [-reach, 0, reach] {
                    let id = tile(place + SIMD2(dx, dy))
                    if places[id] == nil {
                        places[id] = route.project(LightRideCity.coordinate(tile: SIMD2(Double(id.x) + 0.5, Double(id.y) + 0.5), zoom: Self.zoom))
                    }
                }
            }
        }
        for index in stride(from: 0, to: route.line.count, by: 40) { add(around: route.line[index], reach: LightRideCity.reach) }
        for gate in gates { add(around: gate, reach: LightRideCity.gateReach) }
        return places
    }

    static func coordinate(_ place: SIMD2<Float>, _ route: LightRideRoute) -> LightRideRoute.Coordinate {
        let metersPerDegree = 6_371_008.8 * Double.pi / 180
        return .init(latitude: route.origin.latitude + Double(place.y) / metersPerDegree,
                     longitude: route.origin.longitude + Double(place.x) / (metersPerDegree * cos(route.origin.latitude * .pi / 180)))
    }

    func ids(at time: Double) -> [LightRideCity.TileID] {
        entries.filter { $0.visible.contains { $0.contains(time) } }.map(\.id)
    }
}

/// Loads the city along the ride: tiles ahead are fetched and built in the background, tiles behind
/// are dropped. Safe to call from any thread.
final class LightRideStream: @unchecked Sendable {
    typealias Loader = @Sendable (LightRideCity.TileID) async -> Data?

    /// One tile on the GPU.
    struct Mesh {
        let buildings: MTLBuffer?, buildingIndices: MTLBuffer?, buildingCount: Int
        let roads: MTLBuffer?, roadIndices: MTLBuffer?, roadCount: Int
        let water: MTLBuffer?, waterCount: Int
        let lamps: MTLBuffer?, lampCount: Int

        init(_ city: LightRideCity, device: MTLDevice) {
            func buffer<T: BitwiseCopyable>(_ values: [T]) -> MTLBuffer? {
                values.isEmpty ? nil : device.makeBuffer(bytes: values, length: MemoryLayout<T>.stride * values.count, options: .storageModeShared)
            }
            buildings = buffer(city.buildings)
            buildingIndices = buffer(city.buildingIndices)
            buildingCount = city.buildingIndices.count
            roads = buffer(city.roads)
            roadIndices = buffer(city.roadIndices)
            roadCount = city.roadIndices.count
            water = buffer(city.water)
            waterCount = city.water.count
            lamps = buffer(city.lamps)
            lampCount = city.lamps.count
        }

        var bytes: Int { [buildings, buildingIndices, roads, roadIndices, water, lamps].reduce(0) { $0 + ($1?.length ?? 0) } }
    }

    /// Seconds a tile is asked for before it can be seen.
    static let lead = 7.0
    private static let parallel = 4

    let plan: LightRideTilePlan
    private let device: MTLDevice, route: LightRideRoute, field: LightField, gates: [SIMD2<Float>]
    private let loader: Loader
    private let lock = NSLock()
    private var meshes: [LightRideCity.TileID: Mesh] = [:]
    private var busy: [LightRideCity.TileID: Task<Void, Never>] = [:]
    private var isStopped = false

    init(device: MTLDevice, plan: LightRideTilePlan, route: LightRideRoute, field: LightField, gates: [SIMD2<Float>], loader: @escaping Loader) {
        self.device = device
        self.plan = plan
        self.route = route
        self.field = field
        self.gates = gates
        self.loader = loader
    }

    /// Loads what the next seconds need and forgets the rest. True when everything visible now is there.
    @discardableResult
    func update(time: Double) -> Bool {
        lock.withLock {
            guard !isStopped else { return true }
            var wanted: [(id: LightRideCity.TileID, from: Double)] = [], isReady = true
            for entry in plan.entries {
                guard let next = entry.visible.first(where: { $0.upperBound >= time && $0.lowerBound <= time + Self.lead })?.lowerBound else { continue }
                wanted.append((entry.id, next))
                if next <= time, meshes[entry.id] == nil { isReady = false }
            }
            let ids = Set(wanted.map(\.id))
            for id in meshes.keys where !ids.contains(id) { meshes[id] = nil }
            for (id, task) in busy where !ids.contains(id) { task.cancel() }
            for (id, _) in wanted.sorted(by: { $0.from < $1.from }) where meshes[id] == nil && busy[id] == nil {
                guard busy.count < Self.parallel else { break }
                busy[id] = Task.detached(priority: .userInitiated) { [weak self] in await self?.load(id) }
            }
            return isReady
        }
    }

    func waitUntilReady(time: Double) async {
        while !update(time: time), !Task.isCancelled { try? await Task.sleep(for: .milliseconds(4)) }
    }

    /// What can be seen at a time, in a fixed order.
    func visible(at time: Double) -> [Mesh] {
        lock.withLock { plan.ids(at: time).compactMap { meshes[$0] } }
    }

    var loadedBytes: Int { lock.withLock { meshes.values.reduce(0) { $0 + $1.bytes } } }

    func stop() {
        lock.withLock {
            isStopped = true
            busy.values.forEach { $0.cancel() }
            meshes = [:]
        }
    }

    private func load(_ id: LightRideCity.TileID) async {
        let data = await loader(id)
        guard !Task.isCancelled else { return finish(id, nil) }
        var city = LightRideCity()
        // A missing or damaged tile leaves a dark spot instead of stopping the ride.
        if let data, let tile = try? VectorTile(data: data, layers: LightRideCity.layers) {
            city.add(tile, id: id, route: route, field: field, gates: gates)
        }
        finish(id, Mesh(city, device: device))
    }

    private func finish(_ id: LightRideCity.TileID, _ mesh: Mesh?) {
        lock.withLock {
            busy[id] = nil
            if !isStopped, let mesh { meshes[id] = mesh }
        }
    }
}
