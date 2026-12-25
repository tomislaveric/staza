import Foundation
import Metal
import Observation

/// Prepares a light ride: picks the stretch, loads the map tiles around it and builds the scene.
@MainActor
@Observable
final class LightRideModel {
    enum State {
        case loading
        case loaded(LightRideRenderer)
        case failed(Failure)
    }

    enum Failure: Error, Equatable {
        /// Nothing is left of the ride outside the private zones, or no usable track.
        case tooShort
        case map
        case graphics
    }

    private(set) var state = State.loading
    var style: LightStyle {
        didSet { if case .loaded(let renderer) = state { renderer.style = style } }
    }

    private let api: APIClient
    private let session: URLSession
    private let coordinates: [LightRideRoute.Coordinate]
    private let highlights: [LightRideRoute.Coordinate]

    init(api: APIClient, detail: ActivityDetail, style: LightStyle = .sodium, session: URLSession = .shared) {
        self.api = api
        self.session = session
        self.style = style
        let track = (detail.replay?.activity?.route ?? []).sorted { $0.timestampMs < $1.timestampMs }
        coordinates = track.map { .init(latitude: $0.latitude, longitude: $0.longitude) }
        let result = detail.replay?.activityResult
        let finds = (result?.events ?? []).compactMap { event -> LightRideRoute.Coordinate? in
            guard let latitude = event.latitude, let longitude = event.longitude else { return nil }
            return .init(latitude: latitude, longitude: longitude)
        }
        let flowlines = (result?.fartlekCompletions ?? []).compactMap { completion -> LightRideRoute.Coordinate? in
            guard let points = completion.fartlekGeometry?.coordinates, !points.isEmpty, points[points.count / 2].count >= 2 else { return nil }
            return .init(latitude: points[points.count / 2][1], longitude: points[points.count / 2][0])
        }
        highlights = finds + flowlines
    }

    func load() async {
        if case .loaded = state { return }
        state = .loading
        do {
            let renderer = try await prepare()
            renderer.style = style
            state = .loaded(renderer)
        } catch is CancellationError {
            return
        } catch let failure as Failure {
            state = .failed(failure)
        } catch {
            state = .failed(.map)
        }
    }

    private func prepare() async throws -> LightRideRenderer {
        guard let device = MTLCreateSystemDefaultDevice() else { throw Failure.graphics }
        let coordinates = coordinates, highlights = highlights
        guard let route = await Task.detached(operation: { LightRideRoute(coordinates: coordinates, highlights: highlights) }).value else {
            throw Failure.tooShort
        }
        let basemap: Basemap = try await api.get("/api/world/basemap")
        guard let styleURL = URL(string: basemap.styleUrl) else { throw Failure.map }
        let template = try await LightRideTiles.template(styleURL: styleURL, session: session)
        let tiles = try await LightRideTiles.load(LightRideCity.tiles(for: route), template: template, session: session)
        try Task.checkCancellation()
        return try await Task.detached(priority: .userInitiated) {
            let field = LightField(line: route.line)
            var city = LightRideCity()
            for (id, data) in tiles {
                // A damaged tile leaves a dark spot instead of failing the ride.
                guard let tile = try? VectorTile(data: data, layers: LightRideCity.layers) else { continue }
                city.add(tile, id: id, route: route, field: field)
            }
            do {
                return try LightRideRenderer(device: device, route: route, field: field, city: city)
            } catch {
                throw Failure.graphics
            }
        }.value
    }
}

/// Fetches vector tiles from the provider named in the served map style, so the light ride follows
/// the server's configuration like every other map.
enum LightRideTiles {
    private struct Style: Decodable {
        struct Source: Decodable {
            var type: String
            var url: String?
            var tiles: [String]?
        }
        let sources: [String: Source]
    }

    private struct TileJSON: Decodable { let tiles: [String] }

    static func template(styleURL: URL, session: URLSession) async throws -> String {
        let style = try JSONDecoder().decode(Style.self, from: try await data(styleURL, session))
        guard let source = style.sources.values.first(where: { $0.type == "vector" }) else { throw LightRideModel.Failure.map }
        if let tile = source.tiles?.first { return tile }
        guard let url = source.url.flatMap(URL.init) else { throw LightRideModel.Failure.map }
        guard let tile = try JSONDecoder().decode(TileJSON.self, from: try await data(url, session)).tiles.first else { throw LightRideModel.Failure.map }
        return tile
    }

    static func url(_ id: LightRideCity.TileID, template: String) -> URL? {
        URL(string: template.replacingOccurrences(of: "{z}", with: "\(id.z)")
            .replacingOccurrences(of: "{x}", with: "\(id.x)")
            .replacingOccurrences(of: "{y}", with: "\(id.y)"))
    }

    /// Tiles that fail are left out; only a complete miss is an error.
    static func load(_ ids: [LightRideCity.TileID], template: String, session: URLSession) async throws -> [(LightRideCity.TileID, Data)] {
        let loaded = await withTaskGroup(of: (LightRideCity.TileID, Data)?.self) { group in
            for id in ids {
                guard let url = url(id, template: template) else { continue }
                group.addTask { (try? await data(url, session)).map { (id, $0) } }
            }
            var result: [(LightRideCity.TileID, Data)] = []
            for await tile in group { if let tile { result.append(tile) } }
            return result
        }
        guard !loaded.isEmpty else { throw LightRideModel.Failure.map }
        return loaded.sorted { ($0.0.y, $0.0.x) < ($1.0.y, $1.0.x) }
    }

    private static func data(_ url: URL, _ session: URLSession) async throws -> Data {
        let (data, response) = try await session.data(from: url)
        guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw LightRideModel.Failure.map }
        return data
    }
}
