import simd
import UIKit
import XCTest
@testable import Staza

final class TrailPictureTests: XCTestCase {
    /// A ride with corners at the given metres east and north, one point every 20 m, encoded like the server does.
    private func activity(_ corners: [SIMD2<Double>], id: String = "a", style: String = "neon") -> LitWorldResponse.Activity {
        var places = [corners[0]]
        for (from, to) in zip(corners, corners.dropFirst()) {
            let steps = max(1, Int(simd_distance(from, to) / 20))
            places += (1...steps).map { from + (to - from) * Double($0) / Double(steps) }
        }
        return .init(id: id, lightStyle: style, lines: [Self.encode(places.map { (49 + $0.y / 111_195, 8 + $0.x / 72_950) })], places: [])
    }

    private static func encode(_ line: [(Double, Double)]) -> String {
        var text = "", last = (0, 0)
        func add(_ difference: Int) {
            var value = difference < 0 ? ~(difference << 1) : difference << 1
            while value >= 0x20 {
                text.append(Character(UnicodeScalar(UInt8((0x20 | (value & 0x1f)) + 63))))
                value >>= 5
            }
            text.append(Character(UnicodeScalar(UInt8(value + 63))))
        }
        for place in line {
            let point = (Int((place.0 * 1e5).rounded()), Int((place.1 * 1e5).rounded()))
            add(point.0 - last.0)
            add(point.1 - last.1)
            last = point
        }
        return text
    }

    // MARK: Camera

    func testTheWholeTrailFillsItsBox() {
        let trails: [String: [SIMD2<Float>]] = [
            "long": [[-40_000, -9_000], [40_000, 12_000]], "round": [[-3_000, -3_000], [3_000, 3_000]],
            "north": [[0, -20_000], [0, 20_000]], "east": [[-20_000, 5], [20_000, 5]], "far": [[90_000, 40_000], [95_000, 42_000]],
        ]
        for framing in [TrailFraming.card, TrailFraming(aspect: 0.5, box: CGRect(x: 0.1, y: 0.3, width: 0.8, height: 0.3))] {
            for (name, line) in trails {
                let camera = TrailCamera(line: line, framing: framing)
                let corners = [line[0], line[1], SIMD2(line[0].x, line[1].y), SIMD2(line[1].x, line[0].y)].map(camera.point)
                let low = CGPoint(x: corners.map(\.x).min()!, y: corners.map(\.y).min()!), high = CGPoint(x: corners.map(\.x).max()!, y: corners.map(\.y).max()!)
                XCTAssertTrue(framing.box.insetBy(dx: -0.001, dy: -0.001).contains(CGRect(x: low.x, y: low.y, width: high.x - low.x, height: high.y - low.y)), name)
                XCTAssertEqual(max((high.x - low.x) / framing.box.width, (high.y - low.y) / framing.box.height), 1, accuracy: 0.01, name)
                XCTAssertEqual((low.y + high.y) / 2, framing.box.midY, accuracy: 0.002, name)
                XCTAssertEqual((low.x + high.x) / 2, framing.box.midX, accuracy: 0.002, name)
            }
        }
    }

    func testATinyTrailKeepsItsDistanceAndNorthIsUp() {
        let camera = TrailCamera(line: [[0, 0], [30, 30]], framing: .card)
        XCTAssertEqual(simd_distance(camera.eye, camera.target), 500, accuracy: 1)
        XCTAssertLessThan(camera.point([0, 100]).y, camera.point([0, 0]).y)
        XCTAssertGreaterThan(camera.point([100, 0]).x, camera.point([0, 0]).x)
    }

    // MARK: Track

    func testATrackHidesStartAndFinish() throws {
        let track = try XCTUnwrap(TrailTrack(activity([[0, 0], [6_000, 0], [6_000, 4_000]])))
        let line = track.lines.flatMap { $0 }
        XCTAssertEqual(track.lines.count, 1)
        XCTAssertLessThanOrEqual(line.count, 700)
        // 10 km less 500 m at either end, and a little less at the corner.
        XCTAssertEqual(zip(line, line.dropFirst()).reduce(0) { $0 + simd_distance($1.0, $1.1) }, 9_000, accuracy: 80)
        XCTAssertTrue(track.points(in: .card).joined().allSatisfy { TrailFraming.card.box.insetBy(dx: -0.01, dy: -0.01).contains($0) })
    }

