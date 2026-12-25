import Foundation
import simd

/// Collectibles as points of light: x across, y deep, z up, about 1 high; w is the brightness.
enum LightRideShapes {
    static func points(_ shape: LightRideMoment.Shape) -> [SIMD4<Float>] {
        var pen = Pen()
        switch shape {
        case .peak: peak(&pen)
        case .pass: pass(&pen)
        case .castle: castle(&pen)
        case .viewpoint: viewpoint(&pen)
        case .waterfall: waterfall(&pen)
        case .place: place(&pen)
        }
        return pen.points
    }

    /// Sets points along lines and over faces, evenly and always the same way.
    private struct Pen {
        var points: [SIMD4<Float>] = []
        private var count: UInt32 = 0

        mutating func random() -> Float {
            count &+= 1
            var value = count &* 0x9E37_79B9
            value = (value ^ (value >> 16)) &* 0x85EB_CA6B
            value = (value ^ (value >> 13)) &* 0xC2B2_AE35
            return Float((value ^ (value >> 16)) >> 8) / Float(1 << 24)
        }

        mutating func line(_ a: SIMD3<Float>, _ b: SIMD3<Float>, _ bright: Float = 1, gap: Float = 0.022) {
            let steps = max(1, Int((simd_distance(a, b) / gap).rounded()))
            for index in 0...steps { points.append(SIMD4(a + (b - a) * (Float(index) / Float(steps)), bright)) }
        }

        mutating func path(_ corners: [SIMD3<Float>], _ bright: Float = 1, gap: Float = 0.022) {
            for (a, b) in zip(corners, corners.dropFirst()) { line(a, b, bright, gap: gap) }
        }

        mutating func circle(_ center: SIMD3<Float>, _ radius: Float, _ bright: Float = 1, count: Int = 36) {
            for index in 0..<count {
                let angle = Float(index) / Float(count) * 2 * .pi
                points.append(SIMD4(center + SIMD3(cos(angle) * radius, sin(angle) * radius, 0), bright))
            }
        }

        mutating func face(_ a: SIMD3<Float>, _ b: SIMD3<Float>, _ c: SIMD3<Float>, count: Int, _ bright: Float = 0.3) {
            for _ in 0..<count {
                var u = random(), v = random()
                if u + v > 1 { (u, v) = (1 - u, 1 - v) }
                points.append(SIMD4(a + (b - a) * u + (c - a) * v, bright))
            }
        }
    }

    /// A mountain as layered skylines, the way it stands before the rider: jagged ridge, snow line,
    /// light rock below. `corners` run from left to right, x and z.
    private static func mountain(_ pen: inout Pen, _ corners: [SIMD2<Float>], depth: Float, bright: Float, faces: Int, snow: Float? = nil) {
        // Breaks each slope into smaller steps, so the ridge looks like rock.
        var ridge = corners
        for round in 0..<3 {
            var next: [SIMD2<Float>] = []
            for (a, b) in zip(ridge, ridge.dropFirst()) {
                let slope = b - a, off = (pen.random() - 0.5) * 0.26 / Float(round + 1) * simd_length(slope)
                next += [a, (a + b) / 2 + SIMD2(-slope.y, slope.x) / max(0.001, simd_length(slope)) * off]
            }
            ridge = next + [corners[corners.count - 1]]
        }
        func height(_ x: Float) -> Float {
            for (a, b) in zip(ridge, ridge.dropFirst()) where x >= min(a.x, b.x) && x <= max(a.x, b.x) && a.x != b.x { return a.y + (b.y - a.y) * (x - a.x) / (b.x - a.x) }
            return 0
        }
        pen.path(ridge.map { [$0.x, depth, max(0, $0.y)] }, bright, gap: 0.013)
        let left = corners[0].x, right = corners[corners.count - 1].x
        for _ in 0..<faces {
            let x = left + (right - left) * pen.random(), top = height(x), fall = pow(pen.random(), 1.3)
            // More light near the ridge, a dark foot.
            pen.points.append(SIMD4(x, depth - 0.16 * fall, top * (1 - fall), 0.5 * (1 - fall) + 0.1))
        }
        guard let snow else { return }
        var line: [SIMD3<Float>] = [], x = left, isDown = false
        while x < right {
            let top = height(x)
            if top > snow { line.append([x, depth - 0.03, min(top, snow + (isDown ? -0.07 : 0.07) * (0.6 + pen.random()))]) }
            isDown.toggle()
            x += 0.045
        }
        pen.path(line, 0.9, gap: 0.016)
        for _ in 0..<faces / 2 {
            let x = left + (right - left) * pen.random(), top = height(x)
            if top > snow { pen.points.append(SIMD4(x, depth - 0.02, snow + (top - snow) * pen.random(), 0.8)) }
        }
    }

