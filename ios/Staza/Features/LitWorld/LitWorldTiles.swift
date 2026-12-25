import CoreGraphics
import Foundation
import ImageIO
import Metal
import MapLibre

/// Draws the tiles of the lit world when the map asks for them.
///
/// MapLibre only loads tiles from addresses, so they get one that exists nowhere: `LitWorldTileProtocol`
/// answers it inside the app, and no ride ever leaves the phone this way.
final class LitWorldTiles: @unchecked Sendable {
    static let shared = LitWorldTiles()
    static let host = "lit-world.invalid"
    static let zooms = 3...17
    private static let scale = 2.0
    private static let keptSources = 80

    private let queue = DispatchQueue(label: "world.staza.lit-world", qos: .userInitiated)
    private let lock = NSLock()
    private var rides = LitWorldRides(rides: [], places: [])
    private var template: String?
    private var revision = 0
    // Only used on `queue`.
    private lazy var renderer = MTLCreateSystemDefaultDevice().flatMap { try? LitWorldRenderer(device: $0) }
    private let session: URLSession = {
        let configuration = URLSessionConfiguration.default
        configuration.urlCache = URLCache(memoryCapacity: 8_000_000, diskCapacity: 200_000_000, directory: nil)
        return URLSession(configuration: configuration)
    }()
    private var sources: [LightRideCity.TileID: (task: Task<VectorTile?, Never>, used: Int)] = [:]
    private var uses = 0

    /// Before the first map is created, because MapLibre reads its network setup only once.
    static func register() {
        let configuration = URLSessionConfiguration.default
        configuration.protocolClasses = [LitWorldTileProtocol.self] + (configuration.protocolClasses ?? [])
        MLNNetworkConfiguration.sharedManager.sessionConfiguration = configuration
    }

    /// Sets what is lit and returns the address of its tiles. It changes with the content, so the map
    /// never shows an old colour.
    func show(_ rides: LitWorldRides, template: String) -> String {
        lock.withLock {
            self.rides = rides
            self.template = template
            revision += 1
            return "https://\(Self.host)/\(revision)/{z}/{x}/{y}.png"
        }
    }

    /// Nil where nothing is lit.
    func png(_ id: LightRideCity.TileID) async -> Data? {
        let (rides, template) = lock.withLock { (rides, template) }
        guard let template, let scene = LitWorldScene(frame: .init(tile: id, scale: Self.scale), rides: rides) else { return nil }
        let tiles = scene.frame.sources.map { ($0, source($0, template: template)) }
        var loaded: [(LightRideCity.TileID, VectorTile)] = []
        // A tile that fails leaves its part without houses; the rides are still there.
        for (id, task) in tiles { if let tile = await task.value { loaded.append((id, tile)) } }
        guard !Task.isCancelled else { return nil }
        let parts = loaded
        let isCancelled = Flag()
        return await withTaskCancellationHandler {
            await withCheckedContinuation { continuation in
                queue.async {
                    // The map has moved on while this tile was waiting.
                    guard !isCancelled.value else { return continuation.resume(returning: nil) }
                    var scene = scene
                    for (id, tile) in parts { scene.add(tile, id: id) }
                    continuation.resume(returning: self.renderer?.draw(scene).flatMap(Self.encode))
                }
            }
        } onCancel: { isCancelled.value = true }
    }

    private final class Flag: @unchecked Sendable {
        private let lock = NSLock()
        private var isSet = false
        var value: Bool {
            get { lock.withLock { isSet } }
            set { lock.withLock { isSet = newValue } }
        }
    }

    private func source(_ id: LightRideCity.TileID, template: String) -> Task<VectorTile?, Never> {
        lock.withLock {
            uses += 1
            if let known = sources[id] {
                sources[id]!.used = uses
                return known.task
            }
            let session = session
            let task = Task.detached(priority: .userInitiated) { [weak self] () -> VectorTile? in
                if let url = LightRideTiles.url(id, template: template), let data = try? await LightRideTiles.data(url, session),
                   let tile = try? VectorTile(data: data, layers: LitWorldScene.layers) { return tile }
                self?.forget(id)
                return nil
            }
            sources[id] = (task, uses)
            if sources.count > Self.keptSources, let oldest = sources.min(by: { $0.value.used < $1.value.used })?.key { sources[oldest] = nil }
            return task
        }
    }

    private func forget(_ id: LightRideCity.TileID) { lock.withLock { sources[id] = nil } }

    private static func encode(_ picture: (pixels: [UInt8], width: Int, height: Int)) -> Data? {
        guard let space = CGColorSpace(name: CGColorSpace.sRGB), let provider = CGDataProvider(data: Data(picture.pixels) as CFData),
              let image = CGImage(width: picture.width, height: picture.height, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: picture.width * 4, space: space,
                                  bitmapInfo: .init(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue), provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent)
        else { return nil }
        let data = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(data, "public.png" as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(destination, image, nil)
        return CGImageDestinationFinalize(destination) ? data as Data : nil
    }
}

/// Answers the map's requests for lit tiles inside the app.
final class LitWorldTileProtocol: URLProtocol, @unchecked Sendable {
    private var drawing: Task<Void, Never>?

    override class func canInit(with request: URLRequest) -> Bool { request.url?.host == LitWorldTiles.host }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    static func tile(_ url: URL) -> LightRideCity.TileID? {
        let parts = url.deletingPathExtension().pathComponents.suffix(3).compactMap(Int.init)
        return parts.count == 3 ? .init(z: parts[0], x: parts[1], y: parts[2]) : nil
    }

    override func startLoading() {
        guard let url = request.url, let id = Self.tile(url) else {
            client?.urlProtocol(self, didFailWithError: URLError(.badURL))
            return
        }
        drawing = Task { [weak self] in
            let data = await LitWorldTiles.shared.png(id)
            guard let self, !Task.isCancelled else { return }
            // 204: nothing here, and no reason to ask again.
            let response = HTTPURLResponse(url: url, statusCode: data == nil ? 204 : 200, httpVersion: "HTTP/1.1",
                                           headerFields: ["Content-Type": "image/png", "Cache-Control": "no-store"])!
            self.client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
            if let data { self.client?.urlProtocol(self, didLoad: data) }
            self.client?.urlProtocolDidFinishLoading(self)
        }
    }

    override func stopLoading() { drawing?.cancel() }
}
