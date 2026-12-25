import CoreGraphics
import CryptoKit
import Foundation
import simd

/// The track of one activity as a line of light: simplified, without the hidden stretch around start and finish.
struct TrailTrack: Identifiable, Equatable, Sendable {
    let id: String
    /// Id of the `LightStyle` on the server.
    let style: String
    /// Stretches ridden without a cut, in metres.
    let lines: [[SIMD2<Float>]]
    private let fingerprint: String

    /// More points than this are not to be seen on a card.
    private static let maximumPoints = 600
    /// Counts up when pictures look different, so that kept ones are made again.
    private static let look = 1

    /// Nil without a usable track, like the video.
    init?(_ activity: LitWorldResponse.Activity) {
        guard let route = LightRideRoute(coordinates: activity.lines.flatMap { Self.dense(LitWorldResponse.decode($0)) }) else { return nil }
        let step = max(4, route.line.count / Self.maximumPoints)
        id = activity.id
        style = activity.lightStyle
        lines = route.stretches.map { stretch in
            var indices = Array(stride(from: stretch.lowerBound, to: stretch.upperBound, by: step))
            if indices[indices.count - 1] != stretch.upperBound - 1 { indices.append(stretch.upperBound - 1) }
            return indices.map { route.line[$0] }
        }
        fingerprint = Self.hash(activity.lines.joined(separator: " "))
    }

    /// Names the picture of this track in a style. Says nothing about the activity itself.
    func key(style: LightStyle) -> String { Self.hash("\(Self.look) \(id) \(style.id) \(fingerprint)") }

    /// The line as shares of a picture, stretch by stretch.
    func points(in framing: TrailFraming) -> [[CGPoint]] {
        let camera = TrailCamera(line: lines.flatMap { $0 }, framing: framing)
        return lines.map { $0.map(camera.point) }
    }

    /// The server leaves out points on straight stretches. The hidden part ends between two points, so without new ones it
    /// would end too late, and the line would not lie on the picture.
    private static func dense(_ line: [LightRideRoute.Coordinate]) -> [LightRideRoute.Coordinate] {
        guard let first = line.first else { return [] }
        let spacing = 10 / 111_195.0
        return [first] + zip(line, line.dropFirst()).flatMap { from, to in
            let north = to.latitude - from.latitude, east = to.longitude - from.longitude
            // Holes in a damaged line are not worth millions of points.
            let steps = min(1_000, max(1, Int((north * north + east * east).squareRoot() / spacing)))
            return (1...steps).map { step in
                let share = Double(step) / Double(steps)
                return LightRideRoute.Coordinate(latitude: from.latitude + north * share, longitude: from.longitude + east * share)
            }
        }
    }

    private static func hash(_ text: String) -> String {
        SHA256.hash(data: Data(text.utf8)).map { String(format: "%02x", $0) }.joined()
    }
}
