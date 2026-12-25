import Foundation

/// Owns native credentials. Implements `TokenProvider` for the API client and
/// publishes state through `AuthState`. It refreshes through an unauthenticated
/// client, so it never depends on the authenticated client (no cycle).
actor SessionManager: TokenProvider {
    private let store: CredentialStore
    private let refreshClient: APIClient
    private let authState: AuthState
    private var credentials: NativeCredentials?
    private var refreshTask: Task<String?, Error>?

    init(store: CredentialStore, refreshClient: APIClient, authState: AuthState) {
        self.store = store
        self.refreshClient = refreshClient
        self.authState = authState
        self.credentials = store.load()
    }

    // MARK: TokenProvider

    func accessToken() async -> String? { credentials?.accessToken }

    func refreshAfterUnauthorized(rejectedToken: String?) async throws -> String? {
        // Another request already rotated the credentials.
        if let current = credentials?.accessToken, current != rejectedToken { return current }
        if let refreshTask { return try await refreshTask.value }
        let task = Task { try await self.performRefresh() }
        refreshTask = task
        defer { refreshTask = nil }
        return try await task.value
    }

    func sessionRejected() async {
        await clearSession()
    }

    // MARK: Lifecycle

    /// Restores state at launch. Pass the authenticated API client.
    func bootstrap(using client: APIClient) async {
        guard let current = credentials else {
            await publish(.signedOut, user: nil)
            return
        }
        do {
            var session: SessionResponse = try await client.get("/api/auth/session")
            if !session.authenticated {
                // This route answers 200 also for an expired access token, so the client did not refresh.
                guard try await refreshAfterUnauthorized(rejectedToken: current.accessToken) != nil else { return }
                session = try await client.get("/api/auth/session")
            }
            if session.authenticated {
                await publish(.signedIn, user: session.user)
            } else {
                await clearSession()
            }
        } catch APIError.unauthorized {
            await clearSession()
        } catch {
            // Offline or transient failure: keep credentials and stay signed in.
            await publish(.signedIn, user: nil)
        }
    }

    /// Called by the auth flows after a successful native sign-in.
    func signIn(credentials: NativeCredentials, user: SessionUser?) async throws {
        try store.save(credentials)
        self.credentials = credentials
        await publish(.signedIn, user: user)
    }

    /// Replaces stored credentials without changing the signed-in state (e.g. after server-side rotation).
    func replaceCredentials(_ credentials: NativeCredentials) async throws {
        try store.save(credentials)
        self.credentials = credentials
    }

    func logout(using client: APIClient, everywhere: Bool = false) async {
        let _: EmptyResponse? = try? await client.post(everywhere ? "/api/auth/logout-all" : "/api/auth/logout")
        await clearSession()
    }

    // MARK: Private

    /// Ends the session only when the refresh token has expired or the server refuses it; any other error is thrown.
    private func performRefresh() async throws -> String? {
        guard let current = credentials, !current.refreshTokenIsExpired else {
            await clearSession()
            return nil
        }
        do {
            let response: RefreshResponse = try await refreshClient.post(
                "/api/auth/native/refresh",
                body: RefreshRequest(refreshToken: current.refreshToken),
                authenticated: false
            )
            // The old refresh token is used up now, so the new credentials count even if they cannot be stored.
            credentials = response.credentials
            try? store.save(response.credentials)
            return response.credentials.accessToken
        } catch APIError.unauthorized {
            await clearSession()
            return nil
        }
    }

    private func clearSession() async {
        credentials = nil
        store.clear()
        await publish(.signedOut, user: nil)
    }

    private func publish(_ status: AuthState.Status, user: SessionUser?) async {
        await MainActor.run { authState.update(status: status, user: user) }
    }
}
