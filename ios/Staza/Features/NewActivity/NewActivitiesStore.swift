import Foundation
import Observation

/// Which activities are new (on the card) and which were never opened (dot). The server remembers both; what
/// happens on this device counts at once and is reported until the server has it.
@MainActor
@Observable
final class NewActivitiesStore {
    /// Not noticed, newest first.
    var card: [ActivityHistoryItem] {
        (activities ?? []).filter { $0.isNoticed == false && !noticedIds.contains($0.id) }
    }

    /// Called with the newest activity that a load brought onto the card.
    @ObservationIgnored var onNew: ((String) -> Void)?

    private let api: APIClient
    /// The last answer; nil until one arrived.
    private var activities: [ActivityHistoryItem]?
    private var noticedIds: Set<String> = []
    private var openedIds: Set<String> = []

    @ObservationIgnored private var unsentNoticed: [String] = []
    @ObservationIgnored private var unsentOpened: Set<String> = []
    /// On their way, so that a load in between does not send them a second time.
    @ObservationIgnored private var sendingNoticed: Set<String> = []
    @ObservationIgnored private var sendingOpened: Set<String> = []
    @ObservationIgnored private var startedLoads = 0
    @ObservationIgnored private var appliedLoad = 0

    init(api: APIClient) { self.api = api }

    /// True when activities appeared that the last load did not have.
    func load() async -> Bool {
        startedLoads += 1
        let load = startedLoads
        var appeared = false
        // A failed load keeps what is there, and so does an answer that a later one has overtaken.
        if let answer: [ActivityHistoryItem] = try? await api.get("/api/activities"), load > appliedLoad {
            appliedLoad = load
            if let activities { appeared = !Set(answer.map(\.id)).isSubset(of: activities.map(\.id)) }
            let shown = Set(card.map(\.id))
            activities = answer
            if let new = card.first(where: { !shown.contains($0.id) }) { onNew?(new.id) }
        }
        await sendNoticed()
        for id in unsentOpened { await sendOpened(id) }
        return appeared
    }

    func isUnopened(_ activity: ActivityHistoryItem) -> Bool {
        activity.isOpened == false && !openedIds.contains(activity.id)
    }

    func opened(_ id: String) async {
        openedIds.insert(id)
        noticedIds.insert(id)
        unsentOpened.insert(id)
        await sendOpened(id)
    }

    /// Everything on the card now; what arrives meanwhile stays new.
    func settle() async {
        let ids = card.map(\.id)
        noticedIds.formUnion(ids)
        unsentNoticed += ids
        await sendNoticed()
    }

    /// The next account on this device starts from nothing.
    func forget() {
        activities = nil
        noticedIds = []
        openedIds = []
        unsentNoticed = []
        unsentOpened = []
        // Loads still under way belong to the old account.
        appliedLoad = startedLoads
    }

    private func sendNoticed() async {
        let ids = unsentNoticed.filter { !sendingNoticed.contains($0) }
        sendingNoticed.formUnion(ids)
        defer { sendingNoticed.subtract(ids) }
        // The server takes at most 100 at once.
        for start in stride(from: 0, to: ids.count, by: 100) {
            let portion = Array(ids[start..<min(start + 100, ids.count)])
            // Gone when the session ended in between.
            guard unsentNoticed.contains(portion[0]) else { return }
            if await isSettledOnServer({ try await api.post("/api/activities/noticed", body: ["ids": portion]) }) {
                unsentNoticed.removeAll(where: Set(portion).contains)
            }
        }
    }

    private func sendOpened(_ id: String) async {
        guard unsentOpened.contains(id), sendingOpened.insert(id).inserted else { return }
        defer { sendingOpened.remove(id) }
        let allowed = CharacterSet.urlPathAllowed.subtracting(CharacterSet(charactersIn: "/"))
        let path = id.addingPercentEncoding(withAllowedCharacters: allowed) ?? id
        if await isSettledOnServer({ try await api.post("/api/activities/\(path)/opened") }) {
            unsentOpened.remove(id)
        }
    }

    /// Whether a report needs no further try. An activity the server does not know will never be accepted.
    private func isSettledOnServer(_ report: () async throws -> EmptyResponse) async -> Bool {
        do {
            _ = try await report()
            return true
        } catch APIError.server(status: 404, _, _) {
            return true
        } catch {
            return false
        }
    }
}
