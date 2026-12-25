import Metal
import UIKit
import XCTest
@testable import Staza

/// Makes the films in the phone on the landing page: one ride with a highlight, in every light style. Not part of the normal suite.
/// `features/neon-landing-page/README.md` describes how to make them again.
final class LandingFilmTests: XCTestCase {
    func testMakeFilms() async throws {
        guard let folder = ProcessInfo.processInfo.environment["LANDING_FILM"] else { throw XCTSkip("Only by hand") }
        let device = try XCTUnwrap(MTLCreateSystemDefaultDevice())
        // The invented route of the sign-in screen, never the ride of a player.
        let route = try XCTUnwrap(LightRideRoute(coordinates: LitWorldResponse.decode(SignInFilmTests.route))), field = LightField(route: route)
        let template = try await LightRideTiles.template(styleURL: XCTUnwrap(URL(string: "https://tiles.openfreemap.org/styles/liberty")), session: .shared)
        var overview = LightRideOverview(route: route)
        for (id, data) in try await LightRideTiles.load(LightRideOverview.tiles(for: route), template: template, session: .shared) {
            overview.add(try VectorTile(data: data, layers: LightRideOverview.layers), id: id, route: route)
        }
        // A wide street, so the camera meets no house. Without a name: the film is the same in every language.
        let meters = route.length * 0.28
        let place = LightRideRoute.position(on: route.line, at: meters, within: route.stretch(at: meters))
        let highlight = LightRideMoment(kind: .highlight(length: 0), meters: meters, place: place, word: "100 km")
        let timeline = LightRideTimeline(route: route, moments: [highlight], mode: .highlights), gates = [place]
        let tiles = LightRideTileCache(template: template, session: .shared)
        let stream = LightRideStream(device: device, plan: LightRideTilePlan(timeline: timeline, gates: gates), route: route, field: field, gates: gates) { await tiles.data($0) }
        let renderer = try LightRideRenderer(device: device, timeline: timeline, field: field, overview: overview, stream: stream)
        print("LANDING_FILM seconds:", timeline.duration, "highlight:", timeline.times)

        let width = 540, height = 1_170, rate = 30.0
        let descriptor = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: LightRideRenderer.outputFormat, width: width, height: height, mipmapped: false)
        descriptor.usage = [.renderTarget, .shaderRead]
        descriptor.storageMode = .shared
        let output = try XCTUnwrap(device.makeTexture(descriptor: descriptor))
        for style in LightStyle.all {
            try FileManager.default.createDirectory(atPath: "\(folder)/\(style.id)", withIntermediateDirectories: true)
        }
        for index in 0..<Int(timeline.duration * rate) {
            let time = Double(index) / rate
            await stream.waitUntilReady(time: time)
            for style in LightStyle.all {
                renderer.style = style
                let commands = try XCTUnwrap(renderer.queue.makeCommandBuffer())
                renderer.encode(time: time, into: output, commands: commands)
                commands.commit()
                await commands.completed()
                let info = CGImageAlphaInfo.noneSkipFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue
                let context = try XCTUnwrap(CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                                                      space: XCTUnwrap(CGColorSpace(name: CGColorSpace.sRGB)), bitmapInfo: info))
                output.getBytes(try XCTUnwrap(context.data), bytesPerRow: width * 4, from: MTLRegionMake2D(0, 0, width, height), mipmapLevel: 0)
                let image = UIImage(cgImage: try XCTUnwrap(context.makeImage()))
                try image.pngData()?.write(to: URL(filePath: folder).appending(path: String(format: "\(style.id)/%04d.png", index)))
            }
        }
        let isComplete = await tiles.isComplete
        XCTAssertTrue(isComplete)
        stream.stop()
    }
}
