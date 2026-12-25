import Foundation

/// `GET /api/activities/:id`: everything the light ride shows.
struct ActivityDetail: Decodable, Equatable, Identifiable, Sendable {
    let id: String
    let type: String
    let title: String
    let startedAt: String
    let distanceMeters: Double?
    let durationSeconds: Double?
    /// Id of its `LightStyle`.
    var lightStyle: String? = nil
    /// The main one first.
    var highlights: ActivityHighlights? = nil
    let replay: Replay?

    struct Replay: Decodable, Equatable, Sendable {
        let activity: Route?
        let activityResult: Result?

        struct Route: Decodable, Equatable, Sendable {
            let route: [ActivityTrackPoint]
        }

        struct Result: Decodable, Equatable, Sendable {
            /// An odd entry drops out instead of failing the whole activity.
            var events: Lenient<ActivityEvent>? = nil
            var collectibles: Lenient<ActivityCollectible>? = nil
        }
    }

    /// Every place the activity visited, by joining its events with the places they belong to.
    /// The place's own position is better than the one of the event.
    var finds: [ActivityFind] {
        let places = Dictionary((replay?.activityResult?.collectibles?.values ?? []).map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        return (replay?.activityResult?.events?.values ?? []).compactMap { event in
            let place = places[event.sourceId]
            guard let timestamp = event.activityTimestamp, timestamp.isFinite,
                  let latitude = place?.latitude ?? event.latitude, latitude.isFinite,
                  let longitude = place?.longitude ?? event.longitude, longitude.isFinite else { return nil }
            return ActivityFind(timestampMs: timestamp, latitude: latitude, longitude: longitude,
                                name: place?.name ?? event.collectible?.name ?? event.sourceId,
                                category: place?.primaryCategory ?? event.collectible?.type, isRepeat: event.isRepeat)
        }
    }
}

struct ActivityTrackPoint: Decodable, Equatable, Sendable {
    let latitude: Double
    let longitude: Double
    let timestampMs: Double
}

/// A collection event in `replay.activityResult.events`.
struct ActivityEvent: Decodable, Equatable, Sendable {
    struct Collectible: Decodable, Equatable, Sendable {
        var name: String? = nil
        var type: String? = nil
    }

    let sourceId: String
    var activityTimestamp: Double? = nil
    var latitude: Double? = nil
    var longitude: Double? = nil
    var collectible: Collectible? = nil
    var repeatClaim: Bool? = nil

    var isRepeat: Bool { repeatClaim ?? false }

    private enum CodingKeys: String, CodingKey {
        case sourceId, activityTimestamp, latitude, longitude, collectible
        case repeatClaim = "repeat"
    }
}

/// A place in `replay.activityResult.collectibles`.
struct ActivityCollectible: Decodable, Equatable, Sendable {
    let id: String
    let name: String
    var primaryCategory: String? = nil
    var latitude: Double? = nil
    var longitude: Double? = nil
}

/// A place an activity visited, at the moment it did.
struct ActivityFind: Equatable, Sendable {
    let timestampMs: Double
    let latitude: Double
    let longitude: Double
    let name: String
    let category: String?
    let isRepeat: Bool
}

/// Decodes an array, dropping elements that fail instead of failing the whole array.
struct Lenient<Element: Decodable>: Decodable {
    let values: [Element]

    init(_ values: [Element]) { self.values = values }

    init(from decoder: Decoder) throws {
        var container = try decoder.unkeyedContainer()
        var values: [Element] = []
        while !container.isAtEnd {
            if let value = try? container.decode(Element.self) {
                values.append(value)
            } else {
                _ = try? container.decode(Skip.self)
            }
        }
        self.values = values
    }

    /// Accepts any value, so the container always moves past a bad element.
    private struct Skip: Decodable {
        init(from decoder: Decoder) throws {}
    }
}

extension Lenient: Equatable where Element: Equatable {}
extension Lenient: Sendable where Element: Sendable {}
