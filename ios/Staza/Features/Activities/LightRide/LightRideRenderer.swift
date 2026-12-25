import Foundation
import Metal
import simd

/// Draws the light ride with Metal: HDR scene, bloom, tone mapping. It draws a clip time into any
/// texture and keeps no playback state, so screen, stills and video export share it.
final class LightRideRenderer {
    enum SetupError: Error { case unavailable }

    static let outputFormat = MTLPixelFormat.bgra8Unorm
    private static let sceneFormat = MTLPixelFormat.rgba16Float
    private static let samples = 4
    private static let bloomLevels = 6

    /// Layout shared with `Uniforms` in the shaders.
    private struct Uniforms {
        var viewProjection = matrix_identity_float4x4
        var camera = SIMD4<Float>.zero, right = SIMD4<Float>.zero, up = SIMD4<Float>.zero, forward = SIMD4<Float>.zero
        var rider = SIMD4<Float>.zero, field = SIMD4<Float>.zero
        var windowA = SIMD4<Float>.zero, windowB = SIMD4<Float>.zero, windowC = SIMD4<Float>.zero
        var trail = SIMD4<Float>.zero, road = SIMD4<Float>.zero, haze = SIMD4<Float>.zero, skyTop = SIMD4<Float>.zero
    }

    private struct TrailVertex {
        var place: SIMD4<Float>
        var look: SIMD2<Float>
    }

    private struct Targets {
        var color: MTLTexture, resolved: MTLTexture, depth: MTLTexture
        var bloom: [MTLTexture]
    }

    let device: MTLDevice
    let queue: MTLCommandQueue
    let timeline: LightRideTimeline
    var style = LightStyle.sodium
    var reduceMotion = false

    private var pipelines: [String: MTLRenderPipelineState] = [:]
    private let depthWrite: MTLDepthStencilState, depthRead: MTLDepthStencilState, depthNone: MTLDepthStencilState
    private let field: LightField, fieldTexture: MTLTexture
    private let buildings: MTLBuffer?, buildingIndices: MTLBuffer?, buildingCount: Int
    private let roads: MTLBuffer?, roadIndices: MTLBuffer?, roadCount: Int
    private let water: MTLBuffer?, waterCount: Int
    private let lamps: MTLBuffer?, lampCount: Int
    private let trail: MTLBuffer, trailCount: Int
    private var targets: Targets?

    init(device: MTLDevice, route: LightRideRoute, field: LightField, city: LightRideCity) throws {
        guard let queue = device.makeCommandQueue() else { throw SetupError.unavailable }
        self.device = device
        self.queue = queue
        self.field = field
        timeline = LightRideTimeline(route: route)

        func buffer<T: BitwiseCopyable>(_ values: [T]) -> MTLBuffer? {
            values.isEmpty ? nil : device.makeBuffer(bytes: values, length: MemoryLayout<T>.stride * values.count, options: .storageModeShared)
        }
        buildings = buffer(city.buildings)
        buildingIndices = buffer(city.buildingIndices)
        buildingCount = city.buildingIndices.count
        roads = buffer(city.roads)
        roadIndices = buffer(city.roadIndices)
        roadCount = city.roadIndices.count
        water = buffer(city.water)
        waterCount = city.water.count
        lamps = buffer(city.lamps)
        lampCount = city.lamps.count

        let line = route.line
        let ribbon = line.indices.flatMap { index -> [TrailVertex] in
            let direction = simd_normalize(line[min(index + 1, line.count - 1)] - line[max(index - 1, 0)] + SIMD2(1e-5, 0))
            let normal = SIMD2(-direction.y, direction.x), meters = Float(index) * LightRideRoute.spacing
            return [Float(-1), 1].map { TrailVertex(place: SIMD4(lowHalf: line[index], highHalf: normal), look: SIMD2($0, meters)) }
        }
        guard let trail = buffer(ribbon) else { throw SetupError.unavailable }
        self.trail = trail
        trailCount = ribbon.count

        // Half floats: 32-bit float textures cannot be filtered on every iPhone.
        let texture = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .rg16Float, width: field.width, height: field.height, mipmapped: false)
        guard let fieldTexture = device.makeTexture(descriptor: texture) else { throw SetupError.unavailable }
        let halves = field.values.map { SIMD2<UInt16>(Self.half($0.x), Self.half($0.y)) }
        fieldTexture.replace(region: MTLRegionMake2D(0, 0, field.width, field.height), mipmapLevel: 0, withBytes: halves,
                             bytesPerRow: field.width * MemoryLayout<SIMD2<UInt16>>.stride)
        self.fieldTexture = fieldTexture

