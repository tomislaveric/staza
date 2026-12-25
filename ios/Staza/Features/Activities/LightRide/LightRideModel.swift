import Foundation
import Metal
import Observation
import UIKit

/// Prepares a light ride: finds its moments on the route, loads the map around it and builds the
/// scene. The city itself streams in while the ride plays.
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

    /// What both kinds of clip share.
    private struct Scene: Sendable {
        let device: MTLDevice
        /// Provider address of the map tiles.
        let template: String
        let route: LightRideRoute
        let moments: [LightRideMoment]
        let field: LightField
        let overview: LightRideOverview
        let tiles: LightRideTileCache
        let isOverviewComplete: Bool
    }

    private(set) var state = State.loading
    private(set) var mode: LightRideTimeline.Mode
    var style: LightStyle {
        didSet { if case .loaded(let renderer) = state { renderer.style = style } }
    }

    private let api: APIClient
    private let session: URLSession
    private let source: LightRideSource
    private let reduceMotion: Bool
    private var scene: Scene?
    private var sharedScene: Scene?
    private var clips: [LightRideTimeline.Mode: LightRideRenderer] = [:]
    @ObservationIgnored private var selection: Task<Void, Never>?

    init(api: APIClient, detail: ActivityDetail, style: LightStyle = .sodium, mode: LightRideTimeline.Mode = .full,
         reduceMotion: Bool = false, locale: Locale = .current, session: URLSession = .shared) {
        self.api = api
        self.session = session
        self.style = style
        self.mode = mode
        self.reduceMotion = reduceMotion
        source = LightRideSource(detail: detail, locale: locale)
    }

    func load() async {
        if case .loaded = state { return }
        state = .loading
        do {
            let scene = try await prepare(.onScreen)
            self.scene = scene
            try await show(mode, scene)
        } catch is CancellationError {
            return
        } catch let failure as Failure {
            state = .failed(failure)
        } catch {
            state = .failed(.map)
        }
    }

    /// Full ride or highlights, from the start. The clip that is showing stays until the other one is ready;
    /// if it is the chosen one itself, `replay` has to start it over.
    @discardableResult
    func select(_ mode: LightRideTimeline.Mode, replay: () -> Void) -> Task<Void, Never>? {
        guard mode != self.mode, let scene else { return nil }
        // Two choices must not wait for the same clip.
        selection?.cancel()
        self.mode = mode
        if case .loaded(let shown) = state, shown === clips[mode] {
            replay()
            return nil
        }
        let task = Task {
            do { try await show(mode, scene) } catch let failure as Failure {
                if !Task.isCancelled { state = .failed(failure) }
            } catch {}
        }
        selection = task
        return task
    }

    /// Ends all loading; call when the screen closes.
    func stop() {
        selection?.cancel()
        clips.values.forEach { $0.stream?.stop() }
        clips = [:]
    }

    /// A clip of its own for a video that leaves the phone: what is selected now, with start and finish
    /// hidden more carefully. The caller stops its stream.
    func sharedClip() async throws -> LightRideRenderer {
        let mode = mode, style = style, reduceMotion = reduceMotion
        let shared: Scene
        if let sharedScene { shared = sharedScene } else { shared = try await prepare(.shared, tiles: scene?.tiles) }
        sharedScene = shared
        let renderer = try await Task.detached(priority: .userInitiated) { try Self.clip(mode, shared, reduceMotion: reduceMotion) }.value
        renderer.style = style
        renderer.reduceMotion = reduceMotion
        return renderer
    }

    /// What the clip that is showing ends with, for the card in Trails. Only once it has ended: then nothing else draws.
    /// Nil when parts of the map are missing, because the picture is kept.
    func lastPicture() async -> (image: UIImage, style: LightStyle)? {
        guard case .loaded(let renderer) = state, let scene, scene.isOverviewComplete, await scene.tiles.isComplete,
              // The screen may have closed meanwhile and taken the city along.
              !Task.isCancelled, let drawing = try? TrailPictureMaker.Drawing(renderer, framing: .card) else { return nil }
        let style = renderer.style
        return (try? await drawing.image()).map { ($0, style) }
    }

    private func show(_ mode: LightRideTimeline.Mode, _ scene: Scene) async throws {
        let renderer: LightRideRenderer
        if let clip = clips[mode] {
            renderer = clip
        } else {
            let reduceMotion = reduceMotion
            renderer = try await Task.detached(priority: .userInitiated) { try Self.clip(mode, scene, reduceMotion: reduceMotion) }.value
        }
        // Also for a clip seen before, which has dropped its beginning since. Not for the one playing:
        // waiting would take its city away.
        if case .loaded(let shown) = state, shown === renderer {} else {
            await renderer.stream?.waitUntilReady(time: 0)
            try Task.checkCancellation()
        }
        clips[mode] = renderer
        // The player may have changed their mind while it was loading.
        guard self.mode == mode else { return }
        renderer.style = style
        renderer.reduceMotion = reduceMotion
        state = .loaded(renderer)
    }

    nonisolated private static func clip(_ mode: LightRideTimeline.Mode, _ scene: Scene, reduceMotion: Bool) throws -> LightRideRenderer {
        let timeline = LightRideTimeline(route: scene.route, moments: scene.moments, mode: mode)
        let gates = timeline.moments.filter(\.isHighlight).map(\.place)
        let plan = LightRideTilePlan(timeline: timeline, gates: gates, reduceMotion: reduceMotion)
        let tiles = scene.tiles
        let stream = LightRideStream(device: scene.device, plan: plan, route: scene.route, field: scene.field, gates: gates) { await tiles.data($0) }
        do {
            return try LightRideRenderer(device: scene.device, timeline: timeline, field: scene.field, overview: scene.overview, stream: stream)
        } catch {
            throw Failure.graphics
        }
    }

    private func prepare(_ privacy: LightRideRoute.Privacy, tiles known: LightRideTileCache? = nil) async throws -> Scene {
        guard let device = MTLCreateSystemDefaultDevice() else { throw Failure.graphics }
        let source = source
        async let field = Task.detached(priority: .userInitiated) { () -> (LightRideRoute, LightField)? in
            source.route(privacy).map { ($0, LightField(route: $0)) }
        }.value
        let template: String
        if let scene {
            template = scene.template
        } else {
            let basemap: Basemap = try await api.get("/api/world/basemap")
            guard let styleURL = URL(string: basemap.styleUrl) else { throw Failure.map }
            template = try await LightRideTiles.template(styleURL: styleURL, session: session)
        }
        guard let (route, field) = await field else { throw Failure.tooShort }
        let coarseIds = LightRideOverview.tiles(for: route)
        let coarse = try await LightRideTiles.load(coarseIds, template: template, session: session)
        try Task.checkCancellation()
        let tiles = known ?? LightRideTileCache(template: template, session: session)
        return await Task.detached(priority: .userInitiated) {
            var overview = LightRideOverview(route: route)
            for (id, data) in coarse {
                // A damaged tile leaves a dark spot instead of failing the ride.
                guard let tile = try? VectorTile(data: data, layers: LightRideOverview.layers) else { continue }
                overview.add(tile, id: id, route: route)
            }
            return Scene(device: device, template: template, route: route, moments: source.moments(on: route) + overview.cityMoments(route: route),
                         field: field, overview: overview, tiles: tiles,
                         isOverviewComplete: coarse.count == coarseIds.count)
        }.value
    }
}

