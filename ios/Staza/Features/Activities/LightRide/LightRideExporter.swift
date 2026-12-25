import AVFoundation
import Metal

/// Writes a light ride as a video file: the same renderer as on screen, frame by frame, with the
/// brand on top. It does not play in real time: it waits for the map and is otherwise as fast as it can be.
enum LightRideExporter {
    enum Failure: Error { case graphics, writing }

    struct Format {
        var width = 1080, height = 1920, rate = 60
        /// Dark pictures with fine lights need more than usual.
        var bitsPerSecond = 8_000_000
    }

    /// Calls `progress` with 0 to 1. Leaves no file behind when it fails or is cancelled.
    static func export(_ renderer: LightRideRenderer, title: String, highlight: String? = nil, distance: String?, to url: URL, format: Format = .init(),
                       progress: @escaping @Sendable (Double) -> Void) async throws {
        try? FileManager.default.removeItem(at: url)
        do {
            try await write(renderer, title: title, highlight: highlight, distance: distance, to: url, format: format, progress: progress)
        } catch {
            try? FileManager.default.removeItem(at: url)
            throw error
        }
    }

    private static func write(_ renderer: LightRideRenderer, title: String, highlight: String? = nil, distance: String?, to url: URL, format: Format,
                              progress: @Sendable (Double) -> Void) async throws {
        let size = CGSize(width: format.width, height: format.height), timeline = renderer.timeline
        guard let branding = LightRideBranding(title: title, highlight: highlight, distance: distance, size: size, device: renderer.device) else { throw Failure.graphics }

        let writer = try AVAssetWriter(outputURL: url, fileType: .mp4)
        // The beginning of the file tells how to play it, so messengers can show it while it loads.
        writer.shouldOptimizeForNetworkUse = true
        let input = AVAssetWriterInput(mediaType: .video, outputSettings: settings(format, writer))
        input.expectsMediaDataInRealTime = false
        let adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input, sourcePixelBufferAttributes: [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
            kCVPixelBufferWidthKey as String: format.width,
            kCVPixelBufferHeightKey as String: format.height,
            kCVPixelBufferMetalCompatibilityKey as String: true,
            kCVPixelBufferIOSurfacePropertiesKey as String: [String: Any](),
        ])
        var cache: CVMetalTextureCache?
        let usage = [kCVMetalTextureUsage as String: MTLTextureUsage([.renderTarget, .shaderRead]).rawValue]
        CVMetalTextureCacheCreate(nil, nil, renderer.device, usage as CFDictionary, &cache)
        guard let cache, writer.canAdd(input) else { throw Failure.writing }
        writer.add(input)
        guard writer.startWriting() else { throw writer.error ?? Failure.writing }
        writer.startSession(atSourceTime: .zero)

        let count = max(1, Int(timeline.duration * Double(format.rate)))
        do {
            for index in 0..<count {
                let time = Double(index) / Double(format.rate)
                await renderer.stream?.waitUntilReady(time: time)
                while !input.isReadyForMoreMediaData, writer.status == .writing { try await Task.sleep(for: .milliseconds(2)) }
                try Task.checkCancellation()
                guard writer.status == .writing, let pool = adaptor.pixelBufferPool else { throw writer.error ?? Failure.writing }

                var buffer: CVPixelBuffer?, wrapped: CVMetalTexture?
                CVPixelBufferPoolCreatePixelBuffer(nil, pool, &buffer)
                guard let buffer else { throw Failure.writing }
                CVMetalTextureCacheCreateTextureFromImage(nil, cache, buffer, nil, LightRideRenderer.outputFormat, format.width, format.height, 0, &wrapped)
                guard let wrapped, let texture = CVMetalTextureGetTexture(wrapped), let commands = renderer.queue.makeCommandBuffer() else { throw Failure.graphics }
                renderer.encode(time: time, into: texture, commands: commands)
                branding.encode(time: time, timeline: timeline, into: texture, commands: commands)
                commands.commit()
                await commands.completed()
                // The system stops graphics work of an app in the background.
                if let error = commands.error { throw error }
                guard adaptor.append(buffer, withPresentationTime: CMTime(value: CMTimeValue(index), timescale: CMTimeScale(format.rate))) else {
                    throw writer.error ?? Failure.writing
                }
                if index % 10 == 0 {
                    CVMetalTextureCacheFlush(cache, 0)
                    progress(Double(index) / Double(count))
                }
            }
        } catch {
            input.markAsFinished()
            writer.cancelWriting()
            throw error
        }
        input.markAsFinished()
        writer.endSession(atSourceTime: CMTime(value: CMTimeValue(count), timescale: CMTimeScale(format.rate)))
        await writer.finishWriting()
        guard writer.status == .completed else { throw writer.error ?? Failure.writing }
        progress(1)
    }

    private static func settings(_ format: Format, _ writer: AVAssetWriter) -> [String: Any] {
        func settings(_ codec: AVVideoCodecType, _ bits: Int) -> [String: Any] {
            [AVVideoCodecKey: codec, AVVideoWidthKey: format.width, AVVideoHeightKey: format.height,
             AVVideoColorPropertiesKey: [AVVideoColorPrimariesKey: AVVideoColorPrimaries_ITU_R_709_2,
                                         AVVideoTransferFunctionKey: AVVideoTransferFunction_ITU_R_709_2,
                                         AVVideoYCbCrMatrixKey: AVVideoYCbCrMatrix_ITU_R_709_2],
             AVVideoCompressionPropertiesKey: [AVVideoAverageBitRateKey: bits, AVVideoExpectedSourceFrameRateKey: format.rate,
                                               AVVideoMaxKeyFrameIntervalDurationKey: 2]]
        }
        // What the camera records by default; about the quality of H.264 at half the size.
        let hevc = settings(.hevc, format.bitsPerSecond)
        return writer.canApply(outputSettings: hevc, forMediaType: .video) ? hevc : settings(.h264, format.bitsPerSecond * 3 / 2)
    }
}
