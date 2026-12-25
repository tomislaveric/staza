import Foundation
import simd

/// Something the ride met: a Flowline, a collectible, or (when a ride has few of them) a built-up
/// place that shows the light well.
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
        case flowline(length: Float)
        case find(Shape)
        case city
    }

    var kind: Kind
    /// Ridden distance: the start line of a Flowline, the collection of a find.
    var meters: Float
    /// Where it stands.
    var place: SIMD2<Float>
    var name = ""
    /// First time for this player; repeats give way when time is short.
    var isNew = true

    var isFlowline: Bool { if case .flowline = kind { true } else { false } }
    var isFind: Bool { if case .find = kind { true } else { false } }
    /// Where the moment is over, in ridden metres.
    var endMeters: Float { if case .flowline(let length) = kind { meters + length } else { meters } }

    /// Order in which moments get their own slow scene.
    fileprivate var rank: Int {
        switch kind {
        case .flowline: isNew ? 0 : 2
        case .find: isNew ? 1 : 3
        case .city: 4
        }
    }

    /// Indices of `moments` from most to least important; earlier ones first within a rank.
    /// `mixed` lets new Flowlines and new finds take turns, so a short clip shows both.
    static func ranked(_ moments: [LightRideMoment], mixed: Bool = false) -> [Int] {
        let ranked = moments.indices.sorted { (moments[$0].rank, $0) < (moments[$1].rank, $1) }
        guard mixed else { return ranked }
        let flowlines = ranked.filter { moments[$0].rank == 0 }, finds = ranked.filter { moments[$0].rank == 1 }
        var turns: [Int] = []
        for turn in 0..<max(flowlines.count, finds.count) {
            if turn < flowlines.count { turns.append(flowlines[turn]) }
            if turn < finds.count { turns.append(finds[turn]) }
        }
        return turns + ranked.filter { moments[$0].rank > 1 }
    }
}
