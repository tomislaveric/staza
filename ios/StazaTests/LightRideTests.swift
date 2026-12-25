import Metal
import simd
import XCTest
@testable import Staza

final class LightRideTests: XCTestCase {
    private let origin = LightRideRoute.Coordinate(latitude: 49.3, longitude: 8.4)

    /// A straight ride north, one point every 10 m.
    private func ride(meters: Double) -> [LightRideRoute.Coordinate] {
        stride(from: 0, through: meters, by: 10).map { .init(latitude: origin.latitude + $0 / 111_195, longitude: origin.longitude) }
    }

    // MARK: Route

    func testStartAndFinishStayPrivate() throws {
        let coordinates = ride(meters: 3_000)
        let route = try XCTUnwrap(LightRideRoute(coordinates: coordinates))
        let start = route.project(coordinates[0]), finish = route.project(coordinates[coordinates.count - 1])
        for point in route.line {
            XCTAssertGreaterThan(simd_distance(point, start), 495)
            XCTAssertGreaterThan(simd_distance(point, finish), 495)
        }
        XCTAssertEqual(route.length, 2_000, accuracy: 30)
    }

    func testALaterPassNearHomeIsHiddenToo() throws {
        // Out 4 km, back past the start and on: the pass by the start must not appear.
        let out = ride(meters: 4_000)
        let beyond = stride(from: 0.0, through: 4_000, by: 10).map {
            LightRideRoute.Coordinate(latitude: origin.latitude - $0 / 111_195, longitude: origin.longitude)
        }
        let route = try XCTUnwrap(LightRideRoute(coordinates: out + out.reversed() + beyond))
        let home = route.project(origin)
        XCTAssertTrue(route.line.allSatisfy { simd_distance($0, home) > 490 })
    }

    func testShortRidesHaveNoLightRide() {
        XCTAssertNil(LightRideRoute(coordinates: ride(meters: 1_200)))
        XCTAssertNil(LightRideRoute(coordinates: []))
    }

    func testTheStretchWithTheHighlightWins() throws {
        let coordinates = ride(meters: 20_000)
        let highlight = coordinates[1_600]
        let route = try XCTUnwrap(LightRideRoute(coordinates: coordinates, highlights: [highlight]))
        XCTAssertEqual(route.length, Float(LightRideRoute.maximumMeters), accuracy: 10)
        let place = route.project(highlight)
        XCTAssertLessThan(route.line.map { simd_distance($0, place) }.min() ?? .infinity, 10)
    }

    func testLightArrivesLaterFartherAlongAndAside() {
        let line = (0...200).map { SIMD2<Float>(0, Float($0) * LightRideRoute.spacing) }
        let field = LightField(line: line)
        func arrival(_ place: SIMD2<Float>) -> Float {
            let cell = (place - field.minimum) / LightField.cell
            return field.values[Int(cell.y) * field.width + Int(cell.x)].x
        }
        XCTAssertLessThan(arrival([0, 100]), arrival([0, 800]))
        XCTAssertLessThan(arrival([0, 500]), arrival([300, 500]))
        XCTAssertEqual(field.distance(at: [300, 500]), 300, accuracy: 20)
        XCTAssertEqual(field.distance(at: [9_000, 0]), .infinity)
    }

    // MARK: Triangles

    private func area(_ triangles: [SIMD2<Float>]) -> Float {
        stride(from: 0, to: triangles.count, by: 3).reduce(0) { $0 + PolygonTriangulator.signedArea(Array(triangles[$1..<($1 + 3)])) }
    }

    func testTrianglesCoverConcaveRingsAndLeaveHolesOpen() {
        let corner: [SIMD2<Float>] = [[0, 0], [10, 0], [10, 4], [4, 4], [4, 10], [0, 10]]
        XCTAssertEqual(area(PolygonTriangulator.triangulate(outer: corner)), 64, accuracy: 0.01)
        XCTAssertEqual(area(PolygonTriangulator.triangulate(outer: corner.reversed())), 64, accuracy: 0.01)
        let square: [SIMD2<Float>] = [[0, 0], [10, 0], [10, 10], [0, 10]]
        let holes: [[SIMD2<Float>]] = [[[1, 1], [3, 1], [3, 3], [1, 3]], [[6, 6], [8, 6], [8, 8], [6, 8]]]
        XCTAssertEqual(area(PolygonTriangulator.triangulate(outer: square, holes: holes)), 92, accuracy: 0.01)
        XCTAssertTrue(PolygonTriangulator.triangulate(outer: [[0, 0], [1, 1]]).isEmpty)
    }

