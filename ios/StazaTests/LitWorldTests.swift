import Metal
import simd
import XCTest
@testable import Staza

@MainActor
final class LitWorldTests: XCTestCase {
    private typealias Coordinate = LightRideRoute.Coordinate
    /// Google's example: three points, five decimals.
    private let polyline = #"_p~iF~ps|U_ulLnnqC_mqNvxq`@"#

    private func ride(latitude: Double, longitude: Double = 8.4, kilometres: Double = 3, _ style: LightStyle) throws -> LitWorldRides.Ride {
        let line = stride(from: 0.0, through: kilometres, by: 0.05).map { Coordinate(latitude: latitude, longitude: longitude + $0 / 72.5) }
        return try XCTUnwrap(.init(lines: [line], style: style))
    }

    private func frame(latitude: Double, longitude: Double, zoom: Int) -> LitWorldFrame {
        let place = LitWorldRides.mercator(.init(latitude: latitude, longitude: longitude)) * Double(1 << zoom)
        return .init(tile: .init(z: zoom, x: Int(place.x), y: Int(place.y)), scale: 1)
    }

    // MARK: Answer of the server

    func testDecodesTheServersPolylines() {
        let line = LitWorldResponse.decode(polyline)
        XCTAssertEqual(line.count, 3)
        for (point, expected) in zip(line, [(38.5, -120.2), (40.7, -120.95), (43.252, -126.453)]) {
            XCTAssertEqual(point.latitude, expected.0, accuracy: 1e-6)
            XCTAssertEqual(point.longitude, expected.1, accuracy: 1e-6)
        }
        XCTAssertEqual(LitWorldResponse.decode("").count, 0)
        XCTAssertEqual(LitWorldResponse.decode(polyline + "_").count, 3, "A damaged end is dropped")
    }

    func testKeepsOrderStylesAndPlaces() throws {
        let json = """
        {"activities":[
          {"id":"old","startedAt":"2026-01-01T00:00:00Z","lightStyle":"ember","lines":["\(polyline)"],"places":[[49.0,8.4]]},
          {"id":"new","startedAt":"2026-02-01T00:00:00Z","lightStyle":"from-a-newer-server","lines":["\(polyline)"],"places":[]}]}
        """
        let rides = try JSONDecoder().decode(LitWorldResponse.self, from: Data(json.utf8)).rides
        XCTAssertEqual(rides.rides.map(\.style), [3, 0], "An unknown style is gold")
        XCTAssertEqual(rides.places.map(\.style), [3])
    }

    // MARK: Scene

    func testNothingIsDrawnWhereNothingIsLit() throws {
        let rides = LitWorldRides(rides: [try ride(latitude: 49, .sodium)], places: [])
        XCTAssertNotNil(LitWorldScene(frame: frame(latitude: 49, longitude: 8.41, zoom: 13), rides: rides))
        XCTAssertNil(LitWorldScene(frame: frame(latitude: 52, longitude: 13, zoom: 13), rides: rides))
    }

    func testNeighboursOfOneStyleAreDrawnTogetherAndTheNewestLast() throws {
        let rides = LitWorldRides(rides: [try ride(latitude: 49, .sodium), try ride(latitude: 49.001, .sodium), try ride(latitude: 49.002, .neon)], places: [])
        let scene = try XCTUnwrap(LitWorldScene(frame: frame(latitude: 49, longitude: 8.41, zoom: 13), rides: rides))
        XCTAssertEqual(scene.groups.map(\.style), [0, 1])
    }

    func testAHoleInTheRecordingStaysDark() throws {
        let west = [Coordinate(latitude: 49, longitude: 8.40), Coordinate(latitude: 49, longitude: 8.41)]
        let east = [Coordinate(latitude: 49, longitude: 8.60), Coordinate(latitude: 49, longitude: 8.61)]
        let rides = LitWorldRides(rides: [try XCTUnwrap(.init(lines: [west, east], style: .sodium))], places: [])
        XCTAssertNil(LitWorldScene(frame: frame(latitude: 49, longitude: 8.505, zoom: 15), rides: rides))
    }

    /// A tile that is nothing but houses, for the light to fall on.
    private var town: Data {
        func field(_ number: UInt8, _ bytes: [UInt8]) -> [UInt8] { [number << 3 | 2, UInt8(bytes.count)] + bytes }
        let geometry: [UInt8] = [9, 0, 0, 26, 0x80, 0x40, 0, 0, 0x80, 0x40, 0xFF, 0x3F, 0, 15]
        let feature = field(2, [0, 0]) + [3 << 3, 3] + field(4, geometry)
        let layer = field(1, Array("landuse".utf8)) + field(2, feature) + field(3, Array("class".utf8)) + field(4, field(1, Array("residential".utf8)))
        return Data(field(3, layer))
    }