    /// The server sends no points along a straight road, the video has them all.
    func testTheLineLiesOnThePictureAlsoWithoutPointsOnTheWay() throws {
        let corners: [SIMD2<Double>] = [[0, 0], [6_000, 0], [6_000, 4_000]]
        let sparse = corners.map { (49 + $0.y / 111_195, 8 + $0.x / 72_950) }
        let line = try XCTUnwrap(TrailTrack(.init(id: "a", lightStyle: "neon", lines: [Self.encode(sparse)], places: []))).points(in: .card)[0]
        let full = try XCTUnwrap(TrailTrack(activity(corners))).points(in: .card)[0]
        for (a, b) in [(line[0], full[0]), (line[line.count - 1], full[full.count - 1])] {
            XCTAssertEqual(a.x, b.x, accuracy: 0.003)
            XCTAssertEqual(a.y, b.y, accuracy: 0.003)
        }
    }

    func testNoTrackMeansNoTrail() {
        XCTAssertNil(TrailTrack(.init(id: "a", lightStyle: "neon", lines: [], places: [])))
        XCTAssertNil(TrailTrack(.init(id: "a", lightStyle: "neon", lines: ["~~~"], places: [])))
        XCTAssertNil(TrailTrack(activity([[0, 0], [900, 0]])), "All of it is hidden")
    }

    func testAPictureBelongsToStyleAndTrack() throws {
        let track = try XCTUnwrap(TrailTrack(activity([[0, 0], [6_000, 0]]))), same = try XCTUnwrap(TrailTrack(activity([[0, 0], [6_000, 0]], style: "ember")))
        let other = try XCTUnwrap(TrailTrack(activity([[0, 0], [6_000, 20]]))), another = try XCTUnwrap(TrailTrack(activity([[0, 0], [6_000, 0]], id: "b")))
        XCTAssertEqual(track.key(style: .neon), same.key(style: .neon))
        XCTAssertEqual(Set([track.key(style: .neon), track.key(style: .ember), other.key(style: .neon), another.key(style: .neon)]).count, 4)
    }

    // MARK: Cache

    private func cache(maximumBytes: Int = 1_000) -> (TrailPictureCache, URL) {
        let folder = FileManager.default.temporaryDirectory.appending(path: "trail-tests-\(UUID().uuidString)", directoryHint: .isDirectory)
        addTeardownBlock { try? FileManager.default.removeItem(at: folder) }
        return (TrailPictureCache(folder: folder, maximumBytes: maximumBytes), folder)
    }

    func testTheCacheKeepsWhatWasLookedAtLast() throws {
        let (cache, _) = cache()
        for key in ["a", "b"] {
            cache.save(Data(count: 400), as: key, session: cache.session)
            Thread.sleep(forTimeInterval: 0.02)
        }
        XCTAssertNotNil(cache.data("a"))
        cache.save(Data(count: 400), as: "c", session: cache.session)
        XCTAssertNotNil(cache.data("a"))
        XCTAssertNil(cache.data("b"))
        XCTAssertNotNil(cache.data("c"))
    }

    func testNothingIsKeptAfterClearing() {
        let (cache, folder) = cache(), session = cache.session
        cache.save(Data(count: 4), as: "a", session: session)
        cache.clear()
        cache.save(Data(count: 4), as: "b", session: session)
        XCTAssertNil(cache.data("a"))
        XCTAssertNil(cache.data("b"), "It was started for the player before")
        XCTAssertFalse(FileManager.default.fileExists(atPath: folder.path))
    }

    // MARK: Store

    /// Makes pictures only when told to.
    @MainActor
    private final class Studio {
        private(set) var started: [String] = []
        private var open: [CheckedContinuation<Void, Never>] = []

