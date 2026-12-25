import XCTest
@testable import Staza

@MainActor
final class ActivityDetailModelTests: XCTestCase {
    private struct PathTransport: HTTPTransport {
        let status: Int
        let body: String
        func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
            XCTAssertEqual(request.url!.path, "/api/activities/a1")
            return (Data(body.utf8), HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: nil, headerFields: nil)!)
        }
    }

    private let detail = #"{"id":"a1","type":"run","title":"Morning run","startedAt":"2026-01-02T08:00:00.000Z","distanceMeters":5000,"lightStyle":"neon","replay":{"activity":{"route":[{"latitude":1,"longitude":2,"timestampMs":0},{"latitude":1.1,"longitude":2,"timestampMs":9}]},"activityResult":{"events":[{"sourceId":"c1","collectible":{"name":"Old name","type":"landmark"},"latitude":1,"longitude":2,"activityTimestamp":3,"repeat":true},{"odd":1},{"sourceId":"c2","collectible":{"name":"Gotthard","type":"mountain_pass"},"latitude":4,"longitude":5,"activityTimestamp":6},{"sourceId":"c3"}],"collectibles":[{"id":"c1","name":"Castle","primaryCategory":"castle","latitude":1.5,"longitude":2.5}]}}}"#

    private func model(status: Int, body: String) -> ActivityDetailModel {
        ActivityDetailModel(api: APIClient(baseURL: baseURL, transport: PathTransport(status: status, body: body)), activityId: "a1")
    }

    func testJoinsEventsWithTheirPlaces() async {
        let model = model(status: 200, body: detail)
        await model.load()
        guard case .loaded(let detail) = model.state else { return XCTFail("expected loaded") }
        XCTAssertEqual(detail.replay?.activity?.route.count, 2)
        XCTAssertEqual(detail.finds, [
            .init(timestampMs: 3, latitude: 1.5, longitude: 2.5, name: "Castle", category: "castle", isRepeat: true),
            .init(timestampMs: 6, latitude: 4, longitude: 5, name: "Gotthard", category: "mountain_pass", isRepeat: false)
        ], "Entries that cannot be placed drop out")
    }

    func testWithoutTrackThereIsNothingToFind() async {
        let model = model(status: 200, body: #"{"id":"a1","type":"run","title":"T","startedAt":"2026-01-02T08:00:00Z"}"#)
        await model.load()
        guard case .loaded(let detail) = model.state else { return XCTFail("expected loaded") }
        XCTAssertTrue(detail.finds.isEmpty)
    }

    func testNotFoundSurfacesError() async {
        let model = model(status: 404, body: #"{"error":"Activity not found."}"#)
        await model.load()
        XCTAssertEqual(model.state, .failed("Activity not found."))
    }
}
