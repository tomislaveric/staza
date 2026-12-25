import Foundation

struct ActivityHistoryItem: Decodable, Hashable, Identifiable, Sendable {
    let id: String
    let type: String
    let title: String
    let startedAt: String
    let distanceMeters: Double?
    let durationSeconds: Double?
    let collectedCount: Int
    /// Missing means true: only what the server calls new is new.
    let isNoticed: Bool?
    let isOpened: Bool?

    var startedDate: Date? {
        let fractional = ISO8601DateFormatter()
        fractional.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return fractional.date(from: startedAt) ?? ISO8601DateFormatter().date(from: startedAt)
    }
}

struct ActivityHistorySummary: Decodable, Equatable, Sendable {
    let count: Int
    let distanceMeters: Double
    let collected: Int
}

struct ActivitiesContent: Equatable {
    let summary: ActivityHistorySummary
    /// Order is owned by the server (newest first).
    let activities: [ActivityHistoryItem]
}