    private static func peak(_ pen: inout Pen) {
        mountain(&pen, [[-1.0, 0], [-0.62, 0.42], [-0.44, 0.34], [-0.05, 0.10]], depth: 0.25, bright: 0.6, faces: 130)
        mountain(&pen, [[0.05, 0.10], [0.46, 0.40], [0.60, 0.33], [1.0, 0]], depth: 0.20, bright: 0.6, faces: 130)
        mountain(&pen, [[-0.72, 0], [-0.30, 0.52], [-0.20, 0.50], [0, 0.92], [0.15, 0.66], [0.27, 0.60], [0.74, 0]], depth: 0, bright: 1.3, faces: 380, snow: 0.60)
        pen.line([0, 0, 0.92], [0, 0, 1.10], 1.5, gap: 0.014)
        pen.line([-0.055, 0, 1.045], [0.055, 0, 1.045], 1.5, gap: 0.014)
    }

    private static func pass(_ pen: inout Pen) {
        mountain(&pen, [[-1.15, 0], [-0.66, 0.84], [-0.52, 0.70], [-0.10, 0.44], [0.0, 0.42]], depth: 0.12, bright: 1.1, faces: 230, snow: 0.58)
        mountain(&pen, [[0.0, 0.42], [0.12, 0.46], [0.50, 0.80], [0.64, 0.98], [1.15, 0]], depth: 0.12, bright: 1.1, faces: 230, snow: 0.64)
        // The road winds up to the saddle between them.
        var road: [SIMD3<Float>] = []
        for index in 0...160 {
            let t = Float(index) / 160, swing = asin(sin(t * 7 * .pi)) / (.pi / 2)
            road.append([swing * (0.36 - 0.29 * t), -0.55 + 0.66 * t, 0.02 + 0.41 * t])
        }
        pen.path(road, 1.6, gap: 0.013)
        // The sign at the top.
        pen.line([0.09, 0.12, 0.43], [0.09, 0.12, 0.60], 1.3, gap: 0.014)
        pen.path([[0.0, 0.12, 0.60], [0.18, 0.12, 0.60], [0.18, 0.12, 0.69], [0.0, 0.12, 0.69], [0.0, 0.12, 0.60]], 1.5, gap: 0.014)
    }

    private static func tower(_ pen: inout Pen, at x: Float, _ y: Float, radius: Float, height: Float, roof: Float) {
        for index in 0..<8 {
            let angle = Float(index) / 8 * 2 * .pi, foot = SIMD3(x + cos(angle) * radius, y + sin(angle) * radius, 0)
            pen.line(foot, foot + SIMD3(0, 0, height), index % 2 == 0 ? 0.7 : 0.35, gap: 0.03)
            if roof > 0 { pen.line(foot + SIMD3(0, 0, height), [x, y, height + roof], 0.8, gap: 0.024) }
        }
        for level in stride(from: Float(0), through: height, by: height / 3) { pen.circle([x, y, level], radius, 0.55, count: 26) }
        if roof > 0 {
            pen.circle([x, y, height], radius * 1.18, 1.1, count: 34)
            pen.line([x, y, height + roof], [x, y, height + roof + 0.09], 1.4, gap: 0.012)
        } else {
            battlement(&pen, (0...8).map { let a = Float($0) / 8 * 2 * .pi; return [x + cos(a) * radius * 1.12, y + sin(a) * radius * 1.12, height] })
        }
        // A lit window.
        pen.line([x, y - radius, height * 0.62], [x, y - radius, height * 0.74], 1.2, gap: 0.02)
    }

