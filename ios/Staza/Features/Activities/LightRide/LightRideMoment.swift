import Foundation
import simd

/// Something worth slowing down for: a personal highlight, a collectible, or (when a ride has few of
/// them) a built-up place that shows the light well.
struct LightRideMoment: Equatable {
    /// The light shape of a collectible. Raw values are only used to pick a point cloud.
    enum Shape: Int, CaseIterable {
        case peak, pass, castle, viewpoint, waterfall, place

        init(category: String?) {
            switch category {
            case "peak": self = .peak
            case "mountain_pass", "pass": self = .pass
            case "castle": self = .castle
            case "viewpoint": self = .viewpoint
            case "waterfall": self = .waterfall
            default: self = .place
            }
        }
    }

    enum Kind: Equatable {
        /// A milestone, a record or a best stretch, with a gate where it happened or began.
        case highlight(length: Float)
        case find(Shape)
        case city
    }

    var kind: Kind
    /// Ridden distance: the gate of a highlight, the collection of a find.
    var meters: Float
    /// Where it stands.
    var place: SIMD2<Float>
    var name = ""
    /// Large in the gate of a highlight.
    var word = ""
    /// Place in the server's order; 0 is the main highlight.
    var order = 0
    /// First time for this player; repeats give way when time is short.
    var isNew = true

    var isHighlight: Bool { if case .highlight = kind { true } else { false } }
    /// The one that is celebrated in a big way.
    var isMain: Bool { isHighlight && order == 0 }
    var isFind: Bool { if case .find = kind { true } else { false } }
    /// Where the moment is over, in ridden metres.
    var endMeters: Float { if case .highlight(let length) = kind { meters + length } else { meters } }
    /// A long stretch glows as a whole, but only its beginning is told slowly.
    static let sceneMeters: Float = 1_200
    var sceneLength: Float { min(endMeters - meters, Self.sceneMeters) }

    /// Order in which moments get their own slow scene.
    fileprivate var rank: Int {
        switch kind {
        case .highlight: isMain ? 0 : 1
        case .find: isNew ? 2 : 3
        case .city: 4
        }
    }

    /// Indices of `moments` from most to least important; earlier ones first within a rank.
    /// `mixed` lets highlights and new finds take turns, so a short clip shows both.
    static func ranked(_ moments: [LightRideMoment], mixed: Bool = false) -> [Int] {
        let ranked = moments.indices.sorted { (moments[$0].rank, moments[$0].order, $0) < (moments[$1].rank, moments[$1].order, $1) }
        guard mixed else { return ranked }
        let highlights = ranked.filter { moments[$0].isHighlight }, finds = ranked.filter { moments[$0].rank == 2 }
        var turns: [Int] = []
        for turn in 0..<max(highlights.count, finds.count) {
            if turn < highlights.count { turns.append(highlights[turn]) }
            if turn < finds.count { turns.append(finds[turn]) }
        }
        return turns + ranked.filter { moments[$0].rank > 2 }
    }
}
