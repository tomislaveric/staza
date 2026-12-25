import Foundation
import Observation

/// Remembers the light style of each ride on the server. Fast changes are sent one after the other
/// and only the last one counts.
@MainActor
@Observable
final class LightStyleStore {
    private struct Body: Codable { let lightStyle: String }

    private let api: APIClient
    /// Chosen since the ride was loaded, so an open screen does not go back to the old style.
    private var chosen: [String: String] = [:]
    @ObservationIgnored private var waiting: [String: String] = [:]
    @ObservationIgnored private var sending: [String: Task<Void, Never>] = [:]
    @ObservationIgnored private var hasUnseenChange = false
    /// Rides whose last choice could not be saved.
    private(set) var unsaved: Set<String> = []

    init(api: APIClient) { self.api = api }

    func style(of activity: String, saved: String?) -> LightStyle { .named(chosen[activity] ?? saved ?? "") }

    func choose(_ style: LightStyle, for activity: String) {
        chosen[activity] = style.id
        waiting[activity] = style.id
        unsaved.remove(activity)
        guard sending[activity] == nil else { return }
        sending[activity] = Task {
            while let next = waiting.removeValue(forKey: activity) {
                do {
                    let _: Body = try await api.post("/api/activities/\(activity)/light-style", body: Body(lightStyle: next))
                    hasUnseenChange = true
                } catch where waiting[activity] == nil {
                    unsaved.insert(activity)
                } catch {}
            }
            sending[activity] = nil
        }
    }

    /// Waits until everything is saved. True when that changed anything since the last time.
    func finish() async -> Bool {
        for task in sending.values { await task.value }
        defer { hasUnseenChange = false }
        return hasUnseenChange
    }
}
