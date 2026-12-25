import CoreGraphics
import simd

/// Where the trail lies in a still picture of it. All values are shares of the picture from its top left.
struct TrailFraming: Equatable, Sendable {
    /// Width by height.
    let aspect: Float
    /// The trail fills this box in one direction and is centred in the other.
    let box: CGRect

    /// The picture of a card in Trails: room for the date above and for the other texts below the trail.
    static let card = TrailFraming(aspect: 1.4, box: CGRect(x: 0.09, y: 0.20, width: 0.82, height: 0.43))
    /// A small square with nothing but the line.
    static let tile = TrailFraming(aspect: 1, box: CGRect(x: 0.14, y: 0.14, width: 0.72, height: 0.72))
}

/// The view at the end of a video, for a still picture: the whole trail from above, north up. The line of a card and the
/// picture behind it are both seen through it, so they lie exactly on each other.
struct TrailCamera: Equatable, Sendable {
    let eye: SIMD3<Float>
    let target: SIMD3<Float>
    private let distance: Float
    private let aspect: Float

    private static let slope = LightRideTimeline.slope
    private static let lean = SIMD2(sin(LightRideTimeline.finalTilt), cos(LightRideTimeline.finalTilt))
    /// As near as the video gets.
    private static let nearest: Float = 500

    /// `low` and `high` are the corners of the trail in metres, x east and y north.
    init(low: SIMD2<Float>, high: SIMD2<Float>, framing: TrailFraming) {
        let aspect = framing.aspect, lean = Self.lean, slope = Self.slope
        // The box in the picture's own coordinates: -1...1, y up.
        let left = Float(framing.box.minX) * 2 - 1, right = Float(framing.box.maxX) * 2 - 1
        let top = 1 - Float(framing.box.minY) * 2, bottom = 1 - Float(framing.box.maxY) * 2
        func height(_ north: Float, _ distance: Float) -> Float { north * lean.y / ((distance + north * lean.x) * slope) }
        /// How far south of the trail's middle the camera has to look, so that the trail is centred in the box.
        func shift(_ distance: Float) -> Float {
            let half = (high.y - low.y) / 2
            var from = -distance, to = distance
            for _ in 0..<40 {
                let middle = (from + to) / 2
                if height(middle + half, distance) + height(middle - half, distance) < top + bottom { from = middle } else { to = middle }
            }
            return (from + to) / 2
        }
        func fits(_ distance: Float) -> Bool {
            let half = (high.y - low.y) / 2, shift = shift(distance), south = shift - half
            // Nearer to the camera than its foot point: far too close.
            guard distance + south * lean.x > distance * 0.2 else { return false }
            return height(shift + half, distance) <= top && height(south, distance) >= bottom
                && (high.x - low.x) / ((distance + south * lean.x) * slope * aspect) <= right - left
        }
        var near = Self.nearest, far = near
        while !fits(far), far < 1e8 { far *= 2 }
        for _ in 0..<30 where far > near {
            let middle = (near + far) / 2
            if fits(middle) { far = middle } else { near = middle }
        }
        let aside = (left + right) / 2 * far * slope * aspect
        let place = SIMD2((low.x + high.x) / 2 - aside, (low.y + high.y) / 2 - shift(far))
        distance = far
        self.aspect = aspect
        target = SIMD3(place, 0)
        eye = SIMD3(place.x, place.y - far * lean.x, far * lean.y)
    }

    init(line: [SIMD2<Float>], framing: TrailFraming) {
        var low = line[0], high = low
        for place in line { low = simd_min(low, place); high = simd_max(high, place) }
        self.init(low: low, high: high, framing: framing)
    }

    /// Where a place on the ground is in the picture, as shares from its top left.
    func point(_ place: SIMD2<Float>) -> CGPoint {
        let offset = place - SIMD2(target.x, target.y), depth = (distance + offset.y * Self.lean.x) * Self.slope
        return CGPoint(x: CGFloat(offset.x / (depth * aspect) + 1) / 2, y: CGFloat(1 - offset.y * Self.lean.y / depth) / 2)
    }
}
