import simd

/// Ear clipping for building roofs and water: an outer ring with holes becomes triangles.
enum PolygonTriangulator {
    static func signedArea(_ ring: [SIMD2<Float>]) -> Float {
        guard ring.count > 2 else { return 0 }
        var area: Float = 0
        var previous = ring[ring.count - 1]
        for point in ring {
            area += previous.x * point.y - point.x * previous.y
            previous = point
        }
        return area / 2
    }

    /// Triangle corners, counter-clockwise. Degenerate input gives fewer triangles, never a crash.
    static func triangulate(outer: [SIMD2<Float>], holes: [[SIMD2<Float>]] = []) -> [SIMD2<Float>] {
        guard outer.count > 2 else { return [] }
        var ring = signedArea(outer) < 0 ? Array(outer.reversed()) : outer
        let ordered = holes.filter { $0.count > 2 }
            .map { signedArea($0) > 0 ? Array($0.reversed()) : $0 }
            .sorted { ($0.map(\.x).max() ?? 0) > ($1.map(\.x).max() ?? 0) }
        for hole in ordered { ring = bridge(ring, hole) }
        return clip(ring)
    }

    private static func cross(_ a: SIMD2<Float>, _ b: SIMD2<Float>, _ c: SIMD2<Float>) -> Float {
        (b.x - a.x) * (c.y - a.y) - (b.y - a.y) * (c.x - a.x)
    }

    private static func contains(_ a: SIMD2<Float>, _ b: SIMD2<Float>, _ c: SIMD2<Float>, _ p: SIMD2<Float>) -> Bool {
        cross(a, b, p) >= 0 && cross(b, c, p) >= 0 && cross(c, a, p) >= 0
    }

    /// Joins a hole to the ring with a two-way cut from the hole's rightmost point.
    private static func bridge(_ ring: [SIMD2<Float>], _ hole: [SIMD2<Float>]) -> [SIMD2<Float>] {
        guard let start = hole.indices.max(by: { hole[$0].x < hole[$1].x }) else { return ring }
        let origin = hole[start]
        var hitX = Float.infinity, candidate: Int?
        for index in ring.indices {
            let a = ring[index], b = ring[(index + 1) % ring.count]
            guard (a.y <= origin.y && b.y >= origin.y) || (b.y <= origin.y && a.y >= origin.y), a.y != b.y else { continue }
            let x = a.x + (origin.y - a.y) / (b.y - a.y) * (b.x - a.x)
            if x >= origin.x, x < hitX {
                hitX = x
                candidate = a.x > b.x ? index : (index + 1) % ring.count
            }
        }
        guard var target = candidate else { return ring }
        // A corner inside the triangle (origin, hit, target) would cross the cut: take the flattest one.
        let hit = SIMD2(hitX, origin.y), corner = ring[target]
        var best = Float.infinity
        for index in ring.indices where ring[index] != corner {
            let p = ring[index]
            guard contains(origin, hit, corner, p) || contains(origin, corner, hit, p), p.x > origin.x else { continue }
            let slope = abs(p.y - origin.y) / (p.x - origin.x)
            if slope < best {
                best = slope
                target = index
            }
        }
        var joined = Array(ring[0...target])
        joined += hole[start...]
        joined += hole[...start]
        joined += ring[target...]
        return joined
    }

    private static func clip(_ ring: [SIMD2<Float>]) -> [SIMD2<Float>] {
        let count = ring.count
        var next = (0..<count).map { ($0 + 1) % count }
        var previous = (0..<count).map { ($0 + count - 1) % count }
        var triangles: [SIMD2<Float>] = []
        triangles.reserveCapacity((count - 2) * 3)
        var remaining = count, current = 0, misses = 0
        while remaining > 2, misses <= remaining {
            let before = previous[current], after = next[current]
            let a = ring[before], b = ring[current], c = ring[after]
            let area = cross(a, b, c)
            var isEar = area > 0
            if isEar {
                var probe = next[after]
                while probe != before {
                    let p = ring[probe]
                    if p != a, p != b, p != c, contains(a, b, c, p) {
                        isEar = false
                        break
                    }
                    probe = next[probe]
                }
            }
            if isEar || area == 0 {
                if isEar { triangles += [a, b, c] }
                next[before] = after
                previous[after] = before
                remaining -= 1
                misses = 0
                current = next[after]
            } else {
                misses += 1
                current = after
            }
        }
        return triangles
    }
}
