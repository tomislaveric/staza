import Foundation
import Observation

struct PendingFitImport: Hashable, Sendable {
    let id = UUID()
    let fileName: String
    let fileURL: URL
}

/// Composition root. The refresh client is unauthenticated and the main client
/// is authenticated by the session manager, which keeps the two from forming a
/// dependency cycle.
@MainActor
@Observable
final class AppContainer {
    let authState = AuthState()
    let apiClient: APIClient
    let sessionManager: SessionManager
    let authService: AuthService
    /// The one full screen for new files and videos.
    let overlay = ActivityOverlay()
    /// The ride the lit world should show; nil for the newest.
    var litWorldFocus: String?
    let lightStyles: LightStyleStore
    let newActivities: NewActivitiesStore
    /// Bumped whenever player data changes (import, light style, reset) so tabs can reload.
    private(set) var dataRevision = 0

    init(
        baseURL: URL = APIEnvironment.resolvedBaseURL(),
        transport: HTTPTransport = URLSession.shared,
        store: CredentialStore = KeychainCredentialStore(),
        passkeys: PasskeyAuthorizing? = nil
    ) {
        let refreshClient = APIClient(baseURL: baseURL, transport: transport)
        let manager = SessionManager(store: store, refreshClient: refreshClient, authState: authState)
        sessionManager = manager
        let client = APIClient(baseURL: baseURL, transport: transport, tokenProvider: manager)
        apiClient = client
        lightStyles = LightStyleStore(api: client)
        let newActivities = NewActivitiesStore(api: client)
        self.newActivities = newActivities
        authState.onSignedOut = { newActivities.forget() }
        authService = AuthService(api: client, session: manager, passkeys: passkeys ?? SystemPasskeyAuthorizer())
    }

    /// A .fit handed to the app from the share sheet / "Open in".
    func receive(fileURL url: URL) {
        guard url.pathExtension.lowercased() == "fit" else { return }
        guard let staged = try? FitFileStaging.stage(url) else { return }
        overlay.open(.file(PendingFitImport(fileName: url.lastPathComponent, fileURL: staged)))
    }

    func playerDataChanged() {
        dataRevision += 1
    }

    func bootstrap() async {
        await sessionManager.bootstrap(using: apiClient)
    }
}
