import Foundation
import Metal
import simd

/// Draws one piece of the lit world into a texture with transparent background. Not for use from two
/// threads at a time.
final class LitWorldRenderer: @unchecked Sendable {
    enum SetupError: Error { case unavailable }

    private static let hdr = MTLPixelFormat.rgba16Float
    private static let samples = 4
    private static let bloomLevels = 5
    private static let lightShare = 4

    private struct Style { var windowA, windowB, windowC, trail, road, haze: SIMD4<Float> }
    private struct Uniforms {
        var frame: SIMD4<Float>, place: SIMD4<Float>
        var styles: (Style, Style, Style, Style)
    }
    private struct Targets {
        var width: Int, height: Int
        var reach, light, color, resolved, depth: MTLTexture
        var bloom: [MTLTexture]
    }

    let device: MTLDevice
    private let queue: MTLCommandQueue
    private var pipelines: [String: MTLRenderPipelineState] = [:]
    private let depthWrite: MTLDepthStencilState, depthRead: MTLDepthStencilState, depthNone: MTLDepthStencilState
    private var targets: Targets?

    init(device: MTLDevice) throws {
        guard let queue = device.makeCommandQueue() else { throw SetupError.unavailable }
        self.device = device
        self.queue = queue
        func depth(_ compare: MTLCompareFunction, write: Bool) throws -> MTLDepthStencilState {
            let descriptor = MTLDepthStencilDescriptor()
            descriptor.depthCompareFunction = compare
            descriptor.isDepthWriteEnabled = write
            guard let state = device.makeDepthStencilState(descriptor: descriptor) else { throw SetupError.unavailable }
            return state
        }
        depthWrite = try depth(.lessEqual, write: true)
        depthRead = try depth(.lessEqual, write: false)
        depthNone = try depth(.always, write: false)
        try makePipelines()
    }

    private enum Blend { case none, over, add, max, layer }

    private func makePipelines() throws {
        let library = try device.makeLibrary(source: LitWorldShaders.source, options: nil)
        func make(_ name: String, _ vertex: String, _ fragment: String, _ blend: Blend, format: MTLPixelFormat = LitWorldRenderer.hdr, scene: Bool = false) throws {
            let descriptor = MTLRenderPipelineDescriptor()
            descriptor.label = name
            descriptor.vertexFunction = library.makeFunction(name: vertex)
            descriptor.fragmentFunction = library.makeFunction(name: fragment)
            let color = descriptor.colorAttachments[0]!
            color.pixelFormat = format
            color.isBlendingEnabled = blend != .none
            color.sourceRGBBlendFactor = .one
            color.sourceAlphaBlendFactor = .one
            let rest: MTLBlendFactor = switch blend { case .over: .oneMinusSourceAlpha; case .layer: .oneMinusSource1Color; default: .one }
            color.destinationRGBBlendFactor = rest
            color.destinationAlphaBlendFactor = blend == .layer ? .oneMinusSource1Alpha : rest
            if blend == .max { color.rgbBlendOperation = .max; color.alphaBlendOperation = .max }
            if scene {
                descriptor.rasterSampleCount = Self.samples
                descriptor.depthAttachmentPixelFormat = .depth32Float
            }
            pipelines[name] = try device.makeRenderPipelineState(descriptor: descriptor)
        }
        try make("reach", "reachVertex", "reachFragment", .max, format: .r16Float)
        try make("layer", "screenVertex", "layerFragment", .layer)
        try make("ground", "screenVertex", "groundFragment", .add, scene: true)
        try make("water", "waterVertex", "waterFragment", .over, scene: true)
        try make("road", "roadVertex", "roadFragment", .add, scene: true)
        try make("building", "buildingVertex", "buildingFragment", .over, scene: true)
        try make("lamp", "lampVertex", "spriteFragment", .add, scene: true)
        try make("trail", "trailVertex", "trailFragment", .over, scene: true)
        try make("mark", "markVertex", "markFragment", .add, scene: true)
        try make("down", "screenVertex", "downFragment", .none)
        try make("up", "screenVertex", "upFragment", .add)
        try make("final", "screenVertex", "finalFragment", .none, format: .rgba8Unorm)
    }

    /// Pixels with premultiplied alpha, 8 bits each for red, green, blue, alpha.
    func draw(_ scene: LitWorldScene) -> (pixels: [UInt8], width: Int, height: Int)? {
        let frame = scene.frame, size = frame.pixels
        let width = Int((frame.points.x * frame.scale).rounded()), height = Int((frame.points.y * frame.scale).rounded())
        let descriptor = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .rgba8Unorm, width: width, height: height, mipmapped: false)
        descriptor.usage = .renderTarget
        descriptor.storageMode = .shared
        guard let targets = prepareTargets(width: Int(size.x.rounded()), height: Int(size.y.rounded())), let output = device.makeTexture(descriptor: descriptor),
              let commands = queue.makeCommandBuffer() else { return nil }

