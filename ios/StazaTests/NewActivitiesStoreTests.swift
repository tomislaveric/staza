import XCTest
@testable import Staza

@MainActor
final class NewActivitiesStoreTests: XCTestCase {
    private let ok = StubTransport.Stub(status: 200, body: "{}")
    private let broken = StubTransport.Stub(status: 500, body: #"{"error":"boom"}"#)

    /// `noticed` nil leaves both fields out, as for an activity the server says nothing about.
    private func item(_ id: String, noticed: Bool? = false) -> String {
        let flags = noticed.map { #","isNoticed":\#($0),"isOpened":false"# } ?? ""
        return #"{"id":"\#(id)","type":"run","title":"Run","startedAt":"2026-01-02T08:00:00.000Z","distanceMeters":5000,"collectedCount":0\#(flags)}"#
    }

    private func list(_ items: String...) -> StubTransport.Stub {
        .init(status: 200, body: "[\(items.joined(separator: ","))]")
    }

    private func store(_ transport: HTTPTransport) -> NewActivitiesStore {
        NewActivitiesStore(api: APIClient(baseURL: baseURL, transport: transport))
    }

    private func decoded(_ items: StubTransport.Stub) throws -> [ActivityHistoryItem] {
        try JSONDecoder().decode([ActivityHistoryItem].self, from: Data(items.body.utf8))
    }

    private func paths(_ transport: StubTransport) -> [String] { transport.requests.map { $0.url!.path } }

    private func body(_ transport: StubTransport, at index: Int) -> String? {
        transport.requests[index].httpBody.map { String(decoding: $0, as: UTF8.self) }
    }

    private func wait(until condition: () -> Bool) async throws {
        for _ in 0..<200 where !condition() { try await Task.sleep(for: .milliseconds(5)) }
        XCTAssertTrue(condition())
    }

    func testCardHoldsOnlyWhatWasNotNoticed() async throws {
        let answer = list(item("a3", noticed: nil), item("a2"), item("a1"), item("a0", noticed: true))
        let store = store(StubTransport([answer]))
        _ = await store.load()
        XCTAssertEqual(store.card.map(\.id), ["a2", "a1"])
        let activities = try decoded(answer)
        XCTAssertFalse(store.isUnopened(activities[0]), "missing means opened")
        XCTAssertTrue(store.isUnopened(activities[1]))
    }

    func testOpenedLeavesCardAndDotAtOnce() async throws {
        let answer = list(item("a2"), item("a1"))
        let transport = GatedTransport(gatedPath: "/api/activities/a2/opened", [answer, ok])
        let store = store(transport)
        _ = await store.load()

        let report = Task { await store.opened("a2") }
        try await wait { transport.isHolding }
        XCTAssertEqual(store.card.map(\.id), ["a1"])
        XCTAssertFalse(store.isUnopened(try decoded(answer)[0]))

        transport.open()
        await report.value
        XCTAssertEqual(paths(transport.inner).last, "/api/activities/a2/opened")
        XCTAssertEqual(transport.inner.requests.last?.httpMethod, "POST")
    }

    func testSettleSendsOnlyWhatTheCardShowed() async throws {
        let transport = GatedTransport(
            gatedPath: "/api/activities/noticed",
            [list(item("a2"), item("a1")), list(item("a3"), item("a2"), item("a1")), ok]
        )
        let store = store(transport)
        _ = await store.load()

        let report = Task { await store.settle() }
        try await wait { transport.isHolding }
        XCTAssertTrue(store.card.isEmpty)
        let appeared = await store.load()
        XCTAssertTrue(appeared)
        XCTAssertEqual(store.card.map(\.id), ["a3"])

        transport.open()
        await report.value
        XCTAssertEqual(transport.inner.requests.count, 3, "a report on its way is not sent a second time")
        XCTAssertEqual(body(transport.inner, at: 2), #"{"ids":["a2","a1"]}"#)
    }

    func testSettledKeepsItsDot() async throws {
        let answer = list(item("a1"))
        let store = store(StubTransport([answer, ok]))
        _ = await store.load()
        await store.settle()
        XCTAssertTrue(store.card.isEmpty)
        XCTAssertTrue(store.isUnopened(try decoded(answer)[0]))
    }

    func testOpeningTheNewestOfThreeSettlesAllAndKeepsTwoDots() async throws {
        let answer = list(item("a3"), item("a2"), item("a1"))
        let transport = StubTransport([answer, ok, ok])
        let store = store(transport)
        _ = await store.load()

        // What a tap on the card does.
        let newest = try XCTUnwrap(store.card.first?.id)
        await store.settle()
        await store.opened(newest)

        XCTAssertTrue(store.card.isEmpty)
        XCTAssertEqual(try decoded(answer).map(store.isUnopened), [false, true, true])
        XCTAssertEqual(body(transport, at: 1), #"{"ids":["a3","a2","a1"]}"#)
        XCTAssertEqual(paths(transport).last, "/api/activities/a3/opened")
    }

    func testSettlingAnEmptyCardSendsNothing() async {
        let transport = StubTransport([list()])
        let store = store(transport)
        _ = await store.load()
        await store.settle()
        XCTAssertEqual(transport.requests.count, 1)
    }

    func testAFailedReportIsSentAgainWithTheNextLoad() async {
        let answer = list(item("a2"), item("a1"))
        let transport = StubTransport([
            answer,
            broken, broken,             // settle and opened
            broken, broken, broken,     // next load: the list and both reports
            answer, ok, ok,             // then both arrive
            answer
        ])
        let store = store(transport)
        _ = await store.load()
        await store.settle()
        await store.opened("a2")

        for _ in 1...3 {
            _ = await store.load()
            XCTAssertTrue(store.card.isEmpty)
        }

        let all = "/api/activities", noticed = "/api/activities/noticed", opened = "/api/activities/a2/opened"
        XCTAssertEqual(paths(transport), [all, noticed, opened, all, noticed, opened, all, noticed, opened, all])
    }

    func testAReportTheServerDoesNotKnowIsGivenUp() async {
        let transport = StubTransport([.init(status: 404, body: #"{"error":"gone"}"#), list()])
        let store = store(transport)
        await store.opened("a1")
        _ = await store.load()
        XCTAssertEqual(paths(transport), ["/api/activities/a1/opened", "/api/activities"])
    }

    func testAFullCardIsSettledInPortionsOfAHundred() async throws {
        let items = (1...101).map { item("a\($0)") }
        let transport = StubTransport([.init(status: 200, body: "[\(items.joined(separator: ","))]"), ok, ok])
        let store = store(transport)
        _ = await store.load()
        await store.settle()

        let sent = try (1...2).map { index in
            try JSONDecoder().decode([String: [String]].self, from: XCTUnwrap(transport.requests[index].httpBody))["ids"] ?? []
        }
        XCTAssertEqual(sent.map(\.count), [100, 1])
        XCTAssertEqual(sent.flatMap { $0 }, (1...101).map { "a\($0)" })
    }

    func testFirstLoadReportsNothingNew() async {
        let store = store(StubTransport([list(item("a1")), list(item("a1")), list(item("a2"), item("a1"))]))
        let first = await store.load()
        let same = await store.load()
        let more = await store.load()
        XCTAssertEqual([first, same, more], [false, false, true])
    }

    func testFailedLoadKeepsTheCard() async {
        let store = store(StubTransport([list(item("a1")), broken]))
        _ = await store.load()
        let appeared = await store.load()
        XCTAssertFalse(appeared)
        XCTAssertEqual(store.card.map(\.id), ["a1"])
    }

    func testAnOlderAnswerDoesNotOverwriteANewerOne() async throws {
        let first = FirstOnly()
        // The held request is answered last and therefore takes the second stub.
        let transport = GatedTransport(gate: { _ in first.take() }, [list(item("a2"), item("a1")), list(item("a1"))])
        let store = store(transport)

        let older = Task { await store.load() }
        try await wait { transport.isHolding }
        _ = await store.load()
        transport.open()
        let appeared = await older.value

        XCTAssertFalse(appeared)
        XCTAssertEqual(store.card.map(\.id), ["a2", "a1"])
    }

    func testTheEndOfTheSessionForgetsEverything() async throws {
        let answer = list(item("a1"))
        let transport = StubTransport([answer, broken, broken, answer])
        let container = AppContainer(baseURL: baseURL, transport: transport, store: MemoryCredentialStore())
        let store = container.newActivities
        _ = await store.load()
        await store.settle()
        await store.opened("a1")

        container.authState.update(status: .signedOut, user: nil)
        XCTAssertTrue(store.card.isEmpty)

        let appeared = await store.load() // the next account
        XCTAssertFalse(appeared)
        XCTAssertEqual(store.card.map(\.id), ["a1"])
        XCTAssertTrue(store.isUnopened(try decoded(answer)[0]))
        XCTAssertEqual(transport.requests.count, 4, "nothing of the old account is sent")
    }
}

private final class FirstOnly: @unchecked Sendable {
    private let lock = NSLock()
    private var isTaken = false
    func take() -> Bool {
        lock.withLock {
            defer { isTaken = true }
            return !isTaken
        }
    }
}
