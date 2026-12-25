import Foundation

struct ActivityDetailEvent: Decodable, Equatable, Identifiable, Sendable {
    let id: String
    let collectible: Collectible
    let value: Double
    let latitude: Double?
    let longitude: Double?
    let activityTimestamp: Double?
    let repeatClaim: Bool?
    var collectibleCategory: String? = nil

    struct Collectible: Decodable, Equatable, Sendable {
        let name: String
        let type: String
    }

    private enum CodingKeys: String, CodingKey {
        case id, collectible, value, latitude, longitude, activityTimestamp, collectibleCategory
        case repeatClaim = "repeat"
    }

    var isRepeat: Bool { repeatClaim ?? false }
    /// Map category: the stored collectible category, else the collectible type (e.g. `mountain_pass`).
    var category: String { collectibleCategory ?? collectible.type }
}

struct ActivityNearMiss: Decodable, Equatable, Identifiable, Sendable {
    let collectibleId: String
    let name: String
    let value: Double
    let minimumDistanceMeters: Double

    var id: String { collectibleId }
}

/// `GET /api/activities/:id`. Replay internals are decoded only as far as the
/// near-miss list; the Replay tab is built in its own feature.
struct ActivityDetail: Decodable, Equatable, Identifiable, Sendable {
    let id: String
    let type: String
    let title: String
    let startedAt: String
    let distanceMeters: Double?
    let durationSeconds: Double?
    let xpEarned: Double
    let collectedCount: Int
    let revisitCount: Int?
    let flowlineCount: Int
    var hasVideo: Bool? = nil
    /// Id of its `LightStyle`; missing from older servers.
    var lightStyle: String? = nil
    /// The main one first; missing from older servers.
    var highlights: ActivityHighlights? = nil
    let events: [ActivityDetailEvent]
    let replay: Replay?

    struct Replay: Decodable, Equatable, Sendable {
        let activity: Route?
        let activityResult: Result?
        /// The frozen "what changed" of the import; missing on older rides.
        var outcome: ReplayOutcome? = nil

        init(activity: Route?, activityResult: Result?, outcome: ReplayOutcome? = nil) {
            self.activity = activity
            self.activityResult = activityResult
            self.outcome = outcome
        }

        init(from decoder: Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            activity = try container.decodeIfPresent(Route.self, forKey: .activity)
            activityResult = try container.decodeIfPresent(Result.self, forKey: .activityResult)
            // Presentation only: a malformed outcome falls back to the activity's own totals.
            outcome = try? container.decodeIfPresent(ReplayOutcome.self, forKey: .outcome)
        }

        private enum CodingKeys: String, CodingKey { case activity, activityResult, outcome }

        struct Route: Decodable, Equatable, Sendable {
            let route: [ReplayTrackPoint]
            var startedAt: Double? = nil
            var endedAt: Double? = nil
        }

        struct Result: Decodable, Equatable, Sendable {
            let nearMisses: [ActivityNearMiss]?
            let fartlekCompletions: [ReplayFlowline]?
            var duration: Double? = nil
            var distance: Double? = nil
            var totalPoints: Double? = nil
            var baseXp: Double? = nil
            var distanceXp: Double? = nil
            var distanceXpRewards: [ReplayDistanceReward]? = nil
            var events: [ReplayEvent]? = nil
            var collectibles: [ReplayCollectible]? = nil

            init(nearMisses: [ActivityNearMiss]?, fartlekCompletions: [ReplayFlowline]?) {
                self.nearMisses = nearMisses
                self.fartlekCompletions = fartlekCompletions
            }

            init(from decoder: Decoder) throws {
                let container = try decoder.container(keyedBy: CodingKeys.self)
                nearMisses = try container.decodeIfPresent([ActivityNearMiss].self, forKey: .nearMisses)
                fartlekCompletions = try container.decodeIfPresent([ReplayFlowline].self, forKey: .fartlekCompletions)
                // The replay-only fields never fail the whole detail: an odd entry drops out.
                duration = try? container.decodeIfPresent(Double.self, forKey: .duration)
                distance = try? container.decodeIfPresent(Double.self, forKey: .distance)
                totalPoints = try? container.decodeIfPresent(Double.self, forKey: .totalPoints)
                baseXp = try? container.decodeIfPresent(Double.self, forKey: .baseXp)
                distanceXp = try? container.decodeIfPresent(Double.self, forKey: .distanceXp)
                distanceXpRewards = try? container.decodeIfPresent(Lenient<ReplayDistanceReward>.self, forKey: .distanceXpRewards)?.values
                events = try? container.decodeIfPresent(Lenient<ReplayEvent>.self, forKey: .events)?.values
                collectibles = try? container.decodeIfPresent(Lenient<ReplayCollectible>.self, forKey: .collectibles)?.values
            }

            private enum CodingKeys: String, CodingKey {
                case nearMisses, fartlekCompletions, duration, distance, totalPoints, baseXp, distanceXp
                case distanceXpRewards, events, collectibles
            }
        }
    }

    var nearMisses: [ActivityNearMiss] { replay?.activityResult?.nearMisses ?? [] }

    var startedDate: Date? {
        let fractional = ISO8601DateFormatter()
        fractional.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return fractional.date(from: startedAt) ?? ISO8601DateFormatter().date(from: startedAt)
    }
}
