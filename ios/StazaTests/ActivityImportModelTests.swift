import XCTest
@testable import Staza

@MainActor
final class ActivityImportModelTests: XCTestCase {
    private let imported = StubTransport.Stub(status: 201, body: #"{"activity":{"id":"a1"},"inserted":true}"#)
    private let importPath = "/api/activities/import"

    private func model(_ transport: HTTPTransport, bytes: [UInt8] = [1]) throws -> ActivityImportModel {
        let file = PendingFitImport(fileName: "ride.fit", fileURL: try makeTempFile(named: "ride.fit", bytes: bytes))
        return ActivityImportModel(api: APIClient(baseURL: baseURL, transport: transport), file: file)
    }

    private func imports(_ transport: StubTransport) -> [URLRequest] { transport.requests.filter { $0.url?.path == importPath } }

    private func text(_ request: URLRequest) -> String { String(decoding: request.httpBody ?? Data(), as: UTF8.self) }

    func testKnownSportUploadsWithoutAQuestion() async throws {
        let transport = StubTransport([.init(status: 200, body: #"{"sport":"running"}"#), imported])
        let model = try model(transport, bytes: [0xF1, 0x7E, 0x55])
        XCTAssertEqual(model.state, .inspecting)
        await model.start()

        XCTAssertEqual(model.state, .imported("a1"))
        XCTAssertEqual(transport.requests.map { $0.url?.path }, ["/api/activities/inspect", importPath])
        let request = transport.requests[1]
        XCTAssertNotNil(request.value(forHTTPHeaderField: "Idempotency-Key"))
        XCTAssertTrue(request.value(forHTTPHeaderField: "Content-Type")?.hasPrefix("multipart/form-data") == true)
        XCTAssertTrue(text(request).contains("name=\"sport\"\r\n\r\nrunning\r\n"))
        XCTAssertTrue(text(request).contains("filename=\"ride.fit\""))
        XCTAssertNotNil(request.httpBody?.range(of: Data([0xF1, 0x7E, 0x55])))
    }

    func testUnknownSportAsksBeforeUploading() async throws {
        let transport = StubTransport([.init(status: 200, body: "{}"), imported])
        let model = try model(transport)
        await model.start()
        XCTAssertEqual(model.state, .needsSport)
        XCTAssertTrue(imports(transport).isEmpty)

        await model.choose(.hiking)
        XCTAssertEqual(model.state, .imported("a1"))
        XCTAssertEqual(imports(transport).count, 1)
        XCTAssertTrue(text(imports(transport)[0]).contains("name=\"sport\"\r\n\r\nhiking\r\n"))
    }

    func testUnreadableFileFailsWithTheServersReason() async throws {
        let transport = StubTransport([.init(status: 400, body: #"{"error":"Bad FIT"}"#)])
        let model = try model(transport)
        await model.start()
        XCTAssertEqual(model.state, .failed("Bad FIT"))
        XCTAssertTrue(imports(transport).isEmpty)
    }

    func testRetryKeepsKeyAndSport() async throws {
        let transport = StubTransport([.init(status: 200, body: "{}"), .init(status: 500, body: #"{"error":"Down"}"#), imported])
        let model = try model(transport)
        await model.start()
        await model.choose(.hiking)
        XCTAssertEqual(model.state, .failed("Down"))
        await model.retry()

        XCTAssertEqual(model.state, .imported("a1"))
        let requests = imports(transport)
        XCTAssertEqual(requests.count, 2)
        XCTAssertNotNil(requests[0].value(forHTTPHeaderField: "Idempotency-Key"))
        XCTAssertEqual(requests[0].value(forHTTPHeaderField: "Idempotency-Key"), requests[1].value(forHTTPHeaderField: "Idempotency-Key"))
        XCTAssertTrue(requests.allSatisfy { text($0).contains("name=\"sport\"\r\n\r\nhiking\r\n") })
    }

    func testRetryAfterAFailedInspectionInspectsAgain() async throws {
        let transport = StubTransport([.init(status: 500, body: "{}"), .init(status: 200, body: #"{"sport":"cycling"}"#), imported])
        let model = try model(transport)
        await model.start()
        await model.retry()
        XCTAssertEqual(model.state, .imported("a1"))
        XCTAssertEqual(transport.requests.map { $0.url?.path }, ["/api/activities/inspect", "/api/activities/inspect", importPath])
    }

    func testCancelledUploadNeitherFailsNorFinishes() async throws {
        for answer in [imported, .init(status: 500, body: "{}")] {
            let transport = GatedTransport(gatedPath: importPath, [.init(status: 200, body: #"{"sport":"running"}"#), answer])
            let model = try model(transport)
            let upload = Task { await model.start() }
            while !transport.isHolding { await Task.yield() }
            upload.cancel()
            transport.open()
            await upload.value
            XCTAssertEqual(model.state, .uploading(0))
        }
    }

    func testCancelledInspectionDoesNotUpload() async throws {
        let transport = GatedTransport(gatedPath: "/api/activities/inspect", [.init(status: 200, body: #"{"sport":"running"}"#), imported])
        let model = try model(transport)
        let upload = Task { await model.start() }
        while !transport.isHolding { await Task.yield() }
        upload.cancel()
        transport.open()
        await upload.value
        XCTAssertEqual(model.state, .inspecting)
        XCTAssertTrue(imports(transport.inner).isEmpty)
    }
}
