import Foundation

/// A collection event in `replay.activityResult.events`.
struct ReplayEvent: Decodable, Equatable, Sendable {
    struct Collectible: Decodable, Equatable, Sendable {
        var name: String? = nil
        var type: String? = nil
    }

    let sourceId: String
    var activityTimestamp: Double? = nil
    var value: Double? = nil
    var latitude: Double? = nil
    var longitude: Double? = nil
    var collectible: Collectible? = nil
    var repeatClaim: Bool? = nil

    var isRepeat: Bool { repeatClaim ?? false }

    private enum CodingKeys: String, CodingKey {
        case sourceId, activityTimestamp, value, latitude, longitude, collectible
        case repeatClaim = "repeat"
    }
}

/// A collectible in `replay.activityResult.collectibles`, with its place card descriptions.
struct ReplayCollectible: Decodable, Equatable, Sendable {
    let id: String
    let name: String
    var primaryCategory: String? = nil
    var elevationMeters: Double? = nil
    var latitude: Double? = nil
    var longitude: Double? = nil
    /// Wikidata descriptions by language (`en`, `de`), added by the server.
    var wikidataDescriptions: [String: String]? = nil
}

struct ReplayDistanceReward: Decodable, Equatable, Sendable {
    let distanceMeters: Double
    let xpEarned: Double
    let activityTimestampMs: Double
}

/// `replay.outcome`: the frozen result of the import, for the HUD's level bar and the result bar.
struct ReplayOutcome: Decodable, Equatable, Sendable {
    struct XP: Decodable, Equatable, Sendable {
        let total: Double
        var quests: Double = 0
        var flowlines: Double? = nil

        init(total: Double, quests: Double = 0, flowlines: Double? = nil) {
            self.total = total
            self.quests = quests
            self.flowlines = flowlines
        }

        init(from decoder: Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            total = try container.decode(Double.self, forKey: .total)
            quests = try container.decodeIfPresent(Double.self, forKey: .quests) ?? 0
            flowlines = try container.decodeIfPresent(Double.self, forKey: .flowlines)
        }

        private enum CodingKeys: String, CodingKey { case total, quests, flowlines }
    }

    struct Level: Decodable, Equatable, Sendable {
        let level: Int
        let totalXpRequired: Double
        var skillPointsAwarded: Int? = nil
    }

    struct Progression: Decodable, Equatable, Sendable {
        let previousLevel: Int
        let previousTotalXp: Double
        let levelsGained: Int
        var skillPointsEarned: Int? = nil
        let levels: [Level]
    }

    struct Counts: Decodable, Equatable, Sendable {
        var newCount: Int? = nil
        var revisitCount: Int? = nil
        var completedCount: Int? = nil
    }

    struct Quest: Decodable, Equatable, Sendable {
        let result: String
        var xp: Double? = nil
    }

    let xp: XP
    let progression: Progression
    var collectibles: Counts? = nil
    var flowlines: Counts? = nil
    var quests: [Quest]? = nil

    var questsCompleted: Int { (quests ?? []).filter { $0.result == "completed" }.count }
}

/// Decodes an array, dropping elements that fail instead of failing the whole array.
struct Lenient<Element: Decodable>: Decodable {
    let values: [Element]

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