    /// Zooming out must not light places nobody has been near: the light reaches equally far on the ground.
    func testTheLightReachesEquallyFarAtEveryZoom() throws {
        let rides = LitWorldRides(rides: [try ride(latitude: 49, .sodium)], places: [])
        for zoom in LitWorldTiles.zooms {
            let scene = try XCTUnwrap(LitWorldScene(frame: frame(latitude: 49, longitude: 8.41, zoom: zoom), rides: rides))
            let meters = Double(scene.reach) / scene.frame.pixelsPerMeter
            if zoom >= 9 {
                XCTAssertEqual(meters, 820, accuracy: 1, "zoom \(zoom)")
            } else {
                // So far out 820 metres are thinner than the line of the ride itself.
                XCTAssertLessThanOrEqual(Double(scene.reach) / scene.frame.scale, 4.5, "zoom \(zoom)")
            }
        }
    }

    func testATownFiveKilometresAwayStaysDarkFromFarAway() throws {
        let renderer = try LitWorldRenderer(device: XCTUnwrap(MTLCreateSystemDefaultDevice()))
        let rides = LitWorldRides(rides: [try ride(latitude: 49, kilometres: 6, .sodium)], places: [])
        let tile = try VectorTile(data: town, layers: LitWorldScene.layers)
        let corner = LitWorldRides.mercator(.init(latitude: 49.052, longitude: 8.40))
        for zoom in [9, 10, 11] {
            let frame = LitWorldFrame(origin: corner, zoom: zoom, points: SIMD2(repeating: 256), scale: 2)
            var scene = try XCTUnwrap(LitWorldScene(frame: frame, rides: rides))
            for id in frame.sources { scene.add(tile, id: id) }
            let picture = try XCTUnwrap(renderer.draw(scene))
            func brightest(_ meters: Double) -> UInt8 {
                let at = (LitWorldRides.mercator(.init(latitude: 49 + meters / 111_195, longitude: 8.44)) - corner) * frame.world
                let x = Int(at.x), y = Int(at.y)
                return (max(0, y - 6)...y + 6).flatMap { row in (x - 6...x + 6).map { picture.pixels[(row * picture.width + $0) * 4] } }.max() ?? 0
            }
            XCTAssertGreaterThan(brightest(0), 150, "The ride itself is bright, zoom \(zoom)")
            XCTAssertLessThan(brightest(5_000), 12, "Five kilometres away it is dark, zoom \(zoom)")
        }
    }

    /// Close to an older ride its own colour must win over that of a newer one nearby, at every zoom.
    func testAQuarterKeepsItsColourWhileZooming() throws {
        let device = try XCTUnwrap(MTLCreateSystemDefaultDevice()), renderer = try LitWorldRenderer(device: device)
        let older = 49.0, newer = 49.0 + 1_100 / 111_195, tile = try VectorTile(data: town, layers: LitWorldScene.layers)
        let alone = LitWorldRides(rides: [try ride(latitude: older, kilometres: 6, .aurora)], places: [])
        let both = LitWorldRides(rides: alone.rides + [try ride(latitude: newer, kilometres: 6, .ember)], places: [])
        /// Green minus red of the houses between two distances from a ride, north positive.
        func green(_ rides: LitWorldRides, _ latitude: Double, _ meters: ClosedRange<Double>, zoom: Int) throws -> Int {
            let corner = LitWorldRides.mercator(.init(latitude: latitude + 0.05, longitude: 8.35))
            let frame = LitWorldFrame(origin: corner, zoom: zoom, points: SIMD2(repeating: 256), scale: 2)
            var scene = try XCTUnwrap(LitWorldScene(frame: frame, rides: rides))
            for id in frame.sources { scene.add(tile, id: id) }
            XCTAssertFalse(scene.lamps.isEmpty)
            let picture = try XCTUnwrap(renderer.draw(scene))
            func pixel(_ meters: Double, _ longitude: Double) -> SIMD2<Int> {
                let at = (LitWorldRides.mercator(.init(latitude: latitude + meters / 111_195, longitude: longitude)) - corner) * frame.world
                return SIMD2(min(picture.width - 1, Int(at.x)), min(picture.height - 1, Int(at.y)))
            }
            let from = pixel(meters.upperBound, 8.41), to = pixel(meters.lowerBound, 8.47)
            var sum = 0
            for y in from.y...to.y {
                for x in from.x...to.x {
                    let index = (y * picture.width + x) * 4
                    sum += Int(picture.pixels[index + 1]) - Int(picture.pixels[index])
                }
            }
            return sum
        }
        // Some mixing at the border is wanted.
        for zoom in [9, 10, 11] {
            let own = try green(alone, older, -650 ... -250, zoom: zoom), beside = try green(both, older, -650 ... -250, zoom: zoom)
            XCTAssertGreaterThan(Double(beside), Double(own) * 0.4, "The older ride keeps its colour, zoom \(zoom)")
            XCTAssertLessThan(try green(both, newer, 250...650, zoom: zoom), 0, "The newer ride has its own, zoom \(zoom)")
        }
    }

    // MARK: Tiles and map style

