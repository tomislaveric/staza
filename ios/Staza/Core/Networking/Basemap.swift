import Foundation

/// `GET /api/world/basemap`: where map data comes from.
struct Basemap: Decodable, Equatable, Sendable {
    let styleUrl: String
}
