import AVFoundation
import Metal
import MetalKit
import simd
import SwiftUI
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

    func testASharedVideoDoesNotPointAtTheHome() throws {
        // Rides from one home in all directions, and homes all over a map square.
        var circles: Set<String> = [], farthest: Float = 0
        for (north, east) in [(0.0, 0.0), (120, 90), (-150, 200), (240, -100)] {
            let home = LightRideRoute.Coordinate(latitude: 49.3021 + north / 111_195, longitude: 8.4017 + east / 72_500)
            for heading in stride(from: 0.0, to: 360, by: 45) {
                let ride = ride(headings: [heading, heading + 180], kilometres: 5).map {
                    LightRideRoute.Coordinate(latitude: $0.latitude - origin.latitude + home.latitude, longitude: $0.longitude - origin.longitude + home.longitude)
                }
                let route = try XCTUnwrap(LightRideRoute(coordinates: ride, privacy: .shared)), place = route.project(home)
                XCTAssertTrue(route.line.allSatisfy { simd_distance($0, place) >= 500 }, "At least 500 m stay hidden")
                let middle = LightRideTilePlan.coordinate(route.homes[0], route)
                if north == 0 { circles.insert(String(format: "%.5f %.5f", middle.latitude, middle.longitude)) }
                XCTAssertTrue(route.isPrivate(place))
                farthest = max(farthest, simd_distance(route.homes[0], place))
            }
        }
        XCTAssertEqual(circles.count, 1, "The same circle for every ride from a home")
        XCTAssertGreaterThan(farthest, 100, "The home is not in the middle")
        XCTAssertLessThan(farthest, 356)
    }

    func testShortRidesHaveNoLightRide() {
        XCTAssertNil(LightRideRoute(coordinates: ride(meters: 1_200)))
        XCTAssertNil(LightRideRoute(coordinates: []))
    }

    func testTheWholeRideIsThere() throws {
        let route = try XCTUnwrap(LightRideRoute(coordinates: ride(meters: 100_000)))
        XCTAssertEqual(route.length, 99_000, accuracy: 30)
    }

    func testMomentsAreFoundByTimeSoASecondPassCounts() throws {
        // 5 km out and back again, one point every 10 m and second.
        let out = ride(meters: 5_000), all = [LightRideRoute.Coordinate](out + out.reversed())
        // The recording ends 1 km before home, so only the start is near it.
        let coordinates = Array(all.prefix(900))
        let route = try XCTUnwrap(LightRideRoute(coordinates: coordinates, times: coordinates.indices.map(Double.init)))
        let there = try XCTUnwrap(route.meters(atTime: 350)), back = try XCTUnwrap(route.meters(atTime: 650))
        XCTAssertGreaterThan(back - there, 2_500)
        XCTAssertNil(route.meters(atTime: 10), "Private near the start")
    }

    func testABrokenRecordingSplitsTheRide() throws {
        let part = ride(meters: 4_000)
        let far = part.map { LightRideRoute.Coordinate(latitude: $0.latitude + 0.1, longitude: $0.longitude) }
        let route = try XCTUnwrap(LightRideRoute(coordinates: part + far))
        XCTAssertEqual(route.stretches.count, 2)
        XCTAssertEqual(route.stretches[0].upperBound, route.stretches[1].lowerBound)
    }

    func testLightArrivesLaterFartherAlongAndAside() throws {
        let route = try XCTUnwrap(LightRideRoute(coordinates: ride(meters: 4_000)))
        let field = LightField(route: route), start = route.line[0]
        func at(_ aside: Float, _ along: Float) -> SIMD2<Float> { start + SIMD2(aside, along) }
        XCTAssertLessThan(field.arrival(at: at(0, 100)), field.arrival(at: at(0, 800)))
        XCTAssertLessThan(field.arrival(at: at(0, 500)), field.arrival(at: at(300, 500)))
        XCTAssertEqual(field.distance(at: at(300, 500)), 300, accuracy: 20)
        XCTAssertEqual(field.distance(at: at(9_000, 0)), .infinity)
    }

    func testTheLightStaysPreciseAfterAHundredKilometres() throws {
        let route = try XCTUnwrap(LightRideRoute(coordinates: ride(meters: 101_000)))
        let field = LightField(route: route)
        for meters in [Float(1_000), 50_000, 99_000] {
            let place = LightRideRoute.position(on: route.line, at: meters, within: route.stretches[0])
            // The wave runs ahead of the rider, but never farther than a fifth of its reach.
            XCTAssertLessThan(field.arrival(at: place), meters + field.cell)
            XCTAssertGreaterThan(field.arrival(at: place), meters - LightField.margin / 5 - 1.5 * field.cell)
        }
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

    private func find(_ meters: Float, _ shape: LightRideMoment.Shape = .castle, isNew: Bool = true, on route: LightRideRoute) -> LightRideMoment {
        let place = LightRideRoute.position(on: route.line, at: meters, within: route.stretch(at: meters))
        return LightRideMoment(kind: .find(shape), meters: meters, place: route.roadside(place, at: meters), name: "Find", isNew: isNew)
    }

    private func highlight(_ meters: Float, length: Float = 1_500, order: Int = 0, on route: LightRideRoute) -> LightRideMoment {
        LightRideMoment(kind: .highlight(length: length), meters: meters,
                        place: LightRideRoute.position(on: route.line, at: meters, within: route.stretch(at: meters)), name: "Longest climb", word: "+371 m", order: order)
    }

    private func speed(_ timeline: LightRideTimeline, at time: Double) -> Float {
        (timeline.ridden(at: time + 0.05) - timeline.ridden(at: time - 0.05)) / 0.1
    }

    func testAFullRideNeverTakesLongerThanAMinute() throws {
        for kilometres in [2.0, 10, 40, 107, 300] {
            let route = try XCTUnwrap(LightRideRoute(coordinates: ride(meters: kilometres * 1_000)))
            let many = stride(from: Float(600), to: route.length - 300, by: max(700, route.length / 40)).map { find($0, on: route) }
            for moments in [[], many] {
                let timeline = LightRideTimeline(route: route, moments: moments)
                XCTAssertLessThanOrEqual(timeline.duration, 60.001, "\(kilometres) km, \(moments.count) moments")
                XCTAssertEqual(timeline.ridden(at: timeline.rideEnd), route.length, accuracy: 1)
                let steps = stride(from: 0, through: timeline.duration, by: 0.1).map { timeline.ridden(at: $0) }
                XCTAssertEqual(steps, steps.sorted(), "Never backwards")
                XCTAssertTrue(timeline.times.allSatisfy { $0 != nil }, "Every moment is ridden past")
            }
        }
    }

    func testTheClipOpensLitAndEndsWithTheWholeRide() throws {
        let timeline = LightRideTimeline(route: try XCTUnwrap(LightRideRoute(coordinates: ride(meters: 5_000))))
        XCTAssertEqual(timeline.ridden(at: 0), LightRideTimeline.headStart, accuracy: 1)
        XCTAssertEqual(timeline.frame(at: timeline.duration).rise, 1)
        // Reduce Motion: no flight, the camera stays above.
        XCTAssertEqual(timeline.frame(at: 0, reduceMotion: true).rise, 1)
        XCTAssertEqual(timeline.frame(at: 0, reduceMotion: true).eye.z, timeline.frame(at: timeline.duration).eye.z, accuracy: 1)
    }

    /// The same number of kilometres along each heading, in degrees from north.
    private func ride(headings: [Double], kilometres: Double) -> [LightRideRoute.Coordinate] {
        var east = 0.0, north = 0.0, result: [LightRideRoute.Coordinate] = []
        for heading in headings {
            for _ in 0..<Int(kilometres * 100) {
                east += 10 * sin(heading * .pi / 180)
                north += 10 * cos(heading * .pi / 180)
                result.append(.init(latitude: origin.latitude + north / 111_195, longitude: origin.longitude + east / (111_195 * cos(origin.latitude * .pi / 180))))
            }
        }
        return result
    }

    /// Where a place on the ground is in the picture: -1 to 1 from left to right and from bottom to top.
    private func spot(_ place: SIMD2<Float>, _ frame: LightRideTimeline.Frame, aspect: Float) -> SIMD2<Float> {
        let forward = simd_normalize(frame.target - frame.eye), right = simd_normalize(simd_cross(forward, SIMD3(0, 0, 1)))
        let offset = SIMD3(place, 0) - frame.eye, depth = simd_dot(offset, forward)
        return SIMD2(simd_dot(offset, right) / aspect, simd_dot(offset, simd_cross(right, forward))) / (depth * frame.slope)
    }

    private let endings: [[Double]] = [[0], [90], [180], [270], [135, 180], [0, 90, 179], [0, 90, 181], [90, 0, 270, 185], [30, 300, 200]]

    func testTheFinalViewHasNorthUpAndShowsTheWholeRide() throws {
        for headings in endings {
            let route = try XCTUnwrap(LightRideRoute(coordinates: ride(headings: headings, kilometres: 6)))
            for mode in LightRideTimeline.Mode.allCases {
                let timeline = LightRideTimeline(route: route, mode: mode)
                for (time, still) in [(timeline.duration - 1, false), (timeline.duration, false), (0, true), (timeline.duration / 2, true)] {
                    for aspect in [Float(9.0 / 16), 0.46] {
                        let frame = timeline.frame(at: time, aspect: aspect, reduceMotion: still)
                        let middle = SIMD2(frame.target.x, frame.target.y)
                        let up = spot(middle + SIMD2(0, 500), frame, aspect: aspect) - spot(middle, frame, aspect: aspect)
                        XCTAssertEqual(up.x, 0, accuracy: 0.0005, "\(headings) \(mode) at \(time)")
                        XCTAssertGreaterThan(up.y, 0, "\(headings) \(mode) at \(time)")
                        for place in route.line {
                            let spot = spot(place, frame, aspect: aspect)
                            guard abs(spot.x) < 0.98, abs(spot.y) < 0.90 else { return XCTFail("\(headings) \(mode): \(place) is at \(spot)") }
                        }
                    }
                }
            }
        }
    }

    func testTheTurnToNorthIsSmooth() throws {
        for headings in endings {
            let route = try XCTUnwrap(LightRideRoute(coordinates: ride(headings: headings, kilometres: 6)))
            for mode in LightRideTimeline.Mode.allCases {
                let timeline = LightRideTimeline(route: route, mode: mode)
                var last: Float?, lastTurn: Float?, total: Float = 0
                for time in stride(from: timeline.riseStart, through: timeline.duration, by: 1.0 / 60) {
                    let frame = timeline.frame(at: time)
                    // After highlights the light runs ahead through the rest of the ride.
                    if mode == .full {
                        let rider = spot(frame.rider, frame, aspect: 9.0 / 16)
                        XCTAssertLessThan(max(abs(rider.x), abs(rider.y)), 1, "The rider stays in the picture, \(headings) at \(time) s")
                    }
                    let heading = atan2(frame.target.x - frame.eye.x, frame.target.y - frame.eye.y)
                    if let last {
                        let turn = remainder(heading - last, 2 * .pi)
                        XCTAssertLessThan(abs(turn), 2 * .pi / 180, "\(headings) \(mode) at \(time) s")
                        if let lastTurn { XCTAssertLessThan(abs(turn - lastTurn), 0.15 * .pi / 180, "\(headings) \(mode) at \(time) s") }
                        lastTurn = turn
                        total += abs(turn)
                    }
                    last = heading
                }
                XCTAssertLessThan(total, 200 * .pi / 180, "The short way round, \(headings) \(mode)")
            }
        }
    }

    func testTheRideSlowsDownAtMomentsAndFliesBetweenThem() throws {
        let route = try XCTUnwrap(LightRideRoute(coordinates: ride(meters: 60_000)))
        let timeline = LightRideTimeline(route: route, moments: [find(15_000, on: route), highlight(40_000, on: route)])
        XCTAssertEqual(timeline.staged, [0, 1])
        let atFind = try XCTUnwrap(timeline.times[0]), atGate = try XCTUnwrap(timeline.times[1])
        XCTAssertLessThan(speed(timeline, at: atFind), 120)
        XCTAssertLessThan(speed(timeline, at: atGate - 0.1), 40, "Almost a standstill at the gate")
        XCTAssertGreaterThan(speed(timeline, at: atGate + 1), 250, "Then the launch")
        let between = (atFind + atGate) / 2
        XCTAssertGreaterThan(speed(timeline, at: between), 1_000)
        XCTAssertGreaterThan(timeline.frame(at: between).eye.z, 3 * timeline.frame(at: atFind).eye.z, "High while fast")
    }

    func testTheCameraMovesWithoutJumps() throws {
        let route = try XCTUnwrap(LightRideRoute(coordinates: ride(meters: 60_000)))
        let timeline = LightRideTimeline(route: route, moments: [find(9_000, on: route), highlight(30_000, on: route)])
        var last = timeline.frame(at: 0), lastStep: SIMD3<Float>?
        for tick in 1...Int(timeline.duration * 60) {
            let frame = timeline.frame(at: Double(tick) / 60), step = frame.eye - last.eye
            if let lastStep {
                // Speed changes stay small compared with how far away the camera is.
                XCTAssertLessThan(simd_distance(step, lastStep), 0.02 * frame.eye.z + 1, "at \(Double(tick) / 60) s")
            }
            (last, lastStep) = (frame, step)
        }
    }

    func testNewMomentsComeBeforeRepeats() throws {
        let route = try XCTUnwrap(LightRideRoute(coordinates: ride(meters: 107_000)))
        let repeats = stride(from: Float(5_000), to: 100_000, by: 5_000).map { find($0, isNew: false, on: route) }
        let timeline = LightRideTimeline(route: route, moments: repeats + [highlight(52_000, on: route), find(97_500, on: route)])
        XCTAssertTrue(timeline.staged.contains { timeline.moments[$0].isHighlight })
        XCTAssertTrue(timeline.staged.contains { timeline.moments[$0].isFind && timeline.moments[$0].isNew })
        XCTAssertLessThan(timeline.staged.count, timeline.moments.count)
    }

    func testHighlightsAreShortAndShowOnlyMoments() throws {
        let route = try XCTUnwrap(LightRideRoute(coordinates: ride(meters: 107_000)))
        let moments = [find(10_000, on: route), highlight(30_000, on: route), find(50_000, on: route), highlight(70_000, on: route), find(90_000, on: route)]
        let timeline = LightRideTimeline(route: route, moments: moments, mode: .highlights)
        XCTAssertLessThan(timeline.duration, 30)
        XCTAssertGreaterThanOrEqual(timeline.staged.count, 3)
        XCTAssertEqual(timeline.shots.count, timeline.staged.count)
        for index in timeline.staged { XCTAssertNotNil(timeline.times[index]) }
        XCTAssertEqual(timeline.frame(at: timeline.shots[1].start).fade, 0, accuracy: 0.01, "Dark at the cut")
        XCTAssertEqual(timeline.frame(at: 0).fade, 1, "The first picture is bright")
        XCTAssertEqual(timeline.ridden(at: timeline.duration), route.length, accuracy: 1)
    }

    func testHighlightsShowGatesAndFinds() throws {
        let route = try XCTUnwrap(LightRideRoute(coordinates: ride(meters: 107_000)))
        let gates = (0..<4).map { highlight(Float($0 + 1) * 15_000, order: $0, on: route) }
        let timeline = LightRideTimeline(route: route, moments: gates + [find(95_000, on: route)], mode: .highlights)
        XCTAssertTrue(timeline.staged.contains { timeline.moments[$0].isFind })
        XCTAssertTrue(timeline.staged.contains { timeline.moments[$0].isHighlight })
    }

    func testHighlightsWorkWithoutAnyMoment() throws {
        for kilometres in [1.6, 40] {
            let route = try XCTUnwrap(LightRideRoute(coordinates: ride(meters: kilometres * 1_000)))
            let timeline = LightRideTimeline(route: route, mode: .highlights)
            XCTAssertEqual(timeline.shots.count, 1)
            XCTAssertLessThan(timeline.duration, 25)
        }
    }

    func testALongStretchIsTooMuchForOneSceneButGlowsAsAWhole() throws {
        let route = try XCTUnwrap(LightRideRoute(coordinates: ride(meters: 60_000)))
        let long = highlight(10_000, length: 34_000, on: route), other = highlight(30_000, length: 400, order: 1, on: route)
        let timeline = LightRideTimeline(route: route, moments: [long, other])
        XCTAssertEqual(timeline.staged, [0, 1], "A second gate inside a long stretch still gets its scene")
        XCTAssertEqual(timeline.moments[0].endMeters, 44_000)
        XCTAssertLessThanOrEqual(timeline.duration, 60.001)
    }

    func testTheMainHighlightIsAlwaysInTheClip() throws {
        let route = try XCTUnwrap(LightRideRoute(coordinates: ride(meters: 107_000)))
        let finds = stride(from: Float(2_000), to: 100_000, by: 1_500).map { find($0, on: route) }
        for mode in LightRideTimeline.Mode.allCases {
            let timeline = LightRideTimeline(route: route, moments: finds + [highlight(61_000, on: route), highlight(20_000, order: 1, on: route)], mode: mode)
            XCTAssertTrue(timeline.staged.contains { timeline.moments[$0].isMain }, "\(mode)")
        }
    }

    // MARK: Personal highlights

    /// One point every 10 m and every second.
    private func timed(meters: Double) throws -> LightRideRoute {
        let coordinates = ride(meters: meters)
        return try XCTUnwrap(LightRideRoute(coordinates: coordinates, times: coordinates.indices.map { Double($0) * 1_000 }))
    }

    func testAGateStandsWhereItHappenedOrNotAtAll() throws {
        let route = try timed(meters: 20_000), length = route.length
        let spot = try XCTUnwrap(LightRideSource.span(.init(kind: .milestoneDistance, value: 100_000, fromMs: 1_000_000), on: route))
        XCTAssertEqual(spot.lowerBound, try XCTUnwrap(route.meters(atTime: 1_000_000)), accuracy: 0.1)
        XCTAssertNil(LightRideSource.span(.init(kind: .milestoneDistance, value: 100_000, fromMs: 20_000), on: route), "Hidden around the start")
        XCTAssertNil(LightRideSource.span(.init(kind: .milestoneCount, value: 50), on: route), "Has no spot")
        XCTAssertNil(LightRideSource.span(.init(kind: .firstPlace, value: 1, category: "castle", fromMs: 1_000_000), on: route), "The castle itself lights up")

        // A stretch from the hidden start begins where it can be seen.
        let whole = try XCTUnwrap(LightRideSource.span(.init(kind: .nonstop, value: 20_000, fromMs: 0, toMs: 2_000_000), on: route))
        XCTAssertEqual(whole.lowerBound, 300, accuracy: 1)
        XCTAssertEqual(whole.upperBound, length, accuracy: 10)
        XCTAssertNil(LightRideSource.span(.init(kind: .fastestKm, value: 90, fromMs: 0, toMs: 70_000), on: route), "Mostly hidden")
    }

    func testReadsHighlightsAndIgnoresUnknownOnes() throws {
        let json = """
        [{"kind":"milestone_distance","value":100000,"group":"foot","fromMs":5},{"kind":"moon_landing","value":1},{"kind":"fastest_km","value":92.4,"fromMs":1,"toMs":2}]
        """
        let items = try JSONDecoder().decode(ActivityHighlights.self, from: Data(json.utf8)).items
        XCTAssertEqual(items.map(\.kind), [.milestoneDistance, .fastestKm])
        XCTAssertEqual(try JSONDecoder().decode(ActivityHighlights.self, from: Data("7".utf8)).items, [])
    }

    func testHighlightsSpeakBothLanguages() {
        let english = Locale(identifier: "en"), german = Locale(identifier: "de")
        let milestone = ActivityHighlight(kind: .milestoneDistance, value: 1_000_000, group: "foot", fromMs: 1)
        XCTAssertEqual(milestone.title(locale: english), "Your 1,000th kilometre on foot")
        XCTAssertEqual(milestone.title(locale: german), "Dein 1.000. Kilometer zu Fuß")
        XCTAssertEqual(milestone.word(locale: german), "1.000 km")
        XCTAssertEqual(ActivityHighlight(kind: .fastestKm, value: 91.6).summary(locale: german), "Schnellster Kilometer: 1:32")
        XCTAssertEqual(ActivityHighlight(kind: .climb, value: 370.6).word(locale: english), "+371 m")
        XCTAssertEqual(ActivityHighlight(kind: .firstPlace, value: 1, category: "mountain_pass").summary(locale: german), "Dein erster Pass")
        XCTAssertEqual(ActivityHighlight(kind: .nonstop, value: 6_440).word(locale: german), "6,4 km")
    }

    // MARK: Streaming

    func testOnlyTheCityAroundTheCameraIsLoaded() throws {
        let route = try XCTUnwrap(LightRideRoute(coordinates: ride(meters: 107_000)))
        let timeline = LightRideTimeline(route: route, moments: [highlight(40_000, on: route)])
        let plan = LightRideTilePlan(timeline: timeline, gates: [timeline.moments[0].place])
        XCTAssertFalse(plan.isCompact)
        XCTAssertGreaterThan(plan.entries.count, 100)
        for time in stride(from: 0, to: timeline.riseStart, by: 0.5) {
            let ids = plan.ids(at: time), frame = timeline.frame(at: time)
            XCTAssertLessThan(ids.count, 45)
            let coordinate = LightRideTilePlan.coordinate(frame.rider, route)
            let place = LightRideCity.tileCoordinate(coordinate, zoom: 14)
            XCTAssertTrue(ids.contains(.init(z: 14, x: Int(place.x), y: Int(place.y))), "The rider's own tile at \(time) s")
        }
    }

    func testAMissingTileDoesNotStopTheRide() async throws {
        let device = try XCTUnwrap(MTLCreateSystemDefaultDevice())
        let route = try XCTUnwrap(LightRideRoute(coordinates: ride(meters: 3_000)))
        let plan = LightRideTilePlan(timeline: LightRideTimeline(route: route))
        let stream = LightRideStream(device: device, plan: plan, route: route, field: LightField(route: route), gates: []) { _ in nil }
        await stream.waitUntilReady(time: 0)
        XCTAssertTrue(stream.update(time: 0))
        XCTAssertFalse(stream.visible(at: 0).isEmpty)
        stream.stop()
    }

    func testTheEndPictureHasItsCity() throws {
        let route = try XCTUnwrap(LightRideRoute(coordinates: ride(meters: 3_000)))
        let timeline = LightRideTimeline(route: route)
        XCTAssertFalse(LightRideTilePlan(timeline: timeline).ids(at: timeline.duration).isEmpty)
    }

    func testTheBeginningIsNotLoadedAgainAtTheEnd() async throws {
        let device = try XCTUnwrap(MTLCreateSystemDefaultDevice())
        let route = try XCTUnwrap(LightRideRoute(coordinates: ride(meters: 107_000)))
        let timeline = LightRideTimeline(route: route)
        let plan = LightRideTilePlan(timeline: timeline)
        let stream = LightRideStream(device: device, plan: plan, route: route, field: LightField(route: route), gates: []) { _ in nil }
        await stream.waitUntilReady(time: timeline.duration)
        XCTAssertTrue(stream.visible(at: 0).isEmpty)
        stream.stop()
    }

    // MARK: Playback

    private func shortTimeline() throws -> LightRideTimeline {
        LightRideTimeline(route: try XCTUnwrap(LightRideRoute(coordinates: ride(meters: 3_000))))
    }

    /// Draws as often as needed to get one second past the end.
    @MainActor
    private func play(_ clock: LightRideClock, _ timeline: LightRideTimeline) -> (time: Double, now: CFTimeInterval) {
        var time = 0.0, now = 0.0
        while now < timeline.duration + 1 {
            now += 0.1
            time = clock.advance(now: now, timeline: timeline) { _ in true }
        }
        return (time, now)
    }

    @MainActor
    func testClockStopsAtTheEnd() throws {
        let timeline = try shortTimeline(), clock = LightRideClock()
        let end = play(clock, timeline)
        XCTAssertEqual(end.time, timeline.duration)
        XCTAssertTrue(clock.isFinished)
        for step in 1...5 {
            XCTAssertEqual(clock.advance(now: end.now + Double(step) / 10, timeline: timeline) { _ in true }, timeline.duration)
            XCTAssertTrue(clock.isFinished)
        }
    }

    @MainActor
    func testReplayWaitsUntilTheBeginningIsLoaded() throws {
        let timeline = try shortTimeline(), clock = LightRideClock()
        let end = play(clock, timeline)
        clock.replay()
        XCTAssertFalse(clock.isFinished)
        var asked: [Double] = []
        XCTAssertEqual(clock.advance(now: end.now + 0.1, timeline: timeline) { asked.append($0); return false }, timeline.duration)
        XCTAssertEqual(asked, [0])
        XCTAssertFalse(clock.isFinished)
        XCTAssertTrue(clock.showsTitle, "The picture stays")
        XCTAssertEqual(clock.advance(now: end.now + 0.2, timeline: timeline) { _ in true }, 0)
        XCTAssertFalse(clock.isFinished)
        XCTAssertFalse(clock.showsTitle)
        XCTAssertEqual(clock.advance(now: end.now + 0.3, timeline: timeline) { _ in true }, 0.1, accuracy: 1e-6, "Plays on")
    }

    @MainActor
    func testSkipToEndWaitsAndThenFinishes() throws {
        let timeline = try shortTimeline(), clock = LightRideClock()
        _ = clock.advance(now: 0, timeline: timeline) { _ in true }
        let before = clock.advance(now: 0.1, timeline: timeline) { _ in true }
        clock.skipToEnd()
        var asked: [Double] = []
        XCTAssertEqual(clock.advance(now: 0.2, timeline: timeline) { asked.append($0); return false }, before)
        XCTAssertEqual(asked, [timeline.duration])
        XCTAssertFalse(clock.isFinished)
        XCTAssertFalse(clock.showsTitle)
        XCTAssertEqual(clock.advance(now: 0.3, timeline: timeline) { _ in true }, timeline.duration)
        XCTAssertTrue(clock.showsTitle)
        XCTAssertTrue(clock.isFinished)
    }

    @MainActor
    func testResetStartsOverAtOnce() throws {
        let timeline = try shortTimeline(), clock = LightRideClock()
        let end = play(clock, timeline)
        clock.replay()
        clock.reset()
        XCTAssertFalse(clock.isFinished)
        XCTAssertFalse(clock.showsTitle)
        XCTAssertEqual(clock.advance(now: end.now + 5, timeline: timeline) { _ in false }, 0)
    }

    /// In a real view: drawing pauses on the last picture, still follows the style, and resumes.
    @MainActor
    func testDrawingRestsOnTheLastPicture() async throws {
        let renderer = try renderer(), clock = LightRideClock()
        let window = UIWindow(windowScene: try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first))
        func host(isExporting: Bool) -> LightRideMetalView {
            LightRideMetalView(renderer: renderer, clock: clock, style: renderer.style, isExporting: isExporting)
        }
        let controller = UIHostingController(rootView: host(isExporting: false))
        window.rootViewController = controller
        window.isHidden = false
        defer { window.isHidden = true }
        func find(_ view: UIView) -> MTKView? { view as? MTKView ?? view.subviews.lazy.compactMap(find).first }
        func settle(until condition: () -> Bool) async throws {
            for _ in 0..<200 where !condition() { try await Task.sleep(for: .milliseconds(10)) }
            XCTAssertTrue(condition())
        }
        try await settle { find(controller.view) != nil }
        let view = try XCTUnwrap(find(controller.view))
        let coordinator = try XCTUnwrap(view.delegate as? LightRideMetalView.Coordinator)

        clock.skipToEnd()
        try await settle { view.isPaused && coordinator.drawnStyle == LightStyle.sodium.id }

        renderer.style = .neon
        controller.rootView = host(isExporting: false)
        try await settle { coordinator.drawnStyle == LightStyle.neon.id }
        XCTAssertTrue(view.isPaused)

        // No drawing while the export runs, one picture afterwards.
        renderer.style = .aurora
        controller.rootView = host(isExporting: true)
        try await Task.sleep(for: .milliseconds(100))
        XCTAssertTrue(view.isPaused)
        XCTAssertNil(coordinator.drawnStyle)
        controller.rootView = host(isExporting: false)
        try await settle { coordinator.drawnStyle == LightStyle.aurora.id }
        XCTAssertTrue(view.isPaused)

        clock.replay()
        try await settle { !view.isPaused }
    }

    // MARK: Picture

    func testEveryShapeIsMadeOfAModestNumberOfPoints() {
        for shape in LightRideMoment.Shape.allCases {
            let points = LightRideShapes.points(shape)
            XCTAssertTrue((300...3_500).contains(points.count), "\(shape): \(points.count)")
            XCTAssertTrue(points.allSatisfy { abs($0.x) < 1.4 && abs($0.y) < 1.4 && $0.z > -0.1 && $0.z < 1.4 }, "\(shape)")
            XCTAssertEqual(points, LightRideShapes.points(shape), "Always the same")
        }
    }

    private func picture(_ renderer: LightRideRenderer, at time: Double) throws -> [UInt8] {
        let descriptor = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: LightRideRenderer.outputFormat, width: 90, height: 160, mipmapped: false)
        descriptor.usage = [.renderTarget, .shaderRead]
        descriptor.storageMode = .shared
        let output = try XCTUnwrap(renderer.device.makeTexture(descriptor: descriptor)), commands = try XCTUnwrap(renderer.queue.makeCommandBuffer())
        renderer.encode(time: time, into: output, commands: commands)
        commands.commit()
        commands.waitUntilCompleted()
        XCTAssertNil(commands.error, renderer.style.id)
        var pixels = [UInt8](repeating: 0, count: 90 * 160 * 4)
        output.getBytes(&pixels, bytesPerRow: 90 * 4, from: MTLRegionMake2D(0, 0, 90, 160), mipmapLevel: 0)
        return pixels
    }

    func testEveryStyleShowsGateAndFind() throws {
        let device = try XCTUnwrap(MTLCreateSystemDefaultDevice())
        let route = try XCTUnwrap(LightRideRoute(coordinates: ride(meters: 12_000)))
        let field = LightField(route: route)
        let full = LightRideTimeline(route: route, moments: [find(3_000, on: route), highlight(6_000, on: route)])
        let empty = LightRideTimeline(route: route)
        let renderer = try LightRideRenderer(device: device, timeline: full, field: field)
        for style in LightStyle.all {
            renderer.style = style
            for time in [0, try XCTUnwrap(full.times[0]) - 0.2, try XCTUnwrap(full.times[1]) + 0.1, full.duration] {
                let pixels = try picture(renderer, at: time)
                XCTAssertGreaterThan(pixels.max() ?? 0, 120, "\(style.id) at \(time)")
                XCTAssertEqual(pixels, try picture(renderer, at: time), "The same time gives the same picture")
            }
        }
        XCTAssertEqual(Set(LightStyle.all.map(\.id)).count, LightStyle.all.count)
        XCTAssertNoThrow(try LightRideRenderer(device: device, timeline: empty, field: field))
    }

    func testAFindIsGoneAfterTheCutToTheNextHighlight() throws {
        let device = try XCTUnwrap(MTLCreateSystemDefaultDevice())
        let route = try XCTUnwrap(LightRideRoute(coordinates: ride(meters: 40_000))), field = LightField(route: route)
        func sky(_ moments: [LightRideMoment]) throws -> [UInt8] {
            let timeline = LightRideTimeline(route: route, moments: moments, mode: .highlights)
            let time = timeline.shots[1].start + 1
            XCTAssertLessThan(time - (try XCTUnwrap(timeline.times[0])), 8)
            return try picture(LightRideRenderer(device: device, timeline: timeline, field: field), at: time)
        }
        // The same picture whatever was found 20 km before.
        let next = highlight(30_000, on: route)
        XCTAssertEqual(try sky([find(10_000, .castle, on: route), next]), try sky([find(10_000, .place, on: route), next]))
    }

    func testThePictureNeverFlashes() throws {
        let device = try XCTUnwrap(MTLCreateSystemDefaultDevice())
        let route = try XCTUnwrap(LightRideRoute(coordinates: ride(meters: 9_000)))
        let timeline = LightRideTimeline(route: route, moments: [find(2_000, on: route), highlight(4_500, on: route)], mode: .highlights)
        let renderer = try LightRideRenderer(device: device, timeline: timeline, field: LightField(route: route))
        for style in LightStyle.all {
            renderer.style = style
            var levels: [Double] = []
            for time in stride(from: 0.0, to: timeline.duration, by: 0.1) {
                let pixels = try picture(renderer, at: time)
                levels.append(pixels.reduce(0) { $0 + Double($1) } / Double(pixels.count) / 255)
            }
            // A flash is a pair of opposing changes of 10 % or more of the whole picture; three a second are too many.
            var turns: [Int] = [], extreme = levels[0], rising: Bool?
            for (index, level) in levels.enumerated() {
                if let isRising = rising, (level > extreme) == isRising || level == extreme { extreme = level; continue }
                if abs(level - extreme) >= 0.10 { rising = level > extreme; extreme = level; turns.append(index) }
            }
            for turn in turns { XCTAssertLessThan(turns.filter { $0 >= turn && $0 < turn + 10 }.count, 4, "\(style.id) at \(Double(turn) / 10) s") }
        }
    }

    // MARK: Controls

    func testChromeForEachMoment() {
        func shown(isFinished: Bool, isTapped: Bool = false, isVoiceOver: Bool = false) -> [Bool] {
            let chrome = LightRideChrome(isFinished: isFinished, isTapped: isTapped, isVoiceOver: isVoiceOver)
            return [chrome.showsStyles, chrome.showsSkip, chrome.showsMode, chrome.showsReplay, chrome.showsActions]
        }
        XCTAssertEqual(shown(isFinished: false), [false, false, false, false, false])
        XCTAssertEqual(shown(isFinished: false, isTapped: true), [true, true, false, false, false])
        XCTAssertEqual(shown(isFinished: false, isVoiceOver: true), [true, true, false, false, false])
        for isTapped in [false, true] {
            for isVoiceOver in [false, true] {
                XCTAssertEqual(shown(isFinished: true, isTapped: isTapped, isVoiceOver: isVoiceOver), [true, false, true, true, true])
            }
        }
    }

    @MainActor
    func testATapShowsTheControlsForAWhile() async throws {
        let tap = LightRideTap(duration: .milliseconds(400))
        tap.extend()
        XCTAssertFalse(tap.isActive, "Only a tap on the picture shows them")
        tap.toggle()
        XCTAssertTrue(tap.isActive)
        tap.toggle()
        XCTAssertFalse(tap.isActive, "A second tap hides them")

        tap.toggle()
        let start = ContinuousClock.now
        try await Task.sleep(for: .milliseconds(200))
        tap.extend()
        while tap.isActive, start.duration(to: .now) < .seconds(5) { try await Task.sleep(for: .milliseconds(10)) }
        XCTAssertFalse(tap.isActive)
        XCTAssertGreaterThanOrEqual(start.duration(to: .now), .milliseconds(600), "A style choice starts the time again")
    }

    /// Answers every map request: a style that names the tiles, and tiles without content.
    private final class EmptyMap: URLProtocol {
        override class func canInit(with request: URLRequest) -> Bool { true }
        override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
        override func startLoading() {
            guard let url = request.url, let response = HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil) else { return }
            let style = #"{"sources":{"map":{"type":"vector","tiles":["https://map.test/{z}/{x}/{y}"]}}}"#
            client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: Data(url.path == "/style" ? style.utf8 : "".utf8))
            client?.urlProtocolDidFinishLoading(self)
        }
        override func stopLoading() {}
    }

    @MainActor
    func testTheLastModeChosenPlaysFromTheStart() async throws {
        let points = ride(meters: 3_000).enumerated().map {
            ActivityTrackPoint(latitude: $1.latitude, longitude: $1.longitude, timestampMs: Double($0) * 2_000)
        }
        let detail = ActivityDetail(id: "a1", type: "ride", title: "", startedAt: "", distanceMeters: nil, durationSeconds: nil,
                                    replay: .init(activity: .init(route: points), activityResult: nil))
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [EmptyMap.self]
        let api = APIClient(baseURL: baseURL, transport: StubTransport([.init(status: 200, body: #"{"styleUrl":"https://map.test/style"}"#)]))
        let model = LightRideModel(api: api, detail: detail, session: URLSession(configuration: configuration))
        func shown() throws -> LightRideRenderer {
            guard case .loaded(let renderer) = model.state else { throw LightRideModel.Failure.map }
            return renderer
        }
        await model.load()
        let full = try shown()
        var replays = 0

        // Changed their mind while the highlights still load: the finished clip on screen starts over.
        let given = try XCTUnwrap(model.select(.highlights) { replays += 1 })
        XCTAssertEqual(replays, 0)
        XCTAssertNil(model.select(.full) { replays += 1 })
        XCTAssertEqual(replays, 1)
        XCTAssertTrue(given.isCancelled)
        await given.value
        XCTAssertEqual(model.mode, .full)
        XCTAssertTrue(try shown() === full)

        // Another clip gets a new view, which starts at the beginning by itself.
        await model.select(.highlights) { replays += 1 }?.value
        XCTAssertEqual(model.mode, .highlights)
        XCTAssertFalse(try shown() === full)
        await model.select(.full) { replays += 1 }?.value
        XCTAssertTrue(try shown() === full)
        XCTAssertEqual(replays, 1)
        model.stop()
    }

    /// Signing out takes the whole screen away while a video is being made.
    @MainActor
    func testAScreenTakenAwayIsNoLongerBusy() async throws {
        let container = AppContainer(transport: StubTransport([]), store: MemoryCredentialStore())
        let detail = ActivityDetail(id: "a1", type: "ride", title: "", startedAt: "", distanceMeters: nil, durationSeconds: nil, replay: nil)
        let window = UIWindow(windowScene: try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first))
        var hasAppeared = false
        let controller = UIHostingController(rootView: AnyView(LightRideView(detail: detail).onAppear { hasAppeared = true }.environment(container)))
        window.rootViewController = controller
        window.isHidden = false
        defer { window.isHidden = true }
        func settle(until condition: () -> Bool) async throws {
            for _ in 0..<200 where !condition() { try await Task.sleep(for: .milliseconds(10)) }
        }
        try await settle { hasAppeared }
        XCTAssertTrue(hasAppeared)
        container.overlay.open(.activity("a1"))
        container.overlay.setBusy(true, for: .activity("a1"))

        controller.rootView = AnyView(Color.black)
        try await settle { !container.overlay.isBusy }
        XCTAssertFalse(container.overlay.isBusy)
    }

    // MARK: Sharing

    private func renderer(kilometres: Double = 3) throws -> LightRideRenderer {
        let device = try XCTUnwrap(MTLCreateSystemDefaultDevice())
        let route = try XCTUnwrap(LightRideRoute(coordinates: ride(meters: kilometres * 1_000)))
        return try LightRideRenderer(device: device, timeline: LightRideTimeline(route: route, mode: .highlights), field: LightField(route: route))
    }

    private var small: LightRideExporter.Format { .init(width: 270, height: 480, rate: 6, bitsPerSecond: 1_000_000) }

    private func file(_ name: String = UUID().uuidString) -> URL { FileManager.default.temporaryDirectory.appending(path: "\(name).mp4") }

    func testExportsAVideoWithBrandAndCredits() async throws {
        let renderer = try renderer(), url = file(), duration = renderer.timeline.duration
        defer { try? FileManager.default.removeItem(at: url) }
        try await LightRideExporter.export(renderer, title: "Sunday ride", distance: "3.0 km", to: url, format: small) { _ in }

        let asset = AVURLAsset(url: url), track = try await asset.loadTracks(withMediaType: .video)[0]
        let size = try await track.load(.naturalSize), length = try await asset.load(.duration), rate = try await track.load(.nominalFrameRate)
        XCTAssertEqual(size, CGSize(width: 270, height: 480))
        XCTAssertEqual(length.seconds, duration, accuracy: 0.2)
        XCTAssertEqual(rate, 6, accuracy: 0.2)

        let generator = AVAssetImageGenerator(asset: asset)
        generator.requestedTimeToleranceBefore = CMTime(value: 1, timescale: 6)
        generator.requestedTimeToleranceAfter = CMTime(value: 1, timescale: 6)
        /// Share of bright pixels in a part of the picture, in `LightRideBranding.canvas` units.
        func bright(_ box: CGRect, at time: Double) async throws -> Double {
            let image = try await generator.image(at: CMTime(seconds: time, preferredTimescale: 600)).image
            let part = try XCTUnwrap(image.cropping(to: box.applying(.init(scaleX: 0.25, y: 0.25)).integral))
            var pixels = [UInt8](repeating: 0, count: part.width * part.height)
            let context = CGContext(data: &pixels, width: part.width, height: part.height, bitsPerComponent: 8, bytesPerRow: part.width,
                                    space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue)
            context?.draw(part, in: CGRect(x: 0, y: 0, width: part.width, height: part.height))
            return Double(pixels.filter { $0 > 110 }.count) / Double(pixels.count)
        }
        let credits = CGRect(x: 150, y: 1_810, width: 780, height: 44), corner = CGRect(x: 60, y: 90, width: 230, height: 100)
        let logo = CGRect(x: 380, y: 1_480, width: 330, height: 180), title = CGRect(x: 300, y: 240, width: 480, height: 160)
        for time in [0, duration / 2, duration - 0.2] {
            let share = try await bright(credits, at: time)
            XCTAssertGreaterThan(share, 0.08, "Map credits at \(time) s")
        }
        let during = try await bright(corner, at: 0), after = try await bright(corner, at: duration - 0.2)
        XCTAssertGreaterThan(during, 0.05, "Logo during the ride")
        XCTAssertLessThan(after, during / 2, "Gives way to the closing picture")
        let logoAtEnd = try await bright(logo, at: duration - 0.2), titleAtEnd = try await bright(title, at: duration - 0.2)
        XCTAssertGreaterThan(logoAtEnd, 0.05)
        XCTAssertGreaterThan(titleAtEnd, 0.05)
    }

    func testACancelledExportLeavesNoFile() async throws {
        let renderer = try renderer(), url = file(), format = small
        let task = Task { try await LightRideExporter.export(renderer, title: "", distance: nil, to: url, format: format) { _ in } }
        try await Task.sleep(for: .milliseconds(150))
        task.cancel()
        do { try await task.value; XCTFail("Should have stopped") } catch is CancellationError {}
        XCTAssertFalse(FileManager.default.fileExists(atPath: url.path))
    }

    func testBrandChangesFromCornerToClosing() throws {
        let timeline = try renderer().timeline
        XCTAssertEqual(LightRideBranding.visibility(at: 0, timeline: timeline), .init(corner: 1, closing: 0))
        XCTAssertEqual(LightRideBranding.visibility(at: timeline.duration - 1.5, timeline: timeline), .init(corner: 0, closing: 1))
    }

    @MainActor
    func testSharingKeepsAFinishedVideoAndCleansUp() async throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString, directoryHint: .isDirectory)
        let share = LightRideShare(folder: folder, format: .init(width: 90, height: 160, rate: 2, bitsPerSecond: 200_000))
        var clips = 0
        func start() { share.start(key: "full-neon", title: "Tour: A/B", distance: nil) { clips += 1; return try self.renderer() } }
        func finish() async throws { for _ in 0..<1_000 where share.isMaking { try await Task.sleep(for: .milliseconds(20)) } }
        // Stop and start again at once: the first one must not take the second one's file with it.
        start()
        try await Task.sleep(for: .milliseconds(100))
        share.cancel()
        XCTAssertEqual(share.state, .idle)
        start()
        XCTAssertTrue(share.isBusy)
        try await finish()
        let url = try XCTUnwrap(share.video?.url)
        XCTAssertTrue(share.isBusy, "The share sheet is up")
        XCTAssertEqual(url.lastPathComponent, "Staza - Tour AB.mp4")
        XCTAssertTrue(FileManager.default.fileExists(atPath: url.path))
        let made = clips
        share.video = nil
        XCTAssertFalse(share.isBusy)
        start()
        XCTAssertEqual(share.video?.url, url, "No second wait")
        XCTAssertEqual(clips, made)
        share.close()
        XCTAssertFalse(FileManager.default.fileExists(atPath: folder.path))
    }

    @MainActor
    func testLeavingTheAppStopsWithAMessage() async throws {
        let share = LightRideShare(folder: FileManager.default.temporaryDirectory.appending(path: UUID().uuidString))
        share.interrupt()
        XCTAssertEqual(share.state, .idle, "Nothing to stop")
        share.start(key: "a", title: "", distance: nil) { try self.renderer() }
        share.interrupt()
        XCTAssertEqual(share.state, .failed(.interrupted))
        XCTAssertFalse(share.isBusy)
        share.dismissFailure()
        share.start(key: "b", title: "", distance: nil) { throw LightRideModel.Failure.tooShort }
        for _ in 0..<500 where share.isMaking { try await Task.sleep(for: .milliseconds(10)) }
        XCTAssertEqual(share.state, .failed(.tooShort))
        XCTAssertFalse(share.isBusy)
        share.close()
    }
}