    func testReadsTheTileFromItsAddress() throws {
        let tile = try XCTUnwrap(LitWorldTileProtocol.tile(XCTUnwrap(URL(string: "https://lit-world.invalid/7/13/4288/2811.png"))))
        XCTAssertEqual([tile.z, tile.x, tile.y], [13, 4288, 2811])
        XCTAssertNil(LitWorldTileProtocol.tile(try XCTUnwrap(URL(string: "https://lit-world.invalid/x.png"))))
        XCTAssertFalse(LitWorldTileProtocol.canInit(with: URLRequest(url: baseURL)))
    }

    func testTheAddressChangesWithWhatIsLit() {
        let tiles = LitWorldTiles(), rides = LitWorldRides(rides: [], places: [])
        XCTAssertNotEqual(tiles.show(rides, template: "a"), tiles.show(rides, template: "a"))
    }

    func testTheDarkMapUsesTheProvidersDataAndFont() throws {
        let served = #"{"glyphs":"https://maps.test/{fontstack}/{range}.pbf","layers":[{"source-layer":"place","layout":{"text-font":["Some Font"]}}]}"#
        let file = try LitWorldStyle.file(template: "https://maps.test/{z}/{x}/{y}.pbf", served: Data(served.utf8))
        defer { try? FileManager.default.removeItem(at: file) }
        let style = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(contentsOf: file)) as? [String: Any])
        XCTAssertEqual(style["glyphs"] as? String, "https://maps.test/{fontstack}/{range}.pbf")
        XCTAssertEqual(LitWorldStyle.font(in: file), "Some Font")
        XCTAssertEqual(LitWorldStyle.font(nil), "Noto Sans Regular")
    }

    // MARK: Model

    func testWithoutRidesTheWorldIsEmpty() async {
        let model = LitWorldModel(api: APIClient(baseURL: baseURL, transport: StubTransport([.init(status: 200, body: #"{"activities":[]}"#)])))
        await model.load()
        XCTAssertEqual(model.state, .empty)
    }

    func testAFailureCanBeTriedAgain() async {
        let transport = StubTransport([.init(status: 500, body: #"{"error":"Broken"}"#), .init(status: 200, body: #"{"activities":[]}"#)])
        let model = LitWorldModel(api: APIClient(baseURL: baseURL, transport: transport))
        await model.load()
        guard case .failed = model.state else { return XCTFail("\(model.state)") }
        await model.load()
        XCTAssertEqual(model.state, .empty)
        XCTAssertEqual(transport.requests.map { $0.url?.path }, ["/api/world/lit", "/api/world/lit"])
    }

    func testLooksAtTheWholeRide() throws {
        let area = try XCTUnwrap(LitWorldModel.area(.init(id: "a", lightStyle: "neon", lines: [polyline], places: [])))
        XCTAssertEqual(area.south, 38.5, accuracy: 1e-6)
        XCTAssertEqual(area.north, 43.252, accuracy: 1e-6)
        XCTAssertEqual(area.west, -126.453, accuracy: 1e-6)
        XCTAssertEqual(area.east, -120.2, accuracy: 1e-6)
    }

    // MARK: Style of a ride

    func testStylesHaveTheServersNames() {
        XCTAssertEqual(LightStyle.all.map(\.id), ["sodium", "neon", "aurora", "ember"])
        XCTAssertEqual(LightStyle.named("aurora"), .aurora)
        XCTAssertEqual(LightStyle.named("unknown"), .sodium)
    }

    func testTheLastOfSeveralFastChoicesIsSaved() async throws {
        let transport = GatedTransport(gatedPath: "/api/activities/a/light-style",
                                       (0..<3).map { _ in .init(status: 200, body: #"{"lightStyle":"neon"}"#) })
        let store = LightStyleStore(api: APIClient(baseURL: baseURL, transport: transport))
        store.choose(.neon, for: "a")
        while !transport.isHolding { await Task.yield() }
        store.choose(.aurora, for: "a")
        store.choose(.ember, for: "a")
        transport.open()
        let changed = await store.finish(), again = await store.finish()
        XCTAssertTrue(changed)
        XCTAssertFalse(again, "Nothing new since")
        let sent = transport.inner.requests.map { String(decoding: $0.httpBody ?? Data(), as: UTF8.self) }
        XCTAssertEqual(sent, [#"{"lightStyle":"neon"}"#, #"{"lightStyle":"ember"}"#])
        XCTAssertEqual(store.style(of: "a", saved: "sodium"), .ember)
        XCTAssertEqual(store.style(of: "b", saved: "aurora"), .aurora)
    }

    func testAChoiceThatCannotBeSavedIsReported() async {
        let transport = StubTransport([.init(status: 500, body: "{}"), .init(status: 200, body: #"{"lightStyle":"neon"}"#)])
        let store = LightStyleStore(api: APIClient(baseURL: baseURL, transport: transport))
        store.choose(.neon, for: "a")
        let changed = await store.finish()
        XCTAssertFalse(changed)
        XCTAssertEqual(store.unsaved, ["a"])
        store.choose(.ember, for: "a")
        _ = await store.finish()
        XCTAssertTrue(store.unsaved.isEmpty)
    }
}
