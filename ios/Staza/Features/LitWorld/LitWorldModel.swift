import Foundation
import Observation
import simd

/// Asks the lit world to show a ride. Every request is a new one, also for the same ride.
struct WorldFocus: Equatable {
    let id = UUID()
    let activity: String
}

/// Loads everything the player has lit and hands it to the tile source.
@MainActor
@Observable
final class LitWorldModel {
    struct Content: Equatable {
        /// Dark map without content of its own.
        let style: URL
        /// Address of the light tiles; new whenever what is lit changes.
        let tiles: String
        let count: Int
        /// Where to look first: south-west and north-east corner of the ride in question.
        let focus: Focus
    }

    struct Focus: Equatable {
        let activity: String
        let south: Double, west: Double, north: Double, east: Double
        /// The `WorldFocus` this answers; nil when nobody asked.
        var request: UUID?

        /// The map stays where the player moved it, until somebody asks for a ride.
        func moves(from old: Focus) -> Bool { request != nil && request != old.request }
    }

    enum State: Equatable {
        case loading
        case empty
        case loaded(Content)
        case failed(String)
    }

    private(set) var state: State = .loading
    private let api: APIClient
    private let session: URLSession
    private let source: LitWorldTiles
    private var map: (style: URL, template: String)?
    private var shown: LitWorldResponse?

    init(api: APIClient, session: URLSession = .shared, source: LitWorldTiles = .shared) {
        self.api = api
        self.session = session
        self.source = source
    }

    /// `focus` is the ride to look at; without one, or when it is not lit, the newest.
    func load(focus: WorldFocus? = nil) async {
        if case .failed = state { state = .loading }
        do {
            let response: LitWorldResponse = try await api.get("/api/world/lit")
            let rides = response.rides
            guard !rides.rides.isEmpty, let ride = response.activities.last(where: { $0.id == focus?.activity }) ?? response.activities.last,
                  var area = Self.area(ride) else {
                shown = nil
                state = .empty
                return
            }
            area.request = focus?.id
            let map = try await preparedMap()
            try Task.checkCancellation()
            var tiles: String?
            if case .loaded(let content) = state, shown == response { tiles = content.tiles }
            shown = response
            state = .loaded(Content(style: map.style, tiles: tiles ?? source.show(rides, template: map.template), count: response.activities.count, focus: area))
        } catch is CancellationError {
            return
        } catch {
            // The view is gone or loads again; that is no failure.
            if Task.isCancelled { return }
            // The world stays visible when a refresh fails.
            if case .loaded = state { return }
            state = .failed((error as? APIError)?.errorDescription ?? String(localized: "litWorld.error.map"))
        }
    }

    private func preparedMap() async throws -> (style: URL, template: String) {
        if let map { return map }
        let basemap: Basemap = try await api.get("/api/world/basemap")
        guard let url = URL(string: basemap.styleUrl) else { throw LightRideModel.Failure.map }
        async let template = LightRideTiles.template(styleURL: url, session: session)
        let style = try await LightRideTiles.data(url, session)
        let map = (style: try LitWorldStyle.file(template: try await template, served: style), template: try await template)
        self.map = map
        return map
    }

    static func area(_ activity: LitWorldResponse.Activity) -> Focus? {
        let points = activity.lines.flatMap(LitWorldResponse.decode)
        guard let first = points.first else { return nil }
        var south = first.latitude, north = south, west = first.longitude, east = west
        for point in points {
            south = min(south, point.latitude); north = max(north, point.latitude)
            west = min(west, point.longitude); east = max(east, point.longitude)
        }
        return Focus(activity: activity.id, south: south, west: west, north: north, east: east)
    }
}