    private static func battlement(_ pen: inout Pen, _ corners: [SIMD3<Float>]) {
        for (a, b) in zip(corners, corners.dropFirst()) {
            let teeth = max(1, Int(simd_distance(a, b) / 0.075))
            for tooth in 0..<teeth {
                let from = a + (b - a) * (Float(tooth) / Float(teeth)), middle = a + (b - a) * ((Float(tooth) + 0.5) / Float(teeth))
                let to = a + (b - a) * (Float(tooth + 1) / Float(teeth)), up = SIMD3<Float>(0, 0, 0.045)
                pen.path([from + up, middle + up, middle, to, to + up], 1.1, gap: 0.018)
            }
        }
    }

    private static func castle(_ pen: inout Pen) {
        let front: Float = -0.30, back: Float = 0.34, side: Float = 0.62, wall: Float = 0.30
        let corners: [SIMD3<Float>] = [[-side, front, 0], [side, front, 0], [side, back, 0], [-side, back, 0], [-side, front, 0]]
        pen.path(corners, 0.6, gap: 0.03)
        battlement(&pen, corners.map { $0 + SIMD3(0, 0, wall) })
        for (a, b) in zip(corners, corners.dropFirst()) {
            pen.face(a, b, a + SIMD3(0, 0, wall), count: 34, 0.22)
            pen.face(b, b + SIMD3(0, 0, wall), a + SIMD3(0, 0, wall), count: 34, 0.22)
        }
        for (x, y) in [(-side, front), (side, front), (side, back), (-side, back)] { tower(&pen, at: x, y, radius: 0.12, height: 0.46, roof: 0.22) }
        tower(&pen, at: 0.08, 0.14, radius: 0.17, height: 0.78, roof: 0)
        // Gate
        var arch: [SIMD3<Float>] = [[-0.09, front - 0.01, 0]]
        for index in 0...10 { let a = Float.pi * (1 - Float(index) / 10); arch.append([cos(a) * 0.09, front - 0.01, 0.13 + sin(a) * 0.09]) }
        pen.path(arch + [[0.09, front - 0.01, 0]], 1.8, gap: 0.012)
        // Flag on the keep
        pen.line([0.08, 0.14, 0.78], [0.08, 0.14, 1.04], 1.3, gap: 0.014)
        pen.path([[0.08, 0.14, 1.04], [0.24, 0.14, 0.995], [0.08, 0.14, 0.95]], 1.6, gap: 0.013)
    }

    private static func viewpoint(_ pen: inout Pen) {
        // A lookout tower on a hill, its view a fan of light.
        let foot: [SIMD3<Float>] = [[-0.17, -0.17, 0.12], [0.17, -0.17, 0.12], [0.17, 0.17, 0.12], [-0.17, 0.17, 0.12]]
        let head = foot.map { SIMD3($0.x * 0.5, $0.y * 0.5, 0.74) }
        for index in 0..<4 {
            let next = (index + 1) % 4
            pen.line(foot[index], head[index], 1)
            for level in 0..<4 {
                let low = Float(level) / 4, high = Float(level + 1) / 4
                func at(_ corner: Int, _ t: Float) -> SIMD3<Float> { simd_mix(foot[corner], head[corner], SIMD3(repeating: t)) }
                pen.line(at(index, low), at(next, high), 0.5, gap: 0.028)
                pen.line(at(next, low), at(index, high), 0.5, gap: 0.028)
                pen.line(at(index, high), at(next, high), 0.7, gap: 0.028)
            }
        }
        let deck: [SIMD3<Float>] = [[-0.17, -0.17, 0.74], [0.17, -0.17, 0.74], [0.17, 0.17, 0.74], [-0.17, 0.17, 0.74], [-0.17, -0.17, 0.74]]
        pen.path(deck, 1.4, gap: 0.015)
        pen.path(deck.map { $0 + SIMD3(0, 0, 0.09) }, 1.1, gap: 0.018)
        for corner in deck.dropLast() { pen.line(corner, [corner.x * 1.1, corner.y * 1.1, 0.94], 0.9); pen.line([corner.x * 1.1, corner.y * 1.1, 0.94], [0, 0, 1.08], 1.2) }
        for ray in -5...5 {
            let angle = Float(ray) * 0.17
            for side in [Float(-1), 1] { pen.line([side * 0.22, 0, 0.84], [side * cos(angle) * 0.95, -0.1, 0.84 + sin(angle) * 0.50], 0.30, gap: 0.045) }
        }
        for ring in 0..<4 { pen.circle([0, 0, 0.12 - Float(ring) * 0.04], 0.26 + Float(ring) * 0.13, 0.4, count: 40 + ring * 10) }
    }

