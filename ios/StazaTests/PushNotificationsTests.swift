import SwiftUI
import UserNotifications
import XCTest
@testable import Staza

@MainActor
final class PushNotificationsTests: XCTestCase {
    /// A phone whose owner answers the question with `answer`.
    private final class Phone: PushSystem {
        var status: UNAuthorizationStatus
        var answer = true
        private(set) var asked = 0, registered = 0, unregistered = 0, settingsOpened = 0
        /// Runs while the phone looks up the permission.
        var duringLookup: () -> Void = {}

        init(_ status: UNAuthorizationStatus = .notDetermined) { self.status = status }

        func authorization() async -> UNAuthorizationStatus {
            duringLookup()
            return status
        }
        func requestAuthorization() async -> Bool {
            asked += 1
            status = answer ? .authorized : .denied
            return answer
        }
        func register() { registered += 1 }
        func unregister() { unregistered += 1 }
        func openSettings() { settingsOpened += 1 }
    }

    private struct Registration: Decodable, Equatable { let token, bundleId, locale: String }

    private let accepted = StubTransport.Stub(status: 204, body: "")
    private let token = Data([0x00, 0xAB, 0x0F, 0xFF])

    private func push(
        _ phone: Phone, _ transport: HTTPTransport = StubTransport([]), language: String = "de", isSignedIn: @escaping () -> Bool = { true }
    ) -> PushNotifications {
        PushNotifications(
            api: APIClient(baseURL: baseURL, transport: transport), system: phone, bundleId: "world.staza.app.dev",
            language: { language }, isSignedIn: isSignedIn
        )
    }

    private func container(_ phone: Phone? = nil, _ stubs: [StubTransport.Stub] = []) -> AppContainer {
        AppContainer(baseURL: baseURL, transport: StubTransport(stubs), store: MemoryCredentialStore(), pushSystem: phone ?? Phone())
    }

    private func registrations(_ transport: StubTransport) throws -> [Registration] {
        try transport.requests.map { try JSONDecoder().decode(Registration.self, from: $0.httpBody ?? Data()) }
    }

    // MARK: Permission

    func testTurnOnAsksOnceAndRegistersOnYes() async {
        let phone = Phone(), push = push(phone)
        await push.turnOn()
        XCTAssertEqual(phone.asked, 1)
        XCTAssertEqual(phone.registered, 1)
        XCTAssertEqual(push.permission, .granted)

        await push.turnOn()
        XCTAssertEqual(phone.asked, 1)
        XCTAssertEqual(phone.settingsOpened, 1, "Turning off is only possible there")
    }

    func testTurnOnDoesNotRegisterOnNo() async {
        let phone = Phone(), push = push(phone)
        phone.answer = false
        await push.turnOn()
        XCTAssertEqual(phone.registered, 0)
        XCTAssertEqual(phone.settingsOpened, 0)
        XCTAssertEqual(push.permission, .denied)
    }

    func testTurnOnOpensTheSettingsWhenDenied() async {
        let phone = Phone(.denied), push = push(phone)
        await push.turnOn()
        XCTAssertEqual(phone.asked, 0)
        XCTAssertEqual(phone.registered, 0)
        XCTAssertEqual(phone.settingsOpened, 1)
        XCTAssertEqual(push.permission, .denied)
    }

    func testRefreshRegistersOnlyWhenGrantedAndNeverAsks() async {
        for (status, permission, registered) in [
            (UNAuthorizationStatus.notDetermined, PushNotifications.Permission.notAsked, 0), (.denied, .denied, 0), (.authorized, .granted, 1)
        ] {
            let phone = Phone(status), push = push(phone)
            await push.refresh()
            XCTAssertEqual(push.permission, permission)
            XCTAssertEqual(phone.registered, registered)
            XCTAssertEqual(phone.asked, 0)
        }
    }

    // MARK: Session

    func testRefreshDoesNotRegisterWhileSignedOut() async {
        let phone = Phone(.authorized)
        await push(phone, isSignedIn: { false }).refresh()
        XCTAssertEqual(phone.registered, 0)
    }

    func testSigningOutDuringARefreshDoesNotRegister() async {
        let phone = Phone(.authorized), container = container(phone)
        container.authState.update(status: .signedIn, user: nil)
        phone.duringLookup = { container.authState.update(status: .signedOut, user: nil) }
        await container.push.refresh()
        XCTAssertEqual(phone.unregistered, 1)
        XCTAssertEqual(phone.registered, 0)
    }

    func testSigningOutUnregistersOnThePhoneWithoutNetwork() async {
        let phone = Phone(.authorized)
        let container = AppContainer(baseURL: baseURL, transport: StubTransport([]), store: MemoryCredentialStore(makeCredentials()), pushSystem: phone)
        container.authState.update(status: .signedIn, user: nil)
        await container.authService.logout(everywhere: false) // the server answers 500
        XCTAssertFalse(container.authState.isSignedIn)
        XCTAssertEqual(phone.unregistered, 1)

        // The next account on this phone.
        container.authState.update(status: .signedIn, user: nil)
        await container.push.refresh()
        XCTAssertEqual(phone.registered, 1)
    }

    // MARK: Token

    func testTokenIsSentAsLowerCaseHexWithBundleIdAndLanguage() async throws {
        for (language, locale) in [("de", "de"), ("de-AT", "de"), ("en", "en"), ("fr", "en")] {
            let transport = StubTransport([accepted])
            await push(Phone(.authorized), transport, language: language).received(token: token)
            XCTAssertEqual(transport.requests.map(\.httpMethod), ["PUT"])
            XCTAssertEqual(transport.requests.map { $0.url?.path }, ["/api/push/device"])
            XCTAssertEqual(try registrations(transport), [Registration(token: "00ab0fff", bundleId: "world.staza.app.dev", locale: locale)])
        }
    }

