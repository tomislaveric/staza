import XCTest
@testable import Staza

/// The upload together with the overlay it belongs to.
@MainActor
final class ActivityUploadTests: XCTestCase {
    private let running = StubTransport.Stub(status: 200, body: #"{"sport":"running"}"#)
    private let imported = StubTransport.Stub(status: 201, body: #"{"activity":{"id":"a1"},"inserted":true}"#)
    private let importPath = "/api/activities/import"

    private func open(_ transport: HTTPTransport) throws -> (AppContainer, ActivityUpload, URL) {
        let container = AppContainer(transport: transport, store: MemoryCredentialStore())
        container.receive(fileURL: try makeTempFile(named: "ride.fit", bytes: [1]))
        guard case .file(let file) = container.overlay.current else { throw CocoaError(.fileNoSuchFile) }
        return (container, ActivityUpload(file: file, container: container), file.fileURL)
    }

    private func exists(_ url: URL) -> Bool { FileManager.default.fileExists(atPath: url.path) }

    func testFinishedUploadBecomesTheVideo() async throws {
        let (container, upload, file) = try open(StubTransport([running, imported]))
        await upload.run { await $0.start() }?.value
        XCTAssertEqual(container.overlay.current, .activity("a1"))
        XCTAssertFalse(container.overlay.isBusy)
        XCTAssertFalse(exists(file))
    }

    func testStaysBusyUntilItIsImported() async throws {
        let (container, upload, _) = try open(StubTransport([.init(status: 200, body: "{}"), .init(status: 500, body: "{}"), imported]))
        XCTAssertTrue(container.overlay.isBusy)
        await upload.run { await $0.start() }?.value
        XCTAssertEqual(upload.state, .needsSport)
        XCTAssertTrue(container.overlay.isBusy)
        await upload.run { await $0.choose(.hiking) }?.value
        guard case .failed = upload.state else { return XCTFail("expected failed, got \(upload.state)") }
        XCTAssertTrue(container.overlay.isBusy)
        await upload.run { await $0.retry() }?.value
        XCTAssertEqual(container.overlay.current, .activity("a1"))
        XCTAssertFalse(container.overlay.isBusy)
    }

    /// At the question for the sport and at a failure.
    func testAFileThatRestsIsNotReplacedByTheNext() async throws {
        for answer in [StubTransport.Stub(status: 200, body: "{}"), .init(status: 400, body: #"{"error":"Bad FIT"}"#)] {
            let (container, upload, first) = try open(StubTransport([answer]))
            await upload.run { await $0.start() }?.value
            container.receive(fileURL: try makeTempFile(named: "next.fit", bytes: [2]))
            guard case .file(let shown) = container.overlay.current else { return XCTFail("expected the first file") }
            XCTAssertEqual(shown.fileURL, first)
            guard case .file(let next)? = container.overlay.waiting.first else { return XCTFail("expected the next file to wait") }
            XCTAssertTrue(exists(first))
            XCTAssertTrue(exists(next.fileURL))

            container.overlay.close()
            XCTAssertEqual(container.overlay.current, .file(next))
            XCTAssertFalse(exists(first))
            XCTAssertTrue(exists(next.fileURL))
            container.overlay.close()
        }
    }

    func testASecondTapDoesNotStartTheStepAgain() async throws {
        let transport = StubTransport([.init(status: 200, body: "{}"), .init(status: 500, body: "{}"), imported])
        let (container, upload, _) = try open(transport)
        await upload.run { await $0.start() }?.value

        let sport = upload.run { await $0.choose(.hiking) }
        XCTAssertNil(upload.run { await $0.choose(.running) })
        await sport?.value
        let retry = upload.run { await $0.retry() }
        XCTAssertNotNil(retry, "The step before is over")
        XCTAssertNil(upload.run { await $0.retry() })
        await retry?.value

        XCTAssertEqual(transport.requests.map { $0.url?.path }, ["/api/activities/inspect", importPath, importPath])
        XCTAssertEqual(container.overlay.current, .activity("a1"))
    }

    func testClosingWhileSendingCancels() async throws {
        let transport = GatedTransport(gatedPath: importPath, [running, imported])
        let (container, upload, file) = try open(transport)
        let work = upload.run { await $0.start() }
        while !transport.isHolding { await Task.yield() }
        container.overlay.close()
        XCTAssertEqual(work?.isCancelled, true)
        XCTAssertFalse(exists(file))
        transport.open()
        await work?.value
        XCTAssertNil(container.overlay.current)
        XCTAssertEqual(upload.state, .uploading(0))
    }

    func testClosingWhileProcessingLetsTheImportFinish() async throws {
        for answer in [imported, .init(status: 500, body: "{}")] {
            let transport = GatedTransport(gatedPath: importPath, reportsAllSent: true, [running, answer])
            let (container, upload, file) = try open(transport)
            let work = upload.run { await $0.start() }
            while !transport.isHolding || upload.state != .processing { await Task.yield() }
            container.overlay.close()
            XCTAssertNil(container.overlay.current)
            XCTAssertEqual(work?.isCancelled, false)
            XCTAssertTrue(exists(file))

            let revision = container.dataRevision
            transport.open()
            await work?.value
            XCTAssertEqual(container.dataRevision, revision + 1)
            XCTAssertNil(container.overlay.current)
            XCTAssertFalse(exists(file))
            // Nothing new on the screen while it slides away, not even an error.
            XCTAssertEqual(upload.state, .processing)
        }
    }

    func testImportFinishingAfterClosingLeavesTheNextRouteAlone() async throws {
        let transport = GatedTransport(gatedPath: importPath, reportsAllSent: true, [running, imported])
        let (container, upload, _) = try open(transport)
        let work = upload.run { await $0.start() }
        while !transport.isHolding || upload.state != .processing { await Task.yield() }
        container.receive(fileURL: try makeTempFile(named: "next.fit", bytes: [2]))
        container.overlay.close()
        transport.open()
        await work?.value

        guard case .file(let next) = container.overlay.current else { return XCTFail("expected the next file") }
        XCTAssertEqual(next.fileName, "next.fit")
        XCTAssertTrue(container.overlay.isBusy)
        XCTAssertTrue(exists(next.fileURL))
        container.overlay.close()
    }
}
