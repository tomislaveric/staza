import XCTest
@testable import Staza

@MainActor
final class ActivityOverlayTests: XCTestCase {
    private func stagedFile(_ name: String) throws -> PendingFitImport {
        PendingFitImport(fileName: name, fileURL: try FitFileStaging.stage(try makeTempFile(named: name, bytes: [1])))
    }

    private func exists(_ file: PendingFitImport) -> Bool { FileManager.default.fileExists(atPath: file.fileURL.path) }

    func testOpenShowsAtOnce() {
        let overlay = ActivityOverlay()
        XCTAssertNil(overlay.current)
        overlay.open(.activity("a1"))
        XCTAssertEqual(overlay.current, .activity("a1"))
        XCTAssertTrue(overlay.waiting.isEmpty)
    }

    func testOpenReplacesAnIdleVideo() {
        let overlay = ActivityOverlay()
        overlay.open(.activity("a1"))
        overlay.open(.activity("a2"))
        XCTAssertEqual(overlay.current, .activity("a2"))
        XCTAssertTrue(overlay.waiting.isEmpty)
    }

    func testWhileBusyRoutesWaitInOrder() throws {
        let overlay = ActivityOverlay()
        let first = try stagedFile("first.fit"), second = try stagedFile("second.fit"), third = try stagedFile("third.fit")
        overlay.open(.file(first))
        overlay.open(.file(second))
        overlay.open(.activity("a9"))
        overlay.open(.file(third))
        XCTAssertEqual(overlay.current, .file(first))

        for next in [ActivityOverlay.Route.file(second), .activity("a9"), .file(third)] {
            overlay.close()
            XCTAssertEqual(overlay.current, next)
            // A file is about to upload, a video is not.
            if case .file = next { XCTAssertTrue(overlay.isBusy) } else { XCTAssertFalse(overlay.isBusy) }
        }
        overlay.close()
        XCTAssertNil(overlay.current)
    }

    func testTwoFilesBeforeTheScreenAppearsAreBothKept() throws {
        let overlay = ActivityOverlay()
        let first = try stagedFile("first.fit"), second = try stagedFile("second.fit")
        overlay.open(.file(first))
        overlay.open(.file(second))
        XCTAssertEqual(overlay.current, .file(first))
        XCTAssertEqual(overlay.waiting, [.file(second)])
        XCTAssertTrue(exists(first))
        XCTAssertTrue(exists(second))
        overlay.close()
        overlay.close()
    }

    func testTheSameRouteWaitsOnce() {
        let overlay = ActivityOverlay()
        overlay.open(.activity("a1"))
        overlay.isBusy = true
        overlay.open(.activity("a1"))
        overlay.open(.activity("a2"))
        overlay.open(.activity("a2"))
        XCTAssertEqual(overlay.waiting, [.activity("a2")])

        // Shown now, so it does not come again later.
        overlay.isBusy = false
        overlay.open(.activity("a2"))
        XCTAssertEqual(overlay.current, .activity("a2"))
        XCTAssertTrue(overlay.waiting.isEmpty)
    }

    func testAVideoBeingSharedIsNotReplaced() {
        let overlay = ActivityOverlay()
        overlay.open(.activity("a1"))
        overlay.setBusy(true, for: .activity("a1"))
        overlay.open(.activity("a2"))
        XCTAssertEqual(overlay.current, .activity("a1"))
        overlay.setBusy(false, for: .activity("a1"))
        XCTAssertFalse(overlay.isBusy)
        overlay.close()
        XCTAssertEqual(overlay.current, .activity("a2"))
    }

    func testAScreenThatLeavesDoesNotTouchTheNextRoute() throws {
        let overlay = ActivityOverlay()
        overlay.open(.activity("a1"))
        overlay.setBusy(true, for: .activity("a1"))
        let file = try stagedFile("ride.fit")
        overlay.open(.file(file))
        overlay.close()
        overlay.setBusy(false, for: .activity("a1"))
        XCTAssertTrue(overlay.isBusy, "The file uploads")
        overlay.close()
        overlay.setBusy(true, for: .activity("a1"))
        XCTAssertFalse(overlay.isBusy)
    }

    func testFinishImportTurnsTheUploadIntoTheVideo() throws {
        let overlay = ActivityOverlay()
        let file = try stagedFile("ride.fit")
        overlay.open(.file(file))
        overlay.open(.activity("a2"))
        overlay.finishImport(activityId: "a1")
        XCTAssertEqual(overlay.current, .activity("a1"))
        XCTAssertEqual(overlay.waiting, [.activity("a2")])
        XCTAssertFalse(overlay.isBusy)
        XCTAssertFalse(exists(file))
    }

    func testAFileIsNeverReplaced() throws {
        let overlay = ActivityOverlay()
        let file = try stagedFile("ride.fit")
        overlay.open(.file(file))
        overlay.open(.file(file))
        XCTAssertTrue(overlay.waiting.isEmpty)
        overlay.open(.activity("a1"))
        XCTAssertEqual(overlay.current, .file(file))
        XCTAssertEqual(overlay.waiting, [.activity("a1")])
        XCTAssertTrue(exists(file))
        overlay.close()
        XCTAssertEqual(overlay.current, .activity("a1"))
        XCTAssertFalse(exists(file))
    }

    func testClosedFileIsDiscarded() throws {
        let overlay = ActivityOverlay()
        let file = try stagedFile("ride.fit")
        overlay.open(.file(file))
        overlay.close()
        XCTAssertFalse(exists(file))
    }

    func testFileSharedDuringAnUploadGetsItsTurn() throws {
        let container = AppContainer(transport: StubTransport([]), store: MemoryCredentialStore())
        container.receive(fileURL: try makeTempFile(named: "first.fit", bytes: [1]))
        container.receive(fileURL: try makeTempFile(named: "shared.fit", bytes: [2]))
        container.overlay.finishImport(activityId: "a1")
        container.overlay.close()

        guard case .file(let file) = container.overlay.current else { return XCTFail("expected the shared file") }
        XCTAssertEqual(file.fileName, "shared.fit")
        XCTAssertEqual(try Data(contentsOf: file.fileURL), Data([2]))
        container.overlay.close()
    }
}
