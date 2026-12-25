import Foundation
import Metal
import os
import simd

/// Draws the light ride with Metal: HDR scene, bloom, tone mapping. It draws a clip time into any
/// texture and keeps no playback state, so screen, stills and video export share it. Not for use
/// from two threads at a time.
final class LightRideRenderer: @unchecked Sendable {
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
        var scale = SIMD4<Float>.zero, view = SIMD4<Float>.zero
        var waves: (Wave, Wave, Wave, Wave) = (.init(), .init(), .init(), .init())
    }

    private struct Wave {
        /// Centre xy, radius, strength of the front.
        var place = SIMD4<Float>.zero
        /// Reach, strength of the light it leaves.
        var look = SIMD4<Float>.zero
    }

    private struct TrailVertex {
        var place: SIMD4<Float>
        /// Side, ridden metres, 1 on a highlight.
        var look: SIMD4<Float>
    }

    /// The route at one level of detail, one strip per stretch.
    private struct Trail {
        var buffer: MTLBuffer
        var strips: [Range<Int>]
    }

    /// `ShapeIn`, `GateIn`, `WordIn` and `MarkIn` in the shaders are all two vectors.
    private struct Pair {
        var place: SIMD4<Float>
        var look: SIMD4<Float>
    }

    private struct Word {
        var label: LightRideLabel
        var moment: Int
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

    private let pipelines: [String: MTLRenderPipelineState]
    private let depthWrite: MTLDepthStencilState, depthRead: MTLDepthStencilState, depthNone: MTLDepthStencilState
    private let field: LightField, fieldTexture: MTLTexture
    let stream: LightRideStream?
    private let isCompact: Bool
    private let trails: [Trail]
    private let overviewRoads: MTLBuffer?, overviewRoadCount: Int
    private let overviewWater: MTLBuffer?, overviewWaterCount: Int
    private let overviewLights: MTLBuffer?, overviewLightCount: Int
    private let shapes: [LightRideMoment.Shape: (buffer: MTLBuffer, count: Int)]
    private let names: [Word]
    /// The large words in the gates.
    private let words: [Word]
    private let fountains: MTLBuffer?
    private let fountainCount: Int
    private var targets: Targets?

    /// Without a stream there is no city.
    init(device: MTLDevice, timeline: LightRideTimeline, field: LightField, overview: LightRideOverview? = nil,
         stream: LightRideStream? = nil) throws {
        guard let queue = device.makeCommandQueue() else { throw SetupError.unavailable }
        self.device = device
        self.queue = queue
        self.field = field
        self.timeline = timeline
        self.stream = stream
        isCompact = stream?.plan.isCompact ?? false

        func buffer<T: BitwiseCopyable>(_ values: [T]) -> MTLBuffer? {
            values.isEmpty ? nil : device.makeBuffer(bytes: values, length: MemoryLayout<T>.stride * values.count, options: .storageModeShared)
        }
        overviewRoads = buffer(overview?.roads ?? [])
        overviewRoadCount = overview?.roads.count ?? 0
        overviewWater = buffer(overview?.water ?? [])
        overviewWaterCount = overview?.water.count ?? 0
        overviewLights = buffer(overview?.lights ?? [])
        overviewLightCount = overview?.lights.count ?? 0

        let highlights = timeline.moments.filter(\.isHighlight)
        // Coarser lines for greater heights: a wide ribbon folds over itself in every small bend.
        trails = try [(1, 0), (8, 8), (40, 40)].map { step, radius in
            var ribbon: [TrailVertex] = [], strips: [Range<Int>] = []
            for stretch in timeline.route.stretches {
                let line = Self.coarse(timeline.route.line, stretch, step: step, radius: radius), first = ribbon.count
                for index in line.indices {
                    let direction = simd_normalize(line[min(index + 1, line.count - 1)].place - line[max(index - 1, 0)].place + SIMD2(1e-5, 0))
                    let normal = SIMD2(-direction.y, direction.x), meters = line[index].meters
                    let isHighlight: Float = highlights.contains { meters >= $0.meters && meters <= $0.endMeters } ? 1 : 0
                    for side in [Float(-1), 1] {
                        ribbon.append(TrailVertex(place: SIMD4(lowHalf: line[index].place, highHalf: normal), look: SIMD4(side, meters, isHighlight, 0)))
                    }
                }
                strips.append(first..<ribbon.count)
            }
            guard let buffer = buffer(ribbon) else { throw SetupError.unavailable }
            return Trail(buffer: buffer, strips: strips)
        }

        var shapes: [LightRideMoment.Shape: (buffer: MTLBuffer, count: Int)] = [:]
        for case .find(let shape) in timeline.moments.map(\.kind) where shapes[shape] == nil {
            let points = LightRideShapes.points(shape)
            if let points = buffer(points).map({ ($0, points.count) }) { shapes[shape] = points }
        }
        self.shapes = shapes
        // One name at a time, the staged ones first.
        var named: [Int] = []
        for index in timeline.staged + timeline.moments.indices.filter({ !timeline.staged.contains($0) && timeline.moments[$0].isNew }) {
            guard let time = timeline.times[index], !timeline.moments[index].name.isEmpty,
                  named.allSatisfy({ abs(timeline.times[$0]! - time) > Self.nameSeconds }) else { continue }
            named.append(index)
        }
        names = named.compactMap { index in LightRideLabel(timeline.moments[index].name, device: device, queue: queue).map { Word(label: $0, moment: index) } }
        words = timeline.moments.indices.compactMap { index in
            guard timeline.moments[index].isHighlight, timeline.times[index] != nil else { return nil }
            return LightRideLabel(timeline.moments[index].word, device: device, queue: queue, heavy: true).map { Word(label: $0, moment: index) }
        }
        let fountains = Self.fountains(timeline)
        self.fountains = buffer(fountains)
        fountainCount = fountains.count

        // Fixed point: half floats would round to 64 m after 100 km, and 32-bit floats cannot be filtered on every iPhone.
        let texture = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .rgba16Unorm, width: field.width, height: field.height, mipmapped: false)
        guard let fieldTexture = device.makeTexture(descriptor: texture) else { throw SetupError.unavailable }
        fieldTexture.replace(region: MTLRegionMake2D(0, 0, field.width, field.height), mipmapLevel: 0, withBytes: field.values,
                             bytesPerRow: field.width * MemoryLayout<SIMD4<UInt16>>.stride)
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
        pipelines = try Self.pipelines(device)
    }

    private static func coarse(_ line: [SIMD2<Float>], _ stretch: Range<Int>, step: Int, radius: Int) -> [(place: SIMD2<Float>, meters: Float)] {
        var indices = Array(stride(from: stretch.lowerBound, to: stretch.upperBound, by: step))
        if indices[indices.count - 1] != stretch.upperBound - 1 { indices.append(stretch.upperBound - 1) }
        return indices.map { index in
            let reach = min(radius, index - stretch.lowerBound, stretch.upperBound - 1 - index)
            return (line[(index - reach)...(index + reach)].reduce(.zero, +) / Float(2 * reach + 1), Float(index) * LightRideRoute.spacing)
        }
    }

    /// Longer than a name is shown, so two never overlap.
    private static let nameSeconds = 3.0
    private static let shapeLead: Float = 0.5

    private enum Blend { case none, over, add }

    private static let known = OSAllocatedUnfairLock(uncheckedState: [UInt64: [String: MTLRenderPipelineState]]())

    /// Compiled once: every clip and every still picture uses the same ones.
    private static func pipelines(_ device: MTLDevice) throws -> [String: MTLRenderPipelineState] {
        try known.withLockUnchecked { known in
            if let pipelines = known[device.registryID] { return pipelines }
            let made = try makePipelines(device)
            known[device.registryID] = made
            return made
        }
    }

    private static func makePipelines(_ device: MTLDevice) throws -> [String: MTLRenderPipelineState] {
        var pipelines: [String: MTLRenderPipelineState] = [:]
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
        try make("shape", "shapeVertex", "shapeFragment", .add, format: hdr, scene: true)
        try make("gate", "gateVertex", "gateFragment", .add, format: hdr, scene: true)
        try make("fountain", "fountainVertex", "spriteFragment", .add, format: hdr, scene: true)
        try make("word", "wordVertex", "wordFragment", .add, format: hdr, scene: true)
        try make("mark", "markVertex", "markFragment", .add, format: hdr, scene: true)
        try make("overviewRoad", "overviewRoadVertex", "overviewRoadFragment", .add, format: hdr, scene: true)
        try make("overviewWater", "overviewWaterVertex", "overviewWaterFragment", .over, format: hdr, scene: true)
        try make("overviewLight", "overviewLightVertex", "spriteFragment", .add, format: hdr, scene: true)
        try make("rider", "riderVertex", "spriteFragment", .add, format: hdr, scene: true)
        try make("down", "screenVertex", "downFragment", .none, format: hdr, scene: false)
        try make("up", "screenVertex", "upFragment", .add, format: hdr, scene: false)
        try make("final", "screenVertex", "finalFragment", .none, format: Self.outputFormat, scene: false)
        return pipelines
    }

    // MARK: Drawing

    func encode(time: Double, into output: MTLTexture, commands: MTLCommandBuffer) {
        let aspect = Float(output.width) / Float(output.height)
        encode(timeline.frame(at: time, aspect: aspect, reduceMotion: reduceMotion), time: time, into: output, commands: commands)
    }

    /// The end of the clip as a still picture with the trail where `framing` wants it.
    func encodeEnd(framing: TrailFraming, into output: MTLTexture, commands: MTLCommandBuffer) {
        let time = timeline.duration, camera = TrailCamera(line: timeline.route.line, framing: framing)
        var frame = timeline.frame(at: time, aspect: framing.aspect, reduceMotion: true)
        (frame.eye, frame.target) = (camera.eye, camera.target)
        encode(frame, time: time, into: output, commands: commands)
    }

    func encode(_ frame: LightRideTimeline.Frame, time: Double, into output: MTLTexture, commands: MTLCommandBuffer) {
        guard let targets = prepareTargets(width: output.width, height: output.height) else { return }
        let aspect = Float(output.width) / Float(output.height)
        var uniforms = uniforms(frame, time: time, aspect: aspect)
        let meshes = stream?.visible(at: time) ?? []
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
        encoder.setRenderPipelineState(pipelines["water"]!)
        for mesh in meshes {
            guard let water = mesh.water else { continue }
            encoder.setVertexBuffer(water, offset: 0, index: 1)
            encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: mesh.waterCount)
        }
        let showsOverview = uniforms.view.x > 0.002
        if showsOverview, let overviewWater {
            encoder.setRenderPipelineState(pipelines["overviewWater"]!)
            encoder.setVertexBuffer(overviewWater, offset: 0, index: 1)
            encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: overviewWaterCount)
        }
        encoder.setRenderPipelineState(pipelines["road"]!)
        for mesh in meshes {
            guard let roads = mesh.roads, let indices = mesh.roadIndices else { continue }
            encoder.setVertexBuffer(roads, offset: 0, index: 1)
            encoder.drawIndexedPrimitives(type: .triangle, indexCount: mesh.roadCount, indexType: .uint32, indexBuffer: indices, indexBufferOffset: 0)
        }
        if showsOverview, let overviewRoads {
            encoder.setRenderPipelineState(pipelines["overviewRoad"]!)
            encoder.setVertexBuffer(overviewRoads, offset: 0, index: 1)
            encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: overviewRoadCount)
        }
        encoder.setDepthStencilState(depthWrite)
        encoder.setRenderPipelineState(pipelines["building"]!)
        for mesh in meshes {
            guard let buildings = mesh.buildings, let indices = mesh.buildingIndices else { continue }
            encoder.setVertexBuffer(buildings, offset: 0, index: 1)
            encoder.drawIndexedPrimitives(type: .triangle, indexCount: mesh.buildingCount, indexType: .uint32, indexBuffer: indices, indexBufferOffset: 0)
        }

        // The route: full where visible, faint through buildings.
        encoder.setRenderPipelineState(pipelines["trail"]!)
        let middle = Float(LightRideTimeline.smootherstep(Double((frame.eye.z - 900) / 1_600)))
        let far = Float(LightRideTimeline.smootherstep(Double((frame.eye.z - 5_000) / 6_000)))
        for (trail, share) in zip(trails, [1 - middle, middle * (1 - far), far]) where share > 0.002 {
            encoder.setVertexBuffer(trail.buffer, offset: 0, index: 1)
            for (state, base) in [(depthNone, Float(0.16)), (depthRead, 0.84)] {
                var strength = base * share
                encoder.setDepthStencilState(state)
                encoder.setFragmentBytes(&strength, length: 4, index: 1)
                for strip in trail.strips { encoder.drawPrimitives(type: .triangleStrip, vertexStart: strip.lowerBound, vertexCount: strip.count) }
            }
        }
        encoder.setDepthStencilState(depthRead)
        encoder.setRenderPipelineState(pipelines["lamp"]!)
        for mesh in meshes {
            guard let lamps = mesh.lamps else { continue }
            encoder.setVertexBuffer(lamps, offset: 0, index: 1)
            encoder.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4, instanceCount: mesh.lampCount)
        }
        if showsOverview, let overviewLights {
            encoder.setRenderPipelineState(pipelines["overviewLight"]!)
            encoder.setVertexBuffer(overviewLights, offset: 0, index: 1)
            encoder.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4, instanceCount: overviewLightCount)
        }
        encodeMoments(encoder, frame: frame, time: time)
        encoder.setRenderPipelineState(pipelines["rider"]!)
        encoder.setDepthStencilState(depthNone)
        for look in [SIMD3<Float>(16, 0.55, 3), SIMD3<Float>(4.5, 4.5, 3)] {
            var values = [look.x, look.y, look.z]
            encoder.setVertexBytes(&values, length: 12, index: 1)
            encoder.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4)
        }
        encodeWords(encoder, frame: frame, uniforms: uniforms, time: time, aspect: aspect)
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

    // MARK: Moments

    /// Seconds since a moment; nil when the clip does not ride past it.
    private func since(_ index: Int, _ time: Double) -> Float? { timeline.times[index].map { Float(time - $0) } }

    private func encodeMoments(_ encoder: MTLRenderCommandEncoder, frame: LightRideTimeline.Frame, time: Double) {
        let near = 1 - Float(LightRideTimeline.smootherstep(Double((frame.eye.z - 700) / 1_500)))
        if near > 0.002 {
            encoder.setRenderPipelineState(pipelines["gate"]!)
            for (index, moment) in timeline.moments.enumerated() where moment.isHighlight {
                guard let since = since(index, time), since > -3, since < 1.4 else { continue }
                let heading = timeline.route.heading(at: moment.meters), presence = Self.step(-2.7, -1.9, since) * near
                var gate = Pair(place: SIMD4(moment.place.x, moment.place.y, 0, atan2(heading.y, heading.x)), look: SIMD4(since, presence, moment.isMain ? 28 : 21, moment.isMain ? 53 : 40))
                encoder.setVertexBytes(&gate, length: MemoryLayout<Pair>.stride, index: 1)
                encoder.setFragmentBytes(&gate, length: MemoryLayout<Pair>.stride, index: 1)
                for state in [depthNone, depthRead] {
                    encoder.setDepthStencilState(state)
                    encoder.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4)
                }
            }
            if let fountains, let main = timeline.moments.firstIndex(where: \.isMain), let since = since(main, time), since > 0, since < 3.4 {
                encoder.setRenderPipelineState(pipelines["fountain"]!)
                encoder.setVertexBuffer(fountains, offset: 0, index: 1)
                encoder.setDepthStencilState(depthRead)
                var state = SIMD2(since, near)
                encoder.setVertexBytes(&state, length: MemoryLayout<SIMD2<Float>>.stride, index: 2)
                encoder.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4, instanceCount: fountainCount * Self.sparks)
            }
            encoder.setRenderPipelineState(pipelines["shape"]!)
            for (index, moment) in timeline.moments.enumerated() {
                guard case .find(let kind) = moment.kind, let shape = shapes[kind], let since = since(index, time), since > -3.6, since < 9 else { continue }
                // Its points never get smaller than a pixel: from far away they would melt into one bright ball.
                let clear = 1 - Self.step(1_400, 2_200, simd_distance(SIMD3(moment.place, 0), frame.eye))
                guard clear > 0.002 else { continue }
                let heading = timeline.route.heading(at: moment.meters)
                var pair = Pair(place: SIMD4(moment.place.x, moment.place.y, 3, atan2(-heading.x, heading.y)),
                                // Lights up shortly before the rider is there, while all of it is in the picture.
                                look: SIMD4(since + Self.shapeLead, Self.step(-3.4, -1.7, since) * near * clear, kind == .peak || kind == .pass ? 58 : 48, moment.isNew ? 0 : 1))
                encoder.setVertexBuffer(shape.buffer, offset: 0, index: 1)
                encoder.setVertexBytes(&pair, length: MemoryLayout<Pair>.stride, index: 2)
                // Shines a little through the houses in front of it.
                for (state, base) in [(depthNone, Float(0.35)), (depthRead, 0.75)] {
                    var strength = base
                    encoder.setDepthStencilState(state)
                    encoder.setFragmentBytes(&strength, length: 4, index: 1)
                    encoder.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4, instanceCount: shape.count)
                }
            }
        }

        // From high above, moments are stars: waiting ones faint, reached ones bright.
        let high = Self.step(900, 3_200, frame.eye.z)
        let marks = high < 0.002 ? [] : timeline.moments.enumerated().filter { $0.element.kind != .city }.map { index, moment -> Pair in
            let since = since(index, time) ?? .infinity, isReached = frame.ridden >= moment.meters
            let flare = since >= 0 ? 1 + 1.4 * exp(-since * 2.5) : 1
            return Pair(place: SIMD4(moment.place.x, moment.place.y, 25, moment.isHighlight ? 0.036 : 0.030),
                        look: SIMD4(high * (isReached ? 1.5 * flare : 0.22), since >= 0 ? min(1, since / 0.9) : 1, 0, 0))
        }
        if !marks.isEmpty, let buffer = device.makeBuffer(bytes: marks, length: MemoryLayout<Pair>.stride * marks.count, options: .storageModeShared) {
            encoder.setDepthStencilState(depthNone)
            encoder.setRenderPipelineState(pipelines["mark"]!)
            encoder.setVertexBuffer(buffer, offset: 0, index: 1)
            encoder.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4, instanceCount: marks.count)
        }
    }

    /// Names hang above their place and stay in the picture when the camera passes it.
    private func encodeWords(_ encoder: MTLRenderCommandEncoder, frame: LightRideTimeline.Frame, uniforms: Uniforms, time: Double, aspect: Float) {
        encoder.setRenderPipelineState(pipelines["word"]!)
        encoder.setDepthStencilState(depthNone)
        func draw(_ label: LightRideLabel, above place: SIMD3<Float>, rest: SIMD2<Float>, settle: Float, height: Float, strength: Float, sweep: Float, warmth: Float) {
            let clip = uniforms.viewProjection * SIMD4(place - frame.eye, 1)
            var spot = clip.w > 1 ? SIMD2(clip.x, clip.y) / clip.w : rest
            spot = simd_mix(spot, rest, SIMD2(repeating: settle))
            let half = min(height, 0.94 * aspect / label.aspect), wide = half * label.aspect / aspect
            spot.x = min(max(0, 0.98 - wide), max(-max(0, 0.98 - wide), spot.x))
            spot.y = min(0.72, max(-0.35, spot.y))
            let depth: Float = 60, right = SIMD3(uniforms.right.x, uniforms.right.y, uniforms.right.z), up = SIMD3(uniforms.up.x, uniforms.up.y, uniforms.up.z)
            let forward = SIMD3(uniforms.forward.x, uniforms.forward.y, uniforms.forward.z)
            let middle = frame.eye + (forward + right * spot.x * uniforms.right.w + up * spot.y * uniforms.up.w) * depth
            let scale = half * uniforms.up.w * depth
            var word = Pair(place: SIMD4(middle, strength), look: SIMD4(scale * label.aspect, scale, sweep, warmth))
            encoder.setVertexBytes(&word, length: MemoryLayout<Pair>.stride, index: 1)
            encoder.setFragmentBytes(&word, length: MemoryLayout<Pair>.stride, index: 1)
            encoder.setFragmentTexture(label.texture, index: 1)
            encoder.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4)
        }
        let isAbove = reduceMotion || frame.rise > 0.3
        for word in names {
            let moment = timeline.moments[word.moment]
            guard let since = since(word.moment, time), since > -1.5, since < 1.6 else { continue }
            let from: Float = moment.isHighlight ? -1.4 : -0.7, to: Float = moment.isHighlight ? 1.0 : 1.5
            let strength = Self.step(from, from + 0.2, since) * (1 - Self.step(to - 0.45, to, since))
            guard strength > 0.002 else { continue }
            draw(word.label, above: SIMD3(moment.place, isAbove ? 25 : moment.isMain ? 64 : moment.isHighlight ? 50 : 72), rest: SIMD2(0, moment.isHighlight ? 0.56 : 0.50),
                 settle: isAbove ? 0 : Self.step(-0.2, 0.5, since), height: 0.085, strength: strength, sweep: Self.step(from, from + 0.6, since), warmth: 0.75)
        }
        guard !isAbove else { return }
        for word in words {
            let moment = timeline.moments[word.moment]
            guard let since = since(word.moment, time), since > -0.5, since < 1.1 else { continue }
            let strength = Self.step(-0.42, -0.12, since) * (1 - Self.step(0.60, 1.1, since))
            draw(word.label, above: SIMD3(moment.place, moment.isMain ? 30 : 23), rest: SIMD2(0, 0.16), settle: Self.step(0, 0.4, since),
                 height: 0.19 + 0.10 * Self.step(-0.2, 1.1, since), strength: strength * 1.2, sweep: 1, warmth: 0.55)
        }
    }

    /// Sparks per fountain; the shader counts the same.
    private static let sparks = 56

    /// Light shoots up on both sides of the road behind the main gate, one pair after the other.
    private static func fountains(_ timeline: LightRideTimeline) -> [SIMD4<Float>] {
        guard let main = timeline.moments.first(where: \.isMain) else { return [] }
        let route = timeline.route, stretch = route.stretch(at: main.meters), end = Float(stretch.upperBound - 1) * LightRideRoute.spacing
        return (0..<7).flatMap { pair -> [SIMD4<Float>] in
            let meters = main.meters + 70 + Float(pair) * 65
            guard meters <= end else { return [] }
            let place = LightRideRoute.position(on: route.line, at: meters, within: stretch), heading = route.heading(at: meters)
            let right = SIMD2(heading.y, -heading.x)
            return [Float(-24), 24].map { SIMD4(place.x + right.x * $0, place.y + right.y * $0, Float(pair) * 0.13, Float(pair) * 7.3 + $0) }
        }
    }

    private static func step(_ from: Float, _ to: Float, _ value: Float) -> Float {
        let t = min(1, max(0, (value - from) / (to - from)))
        return t * t * (3 - 2 * t)
    }

    /// The waves around the rider: start gates light a whole quarter for good, finds a small circle.
    private func waves(_ frame: LightRideTimeline.Frame, time: Double) -> [Wave] {
        timeline.moments.enumerated().compactMap { index, moment -> (distance: Float, wave: Wave)? in
            guard moment.kind != .city, let since = since(index, time), since >= 0 else { return nil }
            let distance = simd_distance(moment.place, frame.rider)
            if moment.isHighlight {
                let radius: Float = 1_350 * (1 - exp(-since * 1.5)), front: Float = 1.25 * exp(-since * 0.9)
                return (distance * 0.5, Wave(place: SIMD4(moment.place.x, moment.place.y, radius, front), look: SIMD4(LightRideCity.gateReach, 1, 0, 0)))
            }
            guard since < 4 else { return nil }
            let radius: Float = 520 * (1 - exp(-since * 1.8)), front: Float = 0.8 * exp(-since * 1.5)
            return (distance, Wave(place: SIMD4(moment.place.x, moment.place.y, radius, front), look: SIMD4(480, 0, 0, 0)))
        }
        .sorted { $0.distance < $1.distance }.prefix(4).map(\.wave)
    }

    private func uniforms(_ frame: LightRideTimeline.Frame, time: Double, aspect: Float) -> Uniforms {
        let forward = simd_normalize(frame.target - frame.eye)
        let right = simd_normalize(simd_cross(forward, SIMD3(0, 0, 1))), up = simd_cross(right, forward)
        let slope = frame.slope, near = max(3, frame.eye.z * 0.04), far = max(60_000, frame.eye.z * 9)
        // No translation: the shaders subtract the camera first.
        let view = simd_float4x4(columns: (
            SIMD4(right.x, up.x, -forward.x, 0), SIMD4(right.y, up.y, -forward.y, 0), SIMD4(right.z, up.z, -forward.z, 0), SIMD4(0, 0, 0, 1)))
        let projection = simd_float4x4(columns: (
            SIMD4(1 / (slope * aspect), 0, 0, 0), SIMD4(0, 1 / slope, 0, 0),
            SIMD4(0, 0, far / (near - far), -1), SIMD4(0, 0, near * far / (near - far), 0)))
        var result = Uniforms()
        result.viewProjection = projection * view
        result.camera = SIMD4(frame.eye, Float(time))
        result.right = SIMD4(right, slope * aspect)
        result.up = SIMD4(up, slope)
        // Thinner haze from above, or the city would sink into it.
        result.forward = SIMD4(forward, 0.30 / (frame.eye.z + 290))
        result.rider = SIMD4(frame.rider.x, frame.rider.y, 1.5, frame.ridden)
        result.field = SIMD4(field.minimum.x, field.minimum.y, 1 / field.size.x, 1 / field.size.y)
        let waves = reduceMotion ? [] : waves(frame, time: time)
        result.windowA = SIMD4(style.windowA, style.effect.rawValue)
        result.windowB = SIMD4(style.windowB, max(frame.rise, 0.75 * Self.step(200, 1_000, frame.eye.z)))
        result.windowC = SIMD4(style.windowC, Float(waves.count))
        result.trail = SIMD4(style.trail, 0)
        result.road = SIMD4(style.road, 0)
        result.haze = SIMD4(style.haze, 0)
        result.skyTop = SIMD4(style.skyTop, 0)
        result.scale = SIMD4(field.arrivalScale, field.distanceScale, frame.pace, frame.fade)
        let pulse = timeline.moments.indices.reduce(Float(0)) { sum, index in
            guard timeline.moments[index].isFind, let since = since(index, time), since > 0.5 else { return sum }
            return sum + 1.1 * Self.step(0.5, 1.0, since) * exp(-max(0, since - 1.2) * 2.5)
        }
        let height = Float(LightRideTimeline.smootherstep(Double((frame.eye.z - 2_800) / 5_000)))
        result.view = SIMD4(isCompact ? 0 : height, frame.eye.z, max(50_000, frame.eye.z * 5), pulse)
        withUnsafeMutableBytes(of: &result.waves) { bytes in
            let target = bytes.bindMemory(to: Wave.self)
            for (index, wave) in waves.enumerated() { target[index] = wave }
        }
        return result
    }
}
