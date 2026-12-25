import Foundation
import simd

/// What the player has lit so far: every ride with its style, oldest first, and the places visited.
/// Positions are Web Mercator, 0...1 from the north-west corner of the world.
struct LitWorldRides: Sendable {
    struct Ride: Sendable {
        /// Stretches without a hole in the recording.
        let lines: [[SIMD2<Double>]]
        /// Index into `LightStyle.all`.
        let style: Int
        let low: SIMD2<Double>, high: SIMD2<Double>

        init?(lines: [[LightRideRoute.Coordinate]], style: LightStyle) {
            let lines = lines.map { $0.filter { abs($0.latitude) < 85 && abs($0.longitude) <= 180 }.map(LitWorldRides.mercator) }.filter { $0.count > 1 }
            guard let first = lines.first?.first, let index = LightStyle.all.firstIndex(of: style) else { return nil }
            self.lines = lines
            self.style = index
            low = lines.joined().reduce(first, simd_min)
            high = lines.joined().reduce(first, simd_max)
        }
    }

    struct Place: Sendable {
        let position: SIMD2<Double>
        let style: Int
    }

    var rides: [Ride]
    var places: [Place]

    static func mercator(_ coordinate: LightRideRoute.Coordinate) -> SIMD2<Double> { LightRideCity.tileCoordinate(coordinate, zoom: 0) }
}

/// `GET /api/world/lit`: only ever the signed-in player's own rides, with their whole tracks.
struct LitWorldResponse: Decodable, Equatable, Sendable {
    struct Activity: Decodable, Equatable, Identifiable, Sendable {
        let id: String
        let lightStyle: String
        /// Encoded polylines, five decimals.
        let lines: [String]
        /// Latitude, longitude.
        let places: [[Double]]
    }

    /// Oldest first.
    let activities: [Activity]

    var rides: LitWorldRides {
        var result = LitWorldRides(rides: [], places: [])
        for activity in activities {
            let style = LightStyle.named(activity.lightStyle)
            if let ride = LitWorldRides.Ride(lines: activity.lines.map(Self.decode), style: style) { result.rides.append(ride) }
            let index = LightStyle.all.firstIndex(of: style) ?? 0
            result.places += activity.places.filter { $0.count == 2 }.map {
                .init(position: LitWorldRides.mercator(.init(latitude: $0[0], longitude: $0[1])), style: index)
            }
        }
        return result
    }

    /// Google's encoded polyline format. A damaged end is dropped.
    static func decode(_ text: String) -> [LightRideRoute.Coordinate] {
        var line: [LightRideRoute.Coordinate] = [], latitude = 0, longitude = 0
        var bytes = text.utf8.makeIterator()
        func next() -> Int? {
            var value = 0, shift = 0
            while let byte = bytes.next(), shift < 35 {
                let part = Int(byte) - 63
                guard part >= 0 else { return nil }
                value |= (part & 0x1f) << shift
                shift += 5
                if part < 0x20 { return value & 1 == 1 ? ~(value >> 1) : value >> 1 }
            }
            return nil
        }
        while let north = next(), let east = next() {
            latitude += north
            longitude += east
            line.append(.init(latitude: Double(latitude) / 1e5, longitude: Double(longitude) / 1e5))
        }
        return line
    }
}