        func depth(_ compare: MTLCompareFunction, write: Bool) throws -> MTLDepthStencilState {
            let descriptor = MTLDepthStencilDescriptor()
            descriptor.depthCompareFunction = compare
            descriptor.isDepthWriteEnabled = write
            guard let state = device.makeDepthStencilState(descriptor: descriptor) else { throw SetupError.unavailable }
            return state
        }
        depthWrite = try depth(.less, write: true)
        depthRead = try depth(.less, write: false)
        depthNone = try depth(.always, write: false)
        try makePipelines()
    }

    /// Bit pattern of a non-negative half float (`Float16` does not exist on Intel Macs' simulators).
    private static func half(_ value: Float) -> UInt16 {
        guard value > 6.2e-5 else { return 0 }
        guard value < 65_000 else { return 0x7BFF }
        return UInt16(truncatingIfNeeded: (value.bitPattern >> 13) &- 0x1C000)
    }

    private enum Blend { case none, over, add }

    private func makePipelines() throws {
        let library = try device.makeLibrary(source: LightRideShaders.source, options: nil)
        func make(_ name: String, _ vertex: String, _ fragment: String, _ blend: Blend, format: MTLPixelFormat, scene: Bool) throws {
            let descriptor = MTLRenderPipelineDescriptor()
            descriptor.label = name
            descriptor.vertexFunction = library.makeFunction(name: vertex)
            descriptor.fragmentFunction = library.makeFunction(name: fragment)
            let color = descriptor.colorAttachments[0]!
            color.pixelFormat = format
            if blend != .none {
                color.isBlendingEnabled = true
                color.sourceRGBBlendFactor = blend == .add ? .one : .sourceAlpha
                color.destinationRGBBlendFactor = blend == .add ? .one : .oneMinusSourceAlpha
                color.sourceAlphaBlendFactor = .zero
                color.destinationAlphaBlendFactor = .one
            }
            if scene {
                descriptor.rasterSampleCount = Self.samples
                descriptor.depthAttachmentPixelFormat = .depth32Float
            }
            pipelines[name] = try device.makeRenderPipelineState(descriptor: descriptor)
        }
        let hdr = Self.sceneFormat
        try make("sky", "screenVertex", "skyFragment", .none, format: hdr, scene: true)
        try make("ground", "groundVertex", "groundFragment", .none, format: hdr, scene: true)
        try make("water", "waterVertex", "waterFragment", .none, format: hdr, scene: true)
        try make("road", "roadVertex", "roadFragment", .over, format: hdr, scene: true)
        try make("building", "buildingVertex", "buildingFragment", .none, format: hdr, scene: true)
        try make("trail", "trailVertex", "trailFragment", .add, format: hdr, scene: true)
        try make("lamp", "lampVertex", "spriteFragment", .add, format: hdr, scene: true)
        try make("rider", "riderVertex", "spriteFragment", .add, format: hdr, scene: true)
        try make("down", "screenVertex", "downFragment", .none, format: hdr, scene: false)
        try make("up", "screenVertex", "upFragment", .add, format: hdr, scene: false)
        try make("final", "screenVertex", "finalFragment", .none, format: Self.outputFormat, scene: false)
    }

    // MARK: Drawing

    func encode(time: Double, into output: MTLTexture, commands: MTLCommandBuffer) {
        guard let targets = prepareTargets(width: output.width, height: output.height) else { return }
        var uniforms = uniforms(time: time, aspect: Float(output.width) / Float(output.height))
        let size = MemoryLayout<Uniforms>.stride

        let pass = MTLRenderPassDescriptor()
        pass.colorAttachments[0].texture = targets.color
        pass.colorAttachments[0].resolveTexture = targets.resolved
        pass.colorAttachments[0].loadAction = .dontCare
        pass.colorAttachments[0].storeAction = .multisampleResolve
        pass.depthAttachment.texture = targets.depth
        pass.depthAttachment.loadAction = .clear
        pass.depthAttachment.storeAction = .dontCare
        pass.depthAttachment.clearDepth = 1
        guard let encoder = commands.makeRenderCommandEncoder(descriptor: pass) else { return }
        encoder.setVertexBytes(&uniforms, length: size, index: 0)
        encoder.setFragmentBytes(&uniforms, length: size, index: 0)
        encoder.setVertexTexture(fieldTexture, index: 0)
        encoder.setFragmentTexture(fieldTexture, index: 0)

        encoder.setDepthStencilState(depthNone)
        encoder.setRenderPipelineState(pipelines["sky"]!)
        encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
        encoder.setRenderPipelineState(pipelines["ground"]!)
        encoder.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4)
        if let water {
            encoder.setRenderPipelineState(pipelines["water"]!)
            encoder.setVertexBuffer(water, offset: 0, index: 1)
            encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: waterCount)
        }
        if let roads, let roadIndices {
            encoder.setRenderPipelineState(pipelines["road"]!)
            encoder.setVertexBuffer(roads, offset: 0, index: 1)
            encoder.drawIndexedPrimitives(type: .triangle, indexCount: roadCount, indexType: .uint32, indexBuffer: roadIndices, indexBufferOffset: 0)
        }
        if let buildings, let buildingIndices {
            encoder.setDepthStencilState(depthWrite)
            encoder.setRenderPipelineState(pipelines["building"]!)
            encoder.setVertexBuffer(buildings, offset: 0, index: 1)
            encoder.drawIndexedPrimitives(type: .triangle, indexCount: buildingCount, indexType: .uint32, indexBuffer: buildingIndices, indexBufferOffset: 0)
        }

        // The route: full where visible, faint through buildings.
        encoder.setRenderPipelineState(pipelines["trail"]!)
        encoder.setVertexBuffer(trail, offset: 0, index: 1)
        for (state, base) in [(depthNone, Float(0.16)), (depthRead, 0.84)] {
            var strength = base
            encoder.setDepthStencilState(state)
            encoder.setFragmentBytes(&strength, length: 4, index: 1)
            encoder.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: trailCount)
        }
        encoder.setDepthStencilState(depthRead)
        if let lamps {
            encoder.setRenderPipelineState(pipelines["lamp"]!)
            encoder.setVertexBuffer(lamps, offset: 0, index: 1)
            encoder.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4, instanceCount: lampCount)
        }
        encoder.setRenderPipelineState(pipelines["rider"]!)
        encoder.setDepthStencilState(depthNone)
        for look in [SIMD3<Float>(16, 0.55, 3), SIMD3<Float>(4.5, 4.5, 3)] {
            var values = [look.x, look.y, look.z]
            encoder.setVertexBytes(&values, length: 12, index: 1)
            encoder.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4)
        }
        encoder.endEncoding()

        // Bloom: shrink step by step, then add back up.
        var source = targets.resolved
        for (index, level) in targets.bloom.enumerated() {
            var first: Float = index == 0 ? 1 : 0
            screenPass("down", into: level, load: .dontCare, textures: [source], commands: commands) { $0.setFragmentBytes(&first, length: 4, index: 0) }
            source = level
        }
        for index in stride(from: targets.bloom.count - 2, through: 0, by: -1) {
            screenPass("up", into: targets.bloom[index], load: .load, textures: [targets.bloom[index + 1]], commands: commands)
        }
        screenPass("final", into: output, load: .dontCare, textures: [targets.resolved, targets.bloom[0]], commands: commands) {
            var gain: Float = 0.42
            $0.setFragmentBytes(&uniforms, length: size, index: 0)
            $0.setFragmentBytes(&gain, length: 4, index: 1)
        }
    }

    private func screenPass(_ name: String, into target: MTLTexture, load: MTLLoadAction, textures: [MTLTexture],
                            commands: MTLCommandBuffer, configure: (MTLRenderCommandEncoder) -> Void = { _ in }) {
        let pass = MTLRenderPassDescriptor()
        pass.colorAttachments[0].texture = target
        pass.colorAttachments[0].loadAction = load
        pass.colorAttachments[0].storeAction = .store
        guard let encoder = commands.makeRenderCommandEncoder(descriptor: pass) else { return }
        encoder.setRenderPipelineState(pipelines[name]!)
        for (index, texture) in textures.enumerated() { encoder.setFragmentTexture(texture, index: index) }
        configure(encoder)
        encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
        encoder.endEncoding()
    }

    private func prepareTargets(width: Int, height: Int) -> Targets? {
        if let targets, targets.resolved.width == width, targets.resolved.height == height { return targets }
        func texture(_ format: MTLPixelFormat, _ width: Int, _ height: Int, multisample: Bool = false) -> MTLTexture? {
            let descriptor = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: format, width: max(1, width), height: max(1, height), mipmapped: false)
            descriptor.usage = multisample ? .renderTarget : [.renderTarget, .shaderRead]
            descriptor.storageMode = .private
            if multisample {
                descriptor.textureType = .type2DMultisample
                descriptor.sampleCount = Self.samples
                // Never leaves tile memory on Apple GPUs.
                if device.supportsFamily(.apple2) { descriptor.storageMode = .memoryless }
            }
            return device.makeTexture(descriptor: descriptor)
        }
        guard let color = texture(Self.sceneFormat, width, height, multisample: true),
              let resolved = texture(Self.sceneFormat, width, height),
              let depth = texture(.depth32Float, width, height, multisample: true) else { return nil }
        let bloom = (1...Self.bloomLevels).compactMap { texture(Self.sceneFormat, width >> $0, height >> $0) }
        guard bloom.count == Self.bloomLevels else { return nil }
        targets = Targets(color: color, resolved: resolved, depth: depth, bloom: bloom)
        return targets
    }

    private func uniforms(time: Double, aspect: Float) -> Uniforms {
        let frame = timeline.frame(at: time, aspect: aspect, reduceMotion: reduceMotion)
        let forward = simd_normalize(frame.target - frame.eye)
        let right = simd_normalize(simd_cross(forward, SIMD3(0, 0, 1))), up = simd_cross(right, forward)
        let slope = tan(Float(62) * .pi / 360), near: Float = 3, far: Float = 14_000
        let view = simd_float4x4(columns: (
            SIMD4(right.x, up.x, -forward.x, 0), SIMD4(right.y, up.y, -forward.y, 0), SIMD4(right.z, up.z, -forward.z, 0),
            SIMD4(-simd_dot(right, frame.eye), -simd_dot(up, frame.eye), simd_dot(forward, frame.eye), 1)))
        let projection = simd_float4x4(columns: (
            SIMD4(1 / (slope * aspect), 0, 0, 0), SIMD4(0, 1 / slope, 0, 0),
            SIMD4(0, 0, far / (near - far), -1), SIMD4(0, 0, near * far / (near - far), 0)))
        var result = Uniforms()
        result.viewProjection = projection * view
        result.camera = SIMD4(frame.eye, Float(time))
        result.right = SIMD4(right, slope * aspect)
        result.up = SIMD4(up, slope)
        // Thinner haze from above, or the city would sink into it.
        result.forward = SIMD4(forward, 0.00085 * (1 - frame.rise) + 0.00012 * frame.rise)
        result.rider = SIMD4(frame.rider.x, frame.rider.y, 1.5, frame.ridden)
        result.field = SIMD4(field.minimum.x, field.minimum.y, 1 / field.size.x, 1 / field.size.y)
        result.windowA = SIMD4(style.windowA, style.effect.rawValue)
        result.windowB = SIMD4(style.windowB, frame.rise)
        result.windowC = SIMD4(style.windowC, 0)
        result.trail = SIMD4(style.trail, 0)
        result.road = SIMD4(style.road, 0)
        result.haze = SIMD4(style.haze, 0)
        result.skyTop = SIMD4(style.skyTop, 0)
        return result
    }
}