    private static func waterfall(_ pen: inout Pen) {
        // Cliffs left and right, water as falling threads, foam at the foot.
        for side in [Float(-1), 1] {
            pen.path([[side * 0.22, 0, 0.94], [side * 0.27, -0.04, 0.60], [side * 0.24, -0.06, 0.30], [side * 0.36, -0.10, 0]], 1)
            pen.path([[side * 0.22, 0, 0.94], [side * 0.55, 0.06, 1.0], [side * 0.80, 0.05, 0.72], [side * 0.92, 0, 0]], 0.7)
            pen.path([[side * 0.27, -0.04, 0.60], [side * 0.58, 0.02, 0.52], [side * 0.72, 0, 0]], 0.45)
            pen.face([side * 0.24, 0, 0.94], [side * 0.80, 0.05, 0.72], [side * 0.36, -0.1, 0], count: 90, 0.25)
        }
        for thread in 0..<17 {
            let x = -0.19 + Float(thread) / 16 * 0.38
            var z = 0.95 - pen.random() * 0.03
            while z > 0.04 {
                pen.points.append(SIMD4(x * (1 + 0.35 * (1 - z)), -0.08 * (1 - z), z, 0.7 + pen.random() * 0.9))
                z -= 0.018 + 0.022 * pen.random()
            }
        }
        for _ in 0..<150 {
            let angle = pen.random() * .pi * 2, reach = pen.random().squareRoot() * 0.42
            pen.points.append(SIMD4(cos(angle) * reach, -0.14 + sin(angle) * reach * 0.5, 0.10 * pen.random() * (1 - reach), 0.6 + pen.random()))
        }
    }

    private static func place(_ pen: inout Pen) {
        // A cut stone, floating over rings of light.
        let middle = (0..<8).map { index -> SIMD3<Float> in
            let angle = Float(index) / 8 * 2 * .pi
            return [cos(angle) * 0.34, sin(angle) * 0.34, 0.66]
        }
        let crown = (0..<8).map { index -> SIMD3<Float> in
            let angle = (Float(index) + 0.5) / 8 * 2 * .pi
            return [cos(angle) * 0.19, sin(angle) * 0.19, 0.86]
        }
        for index in 0..<8 {
            let next = (index + 1) % 8
            pen.line(middle[index], middle[next], 1.3, gap: 0.016)
            pen.line(crown[index], crown[next], 1.1, gap: 0.016)
            pen.line(middle[index], crown[index], 0.8)
            pen.line(middle[next], crown[index], 0.8)
            pen.line(middle[index], [0, 0, 0.20], 0.8)
            pen.face(middle[index], middle[next], [0, 0, 0.20], count: 22, 0.3)
        }
        for ring in 1...3 { pen.circle([0, 0, 0.02], Float(ring) * 0.17, 0.8 - Float(ring) * 0.18, count: 26 * ring) }
    }
}