    func testAFailedRequestIsRepeatedByTheNextRefresh() async throws {
        let phone = Phone(.authorized), transport = StubTransport([.init(status: 500, body: "{}"), accepted]), push = push(phone, transport)
        // The phone hands out the token after each registration.
        for round in 1...2 {
            await push.refresh()
            XCTAssertEqual(phone.registered, round)
            await push.received(token: token)
        }
        XCTAssertEqual(try registrations(transport).map(\.token), ["00ab0fff", "00ab0fff"])
    }

    func testATokenAfterSigningOutIsNotSent() async {
        let transport = StubTransport([accepted])
        await push(Phone(.authorized), transport, isSignedIn: { false }).received(token: token)
        XCTAssertTrue(transport.requests.isEmpty)
    }

    // MARK: Tap

    func testATapOpensTheVideo() {
        let container = container()
        container.openNotification(userInfo: ["aps": [:] as [String: Any], "activityId": "a1"])
        XCTAssertEqual(container.overlay.current, .activity("a1"))
    }

    func testDuringAnUploadTheVideoWaitsAndTheFileIsKept() throws {
        let container = container()
        container.receive(fileURL: try makeTempFile(named: "ride.fit", bytes: [1]))
        guard case .file(let file) = container.overlay.current else { return XCTFail("expected the file") }
        container.openNotification(userInfo: ["activityId": "a1"])
        XCTAssertEqual(container.overlay.current, .file(file))
        XCTAssertEqual(container.overlay.waiting, [.activity("a1")])
        XCTAssertTrue(FileManager.default.fileExists(atPath: file.fileURL.path))
        container.overlay.close()
        XCTAssertEqual(container.overlay.current, .activity("a1"))
    }

    func testWithoutAValidActivityNothingHappens() {
        let container = container()
        for userInfo: [AnyHashable: Any] in [[:], ["activityId": 7], ["activityId": ""]] {
            container.openNotification(userInfo: userInfo)
            XCTAssertNil(container.overlay.current)
        }
    }

    func testATapBeforeTheContainerIsConnectedIsDeliveredOnce() {
        let delegate = AppDelegate(), container = container()
        delegate.opened(["activityId": "a1"])
        delegate.connect(container)
        XCTAssertEqual(container.overlay.current, .activity("a1"))

        container.overlay.close()
        delegate.connect(container)
        XCTAssertNil(container.overlay.current)

        delegate.opened(["activityId": "a2"])
        XCTAssertEqual(container.overlay.current, .activity("a2"))
    }

    /// The screens themselves: nothing over the sign-in, the video as soon as the player is signed in.
    func testATapWhileSignedOutOpensTheVideoAfterSigningIn() async throws {
        let phone = Phone(.authorized), container = container(phone)
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        let root = UIHostingController(rootView: RootView().environment(container).environment(container.authState))
        window.rootViewController = root
        window.makeKeyAndVisible()
        defer { window.isHidden = true }

        container.openNotification(userInfo: ["activityId": "a1"])
        await container.bootstrap()
        XCTAssertEqual(container.authState.status, .signedOut)
        try await Task.sleep(for: .milliseconds(500))
        XCTAssertNil(root.presentedViewController)
        XCTAssertEqual(phone.registered, 0)

        container.authState.update(status: .signedIn, user: nil)
        for _ in 0..<100 where root.presentedViewController == nil { try await Task.sleep(for: .milliseconds(50)) }
        XCTAssertNotNil(root.presentedViewController)
        for _ in 0..<100 where phone.registered == 0 { try await Task.sleep(for: .milliseconds(50)) }
        XCTAssertGreaterThan(phone.registered, 0, "Signing in registers the phone")
        XCTAssertEqual(container.overlay.current, .activity("a1"))
    }

    // MARK: In the foreground

    func testAnArrivalInTheForegroundReloadsTheScreensOnlyWhenSomethingAppeared() async {
        func list(_ ids: String...) -> StubTransport.Stub {
            .init(status: 200, body: "[" + ids.map {
                #"{"id":"\#($0)","type":"run","title":"Run","startedAt":"2026-01-02T08:00:00.000Z","distanceMeters":5000,"collectedCount":0,"isNoticed":false,"isOpened":false}"#
            }.joined(separator: ",") + "]")
        }
        let container = container(nil, [list("a1"), list("a1"), list("a2", "a1")])
        _ = await container.newActivities.load()
        await container.loadNewActivities()
        XCTAssertEqual(container.dataRevision, 0)
        await container.loadNewActivities()
        XCTAssertEqual(container.dataRevision, 1)
        XCTAssertEqual(container.newActivities.card.map(\.id), ["a2", "a1"])
    }

    // MARK: Profile

    func testProfileOffersNotificationsOnlyWhenTheSessionSaysSo() async {
        for (flag, offered) in [(#","push":true"#, true), (#","push":false"#, false), ("", false)] {
            let container = container(nil, [
                .init(status: 200, body: #"{"displayName":"Ada","distanceMeters":0,"activityCount":0,"collectedCount":0}"#),
                .init(status: 200, body: "[]"),
                .init(status: 200, body: #"{"authenticated":true,"user":{"email":"a@b.c","emailVerified":true}\#(flag)}"#)
            ])
            let model = ProfileModel(api: container.apiClient, auth: container.authService)
            await model.load()
            XCTAssertEqual(model.offersNotifications, offered)
        }
    }
}