        func make(_ activity: String, _ style: LightStyle) async -> UIImage {
            started.append("\(activity) \(style.id)")
            await withCheckedContinuation { open.append($0) }
            return UIGraphicsImageRenderer(size: CGSize(width: 4, height: 4)).image { $0.fill(CGRect(x: 0, y: 0, width: 4, height: 4)) }
        }

        func finishOne() { if !open.isEmpty { open.removeFirst().resume() } }
    }

    @MainActor
    private func store(_ activities: [LitWorldResponse.Activity], _ studio: Studio) async throws -> (TrailPictures, URL) {
        let body = try JSONSerialization.data(withJSONObject: ["activities": activities.map {
            ["id": $0.id, "lightStyle": $0.lightStyle, "lines": $0.lines, "places": $0.places] as [String: Any]
        }])
        let transport = StubTransport([.init(status: 200, body: String(decoding: body, as: UTF8.self))]), (cache, folder) = cache(maximumBytes: 1_000_000)
        let pictures = TrailPictures(api: APIClient(baseURL: baseURL, transport: transport), cache: cache) { await studio.make($0, $1) }
        await pictures.load()
        return (pictures, folder)
    }

    @MainActor
    private func settle(_ condition: () -> Bool, file: StaticString = #filePath, line: UInt = #line) async throws {
        for _ in 0..<300 where !condition() { try await Task.sleep(for: .milliseconds(10)) }
        XCTAssertTrue(condition(), file: file, line: line)
    }

    private var ride: [SIMD2<Double>] { [[0, 0], [6_000, 0]] }

    @MainActor
    func testNewestTrailComesFirstAndAFailedLoadKeepsThem() async throws {
        let (pictures, _) = try await store([activity(ride, id: "old"), activity([[0, 0], [10, 0]], id: "short"), activity(ride, id: "new")], Studio())
        XCTAssertEqual(pictures.tracks?.map(\.id), ["new", "old"])
        await pictures.load()
        XCTAssertEqual(pictures.tracks?.count, 2)
        XCTAssertNil(pictures.track("short"))
    }

    @MainActor
    func testPicturesAreMadeOneAtATimeAndOnlyWhileWanted() async throws {
        let studio = Studio(), (pictures, _) = try await store(["a", "b", "c"].map { activity(ride, id: $0) }, studio)
        func ask(_ id: String) throws -> Task<UIImage?, Never> {
            let track = try XCTUnwrap(pictures.track(id))
            return Task { await pictures.picture(of: track, style: .neon) }
        }
        let first = try ask("a")
        try await settle { studio.started == ["a neon"] }
        let second = try ask("b")
        try await Task.sleep(for: .milliseconds(50))
        let third = try ask("c")
        try await Task.sleep(for: .milliseconds(50))
        XCTAssertEqual(studio.started, ["a neon"])
        second.cancel()
        let left = await second.value
        XCTAssertNil(left)
        studio.finishOne()
        try await settle { studio.started == ["a neon", "c neon"] }
        studio.finishOne()
        let pair = (await first.value, await third.value)
        XCTAssertNotNil(pair.0)
        XCTAssertNotNil(pair.1)

        // The second time it is there.
        let track = try XCTUnwrap(pictures.track("a")), again = await pictures.picture(of: track, style: .neon, mayMake: false)
        XCTAssertNotNil(again)
        XCTAssertNotNil(pictures.shownPicture(of: track, style: .neon))
        XCTAssertNil(pictures.shownPicture(of: track, style: .ember), "Another style is another picture")
        XCTAssertEqual(studio.started.count, 2)
    }