    // MARK: Tiles

    /// One layer "building" with a 10 × 10 square, `render_height` 12.
    private var tile: Data {
        func field(_ number: UInt8, _ bytes: [UInt8]) -> [UInt8] { [number << 3 | 2, UInt8(bytes.count)] + bytes }
        let geometry: [UInt8] = [9, 0, 0, 26, 20, 0, 0, 20, 19, 0, 15]
        let feature = field(2, [0, 0]) + [3 << 3, 3] + field(4, geometry)
        let layer = field(1, Array("building".utf8)) + field(2, feature) + field(3, Array("render_height".utf8)) + field(4, [4 << 3, 12])
        return Data(field(3, layer))
    }

    func testReadsBuildingsFromATile() throws {
        let layer = try XCTUnwrap(try VectorTile(data: tile, layers: ["building"]).layer("building"))
        XCTAssertEqual(layer.extent, 4096)
        XCTAssertEqual(layer.features[0].tags["render_height"], 12)
        XCTAssertEqual(layer.features[0].parts, [[.init(x: 0, y: 0), .init(x: 10, y: 0), .init(x: 10, y: 10), .init(x: 0, y: 10)]])
        XCTAssertTrue(try VectorTile(data: tile, layers: ["water"]).layers.isEmpty)
    }

    func testDamagedTilesFailInsteadOfCrashing() {
        for length in 1..<tile.count {
            _ = try? VectorTile(data: tile.prefix(length), layers: ["building"])
        }
        for index in tile.indices {
            var damaged = tile
            damaged[index] = 0xFF
            _ = try? VectorTile(data: damaged, layers: ["building"])
        }
        XCTAssertThrowsError(try VectorTile(data: tile.prefix(tile.count - 1), layers: ["building"]))
    }

    // MARK: Clip

    func testTheClipOpensLitAndEndsWithTheWholeStretch() throws {
        let timeline = LightRideTimeline(route: try XCTUnwrap(LightRideRoute(coordinates: ride(meters: 5_000))))
        XCTAssertEqual(timeline.ridden(at: 0), LightRideTimeline.headStart)
        XCTAssertEqual(timeline.ridden(at: LightRideTimeline.duration), timeline.route.length, accuracy: 0.5)
        let steps = stride(from: 0, through: LightRideTimeline.duration, by: 0.1).map { timeline.ridden(at: $0) }
        XCTAssertEqual(steps, steps.sorted())
        XCTAssertEqual(timeline.frame(at: LightRideTimeline.duration).rise, 1)
        // Reduce Motion: no flight, the camera stays above.
        XCTAssertEqual(timeline.frame(at: 0, reduceMotion: true).rise, 1)
    }

    func testEveryStyleRenders() throws {
        let device = try XCTUnwrap(MTLCreateSystemDefaultDevice())
        let route = try XCTUnwrap(LightRideRoute(coordinates: ride(meters: 3_000)))
        let renderer = try LightRideRenderer(device: device, route: route, field: LightField(line: route.line), city: LightRideCity())
        let descriptor = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: LightRideRenderer.outputFormat, width: 90, height: 160, mipmapped: false)
        descriptor.usage = [.renderTarget, .shaderRead]
        let output = try XCTUnwrap(device.makeTexture(descriptor: descriptor))
        for style in LightStyle.all {
            renderer.style = style
            let commands = try XCTUnwrap(renderer.queue.makeCommandBuffer())
            renderer.encode(time: 1, into: output, commands: commands)
            commands.commit()
            commands.waitUntilCompleted()
            XCTAssertNil(commands.error, style.id)
        }
        XCTAssertEqual(Set(LightStyle.all.map(\.id)).count, LightStyle.all.count)
    }
}