        func wrapped(_ value: Double) -> Float { Float((value * frame.world).truncatingRemainder(dividingBy: 40_000)) }
        let styles = LightStyle.all.map { style in
            Style(windowA: SIMD4(style.windowA, style.effect.rawValue), windowB: SIMD4(style.windowB, 0), windowC: SIMD4(style.windowC, 0),
                  trail: SIMD4(style.trail, 0), road: SIMD4(style.road, 0), haze: SIMD4(style.haze, 0))
        }
        var uniforms = Uniforms(frame: SIMD4(Float(size.x), Float(size.y), Float(frame.scale), Float(frame.pixelsPerMeter)),
                                place: SIMD4(wrapped(frame.low.x), wrapped(frame.low.y), 0, 0), styles: (styles[0], styles[1], styles[2], styles[3]))
        let length = MemoryLayout<Uniforms>.stride
        func buffer<T: BitwiseCopyable>(_ values: [T]) -> MTLBuffer? {
            values.isEmpty ? nil : device.makeBuffer(bytes: values, length: MemoryLayout<T>.stride * values.count, options: .storageModeShared)
        }

        // Rides in order, so the newest one decides the colour where several meet.
        clear(targets.light, commands)
        if let pieces = buffer(scene.pieces) {
            // From far away the light reaches further than close up. What it reaches close up goes on top,
            // so a quarter does not change its colour while zooming.
            for var reach in scene.reach > scene.nearReach * 1.1 ? [scene.reach, scene.nearReach] : [scene.reach] {
                for group in scene.groups {
                    self.pass(into: targets.reach, load: .clear, commands) { encoder in
                        encoder.setRenderPipelineState(pipelines["reach"]!)
                        encoder.setVertexBytes(&uniforms, length: length, index: 0)
                        encoder.setVertexBuffer(pieces, offset: 0, index: 1)
                        encoder.setVertexBytes(&reach, length: 4, index: 2)
                        encoder.setFragmentBytes(&reach, length: 4, index: 2)
                        encoder.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4, instanceCount: group.pieces.count, baseInstance: group.pieces.lowerBound)
                    }
                    var style = Int32(group.style)
                    self.pass(into: targets.light, load: .load, commands) { encoder in
                        encoder.setRenderPipelineState(pipelines["layer"]!)
                        encoder.setFragmentTexture(targets.reach, index: 0)
                        encoder.setFragmentBytes(&style, length: 4, index: 0)
                        encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
                    }
                }
            }
        }

        let pass = MTLRenderPassDescriptor()
        pass.colorAttachments[0].texture = targets.color
        pass.colorAttachments[0].resolveTexture = targets.resolved
        pass.colorAttachments[0].loadAction = .clear
        pass.colorAttachments[0].clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 0)
        pass.colorAttachments[0].storeAction = .multisampleResolve
        pass.depthAttachment.texture = targets.depth
        pass.depthAttachment.loadAction = .clear
        pass.depthAttachment.storeAction = .dontCare
        pass.depthAttachment.clearDepth = 1
        guard let encoder = commands.makeRenderCommandEncoder(descriptor: pass) else { return nil }
        encoder.setVertexBytes(&uniforms, length: length, index: 0)
        encoder.setFragmentBytes(&uniforms, length: length, index: 0)
        encoder.setVertexTexture(targets.light, index: 0)
        encoder.setFragmentTexture(targets.light, index: 0)
        encoder.setDepthStencilState(depthNone)
        encoder.setRenderPipelineState(pipelines["ground"]!)
        encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
        func triangles(_ name: String, _ vertices: MTLBuffer?, _ count: Int) {
            guard let vertices else { return }
            encoder.setRenderPipelineState(pipelines[name]!)
            encoder.setVertexBuffer(vertices, offset: 0, index: 1)
            encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: count)
        }
        triangles("water", buffer(scene.water), scene.water.count)
        triangles("road", buffer(scene.roads), scene.roads.count)
        encoder.setDepthStencilState(depthWrite)
        triangles("building", buffer(scene.buildings), scene.buildings.count)
        if let lamps = buffer(scene.lamps) {
            encoder.setDepthStencilState(depthNone)
            encoder.setRenderPipelineState(pipelines["lamp"]!)
            encoder.setVertexBuffer(lamps, offset: 0, index: 1)
            encoder.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4, instanceCount: scene.lamps.count)
        }
        if let trail = buffer(scene.trail) {
            var points = Float(frame.zoom < 9 ? 4.5 : frame.zoom < 12 ? 6 : frame.zoom < 15 ? 8 : 12)
            points *= Float(frame.scale)
            encoder.setRenderPipelineState(pipelines["trail"]!)
            encoder.setVertexBuffer(trail, offset: 0, index: 1)
            encoder.setVertexBytes(&points, length: 4, index: 2)
            // Full on the road, faint through houses.
            var passes: [(MTLDepthStencilState, Float)] = [(depthNone, 1)]
            if !scene.buildings.isEmpty { passes = [(depthNone, 0.3), (depthRead, 1)] }
            for (state, share) in passes {
                var strength = share
                encoder.setDepthStencilState(state)
                encoder.setFragmentBytes(&strength, length: 4, index: 1)
                for strip in scene.strips { encoder.drawPrimitives(type: .triangleStrip, vertexStart: strip.lowerBound, vertexCount: strip.count) }
            }
        }
        if let marks = buffer(scene.marks) {
            encoder.setDepthStencilState(depthNone)
            encoder.setRenderPipelineState(pipelines["mark"]!)
            encoder.setVertexBuffer(marks, offset: 0, index: 1)
            encoder.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4, instanceCount: scene.marks.count)
        }
        encoder.endEncoding()

        var source = targets.resolved
        for (index, level) in targets.bloom.enumerated() {
            var first: Float = index == 0 ? 1 : 0
            screen("down", into: level, load: .dontCare, [source], commands) { $0.setFragmentBytes(&first, length: 4, index: 0) }
            source = level
        }
        for index in stride(from: targets.bloom.count - 2, through: 0, by: -1) {
            screen("up", into: targets.bloom[index], load: .load, [targets.bloom[index + 1]], commands)
        }
        let margin = SIMD2<Float>(LitWorldFrame.margin * frame.scale / size)
        var crop = SIMD4(margin.x, margin.y, 1 - 2 * margin.x, 1 - 2 * margin.y)
        screen("final", into: output, load: .dontCare, [targets.resolved, targets.bloom[0], targets.bloom[Self.bloomLevels - 1]], commands) {
            $0.setFragmentBytes(&uniforms, length: length, index: 0)
            $0.setFragmentBytes(&crop, length: 16, index: 1)
        }
        commands.commit()
        commands.waitUntilCompleted()
        guard commands.status == .completed else { return nil }
        var pixels = [UInt8](repeating: 0, count: width * height * 4)
        output.getBytes(&pixels, bytesPerRow: width * 4, from: MTLRegionMake2D(0, 0, width, height), mipmapLevel: 0)
        return (pixels, width, height)
    }

    private func clear(_ texture: MTLTexture, _ commands: MTLCommandBuffer) { pass(into: texture, load: .clear, commands) { _ in } }

    private func pass(into target: MTLTexture, load: MTLLoadAction, _ commands: MTLCommandBuffer, draw: (MTLRenderCommandEncoder) -> Void) {
        let pass = MTLRenderPassDescriptor()
        pass.colorAttachments[0].texture = target
        pass.colorAttachments[0].loadAction = load
        pass.colorAttachments[0].clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 0)
        pass.colorAttachments[0].storeAction = .store
        guard let encoder = commands.makeRenderCommandEncoder(descriptor: pass) else { return }
        draw(encoder)
        encoder.endEncoding()
    }

    private func screen(_ name: String, into target: MTLTexture, load: MTLLoadAction, _ textures: [MTLTexture], _ commands: MTLCommandBuffer,
                        configure: (MTLRenderCommandEncoder) -> Void = { _ in }) {
        pass(into: target, load: load, commands) { encoder in
            encoder.setRenderPipelineState(pipelines[name]!)
            for (index, texture) in textures.enumerated() { encoder.setFragmentTexture(texture, index: index) }
            configure(encoder)
            encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
        }
    }

    private func prepareTargets(width: Int, height: Int) -> Targets? {
        if let targets, targets.width == width, targets.height == height { return targets }
        func texture(_ format: MTLPixelFormat, _ width: Int, _ height: Int, multisample: Bool = false) -> MTLTexture? {
            let descriptor = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: format, width: max(1, width), height: max(1, height), mipmapped: false)
            descriptor.usage = multisample ? .renderTarget : [.renderTarget, .shaderRead]
            descriptor.storageMode = .private
            if multisample {
                descriptor.textureType = .type2DMultisample
                descriptor.sampleCount = Self.samples
                if device.supportsFamily(.apple2) { descriptor.storageMode = .memoryless }
            }
            return device.makeTexture(descriptor: descriptor)
        }
        guard let reach = texture(.r16Float, width / Self.lightShare, height / Self.lightShare),
              let light = texture(Self.hdr, width / Self.lightShare, height / Self.lightShare),
              let color = texture(Self.hdr, width, height, multisample: true), let resolved = texture(Self.hdr, width, height),
              let depth = texture(.depth32Float, width, height, multisample: true) else { return nil }
        let bloom = (1...Self.bloomLevels).compactMap { texture(Self.hdr, width >> $0, height >> $0) }
        guard bloom.count == Self.bloomLevels else { return nil }
        targets = Targets(width: width, height: height, reach: reach, light: light, color: color, resolved: resolved, depth: depth, bloom: bloom)
        return targets
    }
}