/// The recorded ride as the light ride needs it.
struct LightRideSource: Sendable {
    private let points: [(coordinate: LightRideRoute.Coordinate, time: Double)]
    private let finds: [ActivityFind]
    private let highlights: [(highlight: ActivityHighlight, name: String, word: String)]

    init(detail: ActivityDetail, locale: Locale = .current) {
        points = (detail.replay?.activity?.route ?? []).sorted { $0.timestampMs < $1.timestampMs }
            .map { (.init(latitude: $0.latitude, longitude: $0.longitude), $0.timestampMs) }
        finds = detail.finds
        highlights = (detail.highlights?.items ?? []).filter(\.hasGate).map { ($0, $0.title(locale: locale), $0.word(locale: locale)) }
    }

    func route(_ privacy: LightRideRoute.Privacy) -> LightRideRoute? {
        LightRideRoute(coordinates: points.map(\.coordinate), times: points.map(\.time), privacy: privacy)
    }

    /// Finds and highlights by the time they happened. What lies in a private zone is left out.
    func moments(on route: LightRideRoute) -> [LightRideMoment] {
        let places = finds.compactMap { find -> LightRideMoment? in
            let place = route.project(.init(latitude: find.latitude, longitude: find.longitude))
            guard let meters = route.meters(atTime: find.timestampMs), !route.isPrivate(place) else { return nil }
            return LightRideMoment(kind: .find(.init(category: find.category)), meters: meters,
                                   place: route.roadside(place, at: meters), name: find.name, isNew: !find.isRepeat)
        }
        let gates = highlights.compactMap { item in Self.span(item.highlight, on: route).map { (item, $0) } }
        return places + gates.enumerated().map { order, gate in
            let (item, span) = gate
            return LightRideMoment(kind: .highlight(length: span.upperBound - span.lowerBound), meters: span.lowerBound,
                                   place: LightRideRoute.position(on: route.line, at: span.lowerBound, within: route.stretch(at: span.lowerBound)),
                                   name: item.name, word: item.word, order: order)
        }
    }

