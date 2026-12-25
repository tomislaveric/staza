import Foundation
import Observation
import os
import UIKit
import UserNotifications

/// What the phone does about notifications; replaced in tests.
@MainActor
protocol PushSystem {
    func authorization() async -> UNAuthorizationStatus
    func requestAuthorization() async -> Bool
    func register()
    func unregister()
    func openSettings()
}

/// Notifications about new activities: the permission, and telling the server which phone belongs to the session.
@MainActor
@Observable
final class PushNotifications {
    enum Permission { case notAsked, denied, granted }

    private struct Registration: Encodable { let token, bundleId, locale: String }

    private(set) var permission: Permission = .notAsked

    /// Never the token or what was sent.
    private static let log = Logger(subsystem: Bundle.main.bundleIdentifier ?? "Staza", category: "push")

    private let api: APIClient
    private let system: PushSystem
    private let bundleId: String
    private let language: () -> String
    private let isSignedIn: () -> Bool

    init(
        api: APIClient, system: PushSystem, bundleId: String,
        language: @escaping () -> String, isSignedIn: @escaping () -> Bool
    ) {
        self.api = api
        self.system = system
        self.bundleId = bundleId
        self.language = language
        self.isSignedIn = isSignedIn
    }

    /// On sign-in and whenever the app becomes active. Never asks for the permission.
    func refresh() async {
        permission = Self.permission(await system.authorization())
        // Each registration brings the token again, which also repeats a request that failed. The session may have ended meanwhile.
        if permission == .granted, isSignedIn() { system.register() }
    }

    /// Asks the first time; after that only the settings can change the answer.
    func turnOn() async {
        if await system.authorization() == .notDetermined {
            _ = await system.requestAuthorization()
        } else {
            system.openSettings()
        }
        await refresh()
    }

    func received(token: Data) async {
        guard isSignedIn() else { return }
        let registration = Registration(
            token: token.map { String(format: "%02x", $0) }.joined(), bundleId: bundleId,
            locale: Locale(identifier: language()).language.languageCode == .german ? "de" : "en"
        )
        do {
            let _: EmptyResponse = try await api.put("/api/push/device", body: registration)
        } catch APIError.server(let status, _, _) {
            Self.log.error("The server refused this phone: status \(status, privacy: .public)")
        } catch APIError.unauthorized {
            Self.log.error("The server refused this phone: status 401")
        } catch {
            Self.log.error("The server could not be told about this phone")
        }
    }

    /// Apple gave no token, for example because the app lacks the capability.
    func registrationFailed(_ error: Error) {
        let error = error as NSError
        Self.log.error("Apple refused the registration: \(error.domain, privacy: .public) \(error.code, privacy: .public)")
    }

    /// On the phone itself, so that notifications also end without network.
    func signedOut() { system.unregister() }

    private static func permission(_ status: UNAuthorizationStatus) -> Permission {
        switch status {
        case .notDetermined: .notAsked
        case .authorized, .provisional, .ephemeral: .granted
        case .denied: .denied
        @unknown default: .denied
        }
    }
}

struct PhonePushSystem: PushSystem {
    func authorization() async -> UNAuthorizationStatus {
        await UNUserNotificationCenter.current().notificationSettings().authorizationStatus
    }

    func requestAuthorization() async -> Bool {
        (try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound])) ?? false
    }

    func register() { UIApplication.shared.registerForRemoteNotifications() }
    func unregister() { UIApplication.shared.unregisterForRemoteNotifications() }

    func openSettings() {
        guard let url = URL(string: UIApplication.openNotificationSettingsURLString) else { return }
        UIApplication.shared.open(url)
    }
}