    @MainActor
    func testSigningOutLeavesNoPicture() async throws {
        let studio = Studio(), (pictures, folder) = try await store([activity(ride)], studio)
        let track = try XCTUnwrap(pictures.track("a"))
        let first = Task { await pictures.picture(of: track, style: .neon) }
        try await settle { studio.started.count == 1 }
        studio.finishOne()
        _ = await first.value
        try await settle { FileManager.default.fileExists(atPath: folder.appending(path: track.key(style: .neon) + ".heic").path) }

        // One more is on its way.
        let late = Task { await pictures.picture(of: track, style: .ember) }
        try await settle { studio.started.count == 2 }
        pictures.forget()
        XCTAssertFalse(FileManager.default.fileExists(atPath: folder.path))
        studio.finishOne()
        let picture = await late.value
        XCTAssertNil(picture)
        try await Task.sleep(for: .milliseconds(100))
        XCTAssertFalse(FileManager.default.fileExists(atPath: folder.path))
        XCTAssertNil(pictures.tracks)
        XCTAssertNil(pictures.shownPicture(of: track, style: .neon))
    }

    /// A style that names the tiles, and one answer for all tiles.
    private final class Map: URLProtocol {
        nonisolated(unsafe) static var tileStatus = 200
        override class func canInit(with request: URLRequest) -> Bool { true }
        override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
        override func startLoading() {
            let url = request.url!, isStyle = url.path == "/style"
            let response = HTTPURLResponse(url: url, statusCode: isStyle ? 200 : Self.tileStatus, httpVersion: nil, headerFields: nil)!
            client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: Data(isStyle ? #"{"sources":{"map":{"type":"vector","tiles":["https://map.test/{z}/{x}/{y}"]}}}"#.utf8 : "".utf8))
            client?.urlProtocolDidFinishLoading(self)
        }
        override func stopLoading() {}
    }

    /// A picture is kept, so it must not have holes because the map was busy.
    func testABusyMapGivesNoPictureButAnEmptyPlaceDoes() async throws {
        let points = (0..<300).map { ActivityTrackPoint(latitude: 52.5 + Double($0) * 0.0001, longitude: 13.4, timestampMs: Double($0) * 2_000) }
        let detail = ActivityDetail(id: "a", type: "ride", title: "", startedAt: "", distanceMeters: nil, durationSeconds: nil,
                                    replay: .init(activity: .init(route: points), activityResult: nil))
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [Map.self]
        func picture(_ status: Int) async -> UIImage? {
            Map.tileStatus = status
            let api = APIClient(baseURL: baseURL, transport: StubTransport([.init(status: 200, body: #"{"styleUrl":"https://map.test/style"}"#)]))
            return try? await TrailPictureMaker(api: api, session: URLSession(configuration: configuration)).picture(of: detail, style: .neon)
        }
        for status in [429, 500, 503] {
            let spoiled = await picture(status)
            XCTAssertNil(spoiled, "\(status)")
        }
        let empty = await picture(404)
        XCTAssertNotNil(empty)
    }

    @MainActor
    func testEveryAnswerIsAReasonToTryAgain() async throws {
        let answer = StubTransport.Stub(status: 200, body: #"{"activities":[]}"#), (cache, _) = cache(maximumBytes: 1_000)
        let transport = StubTransport([answer, answer, .init(status: 500, body: "{}")])
        let pictures = TrailPictures(api: APIClient(baseURL: baseURL, transport: transport), cache: cache)
        await pictures.load()
        await pictures.load()
        XCTAssertEqual(pictures.answers, 2)
        await pictures.load()
        XCTAssertEqual(pictures.answers, 2)
    }

    @MainActor
    func testAWatchedVideoNeedsNoPictureOfItsOwn() async throws {
        let studio = Studio(), body = StubTransport([]), (cache, _) = cache(maximumBytes: 1_000_000)
        let pictures = TrailPictures(api: APIClient(baseURL: baseURL, transport: body), cache: cache) { await studio.make($0, $1) }
        let image = UIGraphicsImageRenderer(size: CGSize(width: 4, height: 4)).image { _ in }
        // Seen before the list knows the activity.
        pictures.handOver(image, of: "a", style: .neon)
        let track = try XCTUnwrap(TrailTrack(activity(ride))), picture = await pictures.picture(of: track, style: .neon)
        XCTAssertNotNil(picture)
        XCTAssertTrue(studio.started.isEmpty)
    }
}