    /// Room for the camera to see a gate before the rider is there.
    private static let approach: Float = 300
    /// Glow behind the gate of something that happened at one spot.
    private static let spotMeters: Float = 400

    /// The ridden metres of a highlight, gate first; nil when it is not to be seen on this route.
    static func span(_ highlight: ActivityHighlight, on route: LightRideRoute) -> ClosedRange<Float>? {
        guard highlight.hasGate, let from = highlight.fromMs else { return nil }
        guard let to = highlight.toMs else {
            guard let meters = route.meters(atTime: from) else { return nil }
            let stretch = visible(route.stretch(at: meters))
            // Exactly there or not at all: a gate somewhere else would be wrong.
            guard meters >= stretch.lowerBound + approach, stretch.upperBound - meters >= 60 else { return nil }
            return meters...min(stretch.upperBound, meters + spotMeters)
        }
        // The visible part of a stretch; it has to be most of it.
        let parts = route.stretches.compactMap { stretch -> ClosedRange<Float>? in
            let first = route.times[stretch.lowerBound], last = route.times[stretch.upperBound - 1]
            guard from < last, to > first, let start = route.meters(atTime: max(from, first)), let end = route.meters(atTime: min(to, last)),
                  min(to, last) - max(from, first) >= (to - from) / 2 else { return nil }
            let begin = max(start, visible(stretch).lowerBound + approach)
            return end - begin >= 60 ? begin...end : nil
        }
        return parts.max { $0.upperBound - $0.lowerBound < $1.upperBound - $1.lowerBound }
    }

    private static func visible(_ stretch: Range<Int>) -> ClosedRange<Float> {
        Float(stretch.lowerBound) * LightRideRoute.spacing...Float(stretch.upperBound - 1) * LightRideRoute.spacing
    }
}

/// Keeps the downloaded tiles of one ride, so a second look needs no network.
actor LightRideTileCache {
    private let template: String
    private let session: URLSession
    private var tiles: [LightRideCity.TileID: Data] = [:]
    /// Everything asked for was there.
    private(set) var isComplete = true

    init(template: String, session: URLSession) {
        self.template = template
        self.session = session
    }

    func data(_ id: LightRideCity.TileID) async -> Data? {
        if let data = tiles[id] { return data }
        guard let url = LightRideTiles.url(id, template: template) else { return nil }
        for _ in 0..<2 {
            guard !Task.isCancelled else { return nil }
            if let data = try? await LightRideTiles.data(url, session) {
                tiles[id] = data
                return data
            }
        }
        if !Task.isCancelled { isComplete = false }
        return nil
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

    /// The provider has nothing at this place, now and later. Everything else may work the next time.
    struct NotThere: Error {}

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

    static func data(_ url: URL, _ session: URLSession) async throws -> Data {
        // Short, so a dead connection leaves a dark spot and does not stop the ride.
        let (data, response) = try await session.data(for: URLRequest(url: url, timeoutInterval: 12))
        switch (response as? HTTPURLResponse)?.statusCode {
        case 200: return data
        case 204, 404: throw NotThere()
        default: throw LightRideModel.Failure.map
        }
    }
}
