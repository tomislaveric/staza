import Metal
import UIKit

/// Draws the last picture of an activity's video for its card, without the video: only what this one picture needs is
/// loaded and built.
final class TrailPictureMaker: Sendable {
    /// Three pixels a point on the widest iPhone.
    static let width = 1_200

    private let api: APIClient
    private let session: URLSession
    private let template: Template

    /// The address of the map tiles is asked for once.
    private actor Template {
        private var known: String?

        func value(_ load: () async throws -> String) async throws -> String {
            if let known { return known }
            let loaded = try await load()
            known = loaded
            return loaded
        }
    }

    /// Fetches map tiles. A tile the provider does not have stays dark; a bad connection or an answer like "too many
    /// requests" spoils the picture, because it would be kept with a hole.
    private actor Tiles {
        private let template: String
        private let session: URLSession
        private(set) var isBroken = false

        init(template: String, session: URLSession) {
            self.template = template
            self.session = session
        }

        func data(_ id: LightRideCity.TileID) async -> Data? {
            guard !isBroken, let url = LightRideTiles.url(id, template: template) else { return nil }
            do { return try await LightRideTiles.data(url, session) } catch is LightRideTiles.NotThere { return nil } catch {
                isBroken = true
                return nil
            }
        }
    }

    init(api: APIClient, session: URLSession = .shared) {
        self.api = api
        self.session = session
        template = Template()
    }

    func picture(of activity: String, style: LightStyle, framing: TrailFraming = .card) async throws -> UIImage {
        let allowed = CharacterSet.urlPathAllowed.subtracting(CharacterSet(charactersIn: "/"))
        let detail: ActivityDetail = try await api.get("/api/activities/\(activity.addingPercentEncoding(withAllowedCharacters: allowed) ?? activity)")
        return try await picture(of: detail, style: style, framing: framing)
    }

    func picture(of detail: ActivityDetail, style: LightStyle, framing: TrailFraming = .card) async throws -> UIImage {
        let source = LightRideSource(detail: detail)
        let work = Task.detached(priority: .utility) { [api, session, template] in
            guard let device = MTLCreateSystemDefaultDevice() else { throw LightRideModel.Failure.graphics }
            guard let route = source.route(.onScreen) else { throw LightRideModel.Failure.tooShort }
            let address = try await template.value {
                let basemap: Basemap = try await api.get("/api/world/basemap")
                guard let url = URL(string: basemap.styleUrl) else { throw LightRideModel.Failure.map }
                return try await LightRideTiles.template(styleURL: url, session: session)
            }
            try Task.checkCancellation()
            let field = LightField(route: route), timeline = LightRideTimeline(route: route, moments: source.moments(on: route))
            let gates = timeline.moments.filter(\.isHighlight).map(\.place)
            let plan = LightRideTilePlan(endOf: timeline, gates: gates, camera: TrailCamera(line: route.line, framing: framing))
            try Task.checkCancellation()

            // A small ride shows its real city, a large one the roads and towns around it.
            let tiles = Tiles(template: address, session: session)
            var overview: LightRideOverview?
            if !plan.isCompact {
                var built = LightRideOverview(route: route)
                let ids = LightRideOverview.tiles(for: route)
                let loaded = await withTaskGroup(of: (Int, Data?).self) { group in
                    for (index, id) in ids.enumerated() { group.addTask { (index, await tiles.data(id)) } }
                    return await group.reduce(into: [Int: Data]()) { $0[$1.0] = $1.1 }
                }
                for (index, id) in ids.enumerated() {
                    try Task.checkCancellation()
                    guard let data = loaded[index], let tile = try? VectorTile(data: data, layers: LightRideOverview.layers) else { continue }
                    built.add(tile, id: id, route: route)
                }
                overview = built
            }
            let stream = LightRideStream(device: device, plan: plan, route: route, field: field, gates: gates) { await tiles.data($0) }
            defer { stream.stop() }
            await stream.waitUntilReady(time: timeline.duration)
            try Task.checkCancellation()
            if await tiles.isBroken { throw LightRideModel.Failure.map }
            let renderer = try LightRideRenderer(device: device, timeline: timeline, field: field, overview: overview, stream: stream)
            renderer.style = style
            return try await Drawing(renderer, framing: framing).image()
        }
        return try await withTaskCancellationHandler { try await work.value } onCancel: { work.cancel() }
    }

    /// The end of a clip as a picture. Creating it draws, so the renderer must not be drawing elsewhere at that moment.
    struct Drawing: @unchecked Sendable {
        private let output: MTLTexture
        private let commands: MTLCommandBuffer

        init(_ renderer: LightRideRenderer, framing: TrailFraming, width: Int = TrailPictureMaker.width) throws {
            let descriptor = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: LightRideRenderer.outputFormat, width: width,
                                                                      height: Int((Float(width) / framing.aspect).rounded()), mipmapped: false)
            descriptor.usage = [.renderTarget, .shaderRead]
            descriptor.storageMode = .shared
            guard let output = renderer.device.makeTexture(descriptor: descriptor), let commands = renderer.queue.makeCommandBuffer() else {
                throw LightRideModel.Failure.graphics
            }
            renderer.encodeEnd(framing: framing, into: output, commands: commands)
            commands.commit()
            self.output = output
            self.commands = commands
        }

        func image() async throws -> UIImage {
            await commands.completed()
            if let error = commands.error { throw error }
            let info = CGImageAlphaInfo.noneSkipFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue, stride = output.width * 4
            guard let context = CGContext(data: nil, width: output.width, height: output.height, bitsPerComponent: 8, bytesPerRow: stride,
                                          space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: info), let data = context.data else {
                throw LightRideModel.Failure.graphics
            }
            output.getBytes(data, bytesPerRow: stride, from: MTLRegionMake2D(0, 0, output.width, output.height), mipmapLevel: 0)
            guard let image = context.makeImage() else { throw LightRideModel.Failure.graphics }
            return UIImage(cgImage: image)
        }
    }
}
