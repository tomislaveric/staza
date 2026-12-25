import MetalKit
import SwiftUI

/// Clip time, played once. It waits when the city ahead is not loaded yet, like a video that buffers.
@MainActor
@Observable
final class LightRideClock {
    /// The last picture is reached; nothing moves any more.
    private(set) var isFinished = false
    private(set) var showsTitle = false
    @ObservationIgnored private var elapsed = 0.0
    /// Where a jump is heading while that place still loads.
    @ObservationIgnored private var target: Double?
    @ObservationIgnored private var last: CFTimeInterval?

    /// Until a jump has happened, what was drawn last has to stay: its city may be gone already.
    var isSeeking: Bool { target != nil }

    /// Back to the beginning at once, for a new view.
    func reset() {
        elapsed = 0
        target = nil
        last = nil
        if isFinished { isFinished = false }
        if showsTitle { showsTitle = false }
    }

    func replay() {
        target = 0
        // At once, or drawing would not resume and the jump never happen.
        if isFinished { isFinished = false }
    }

    func skipToEnd() {
        guard !isFinished else { return }
        target = .infinity
    }

    func advance(now: CFTimeInterval, timeline: LightRideTimeline, isReady: (Double) -> Bool) -> Double {
        // A pause (app in the background) does not skip ahead.
        let step = last.map { min(0.1, max(0, now - $0)) } ?? 0
        last = now
        let next = min(timeline.duration, target ?? elapsed + step)
        if isReady(next) {
            elapsed = next
            target = nil
        }
        if target == nil {
            let isEnd = elapsed >= timeline.duration
            if isEnd != isFinished { isFinished = isEnd }
        }
        let isTitle = elapsed > timeline.titleStart
        if isTitle != showsTitle { showsTitle = isTitle }
        return elapsed
    }
}

struct LightRideMetalView: UIViewRepresentable {
    let renderer: LightRideRenderer
    let clock: LightRideClock
    /// A value of its own, so that a new style reaches a view that no longer draws by itself.
    let style: LightStyle
    /// Leaves the graphics chip to the export.
    let isExporting: Bool

    func makeCoordinator() -> Coordinator { Coordinator(renderer: renderer, clock: clock) }

    func makeUIView(context: Context) -> MTKView {
        let view = MTKView(frame: .zero, device: renderer.device)
        view.colorPixelFormat = LightRideRenderer.outputFormat
        view.preferredFramesPerSecond = 60
        view.isOpaque = true
        view.delegate = context.coordinator
        clock.reset()
        return view
    }

    func updateUIView(_ view: MTKView, context: Context) {
        let coordinator = context.coordinator
        let isResting = clock.isFinished && !isExporting
        view.isPaused = isExporting || clock.isFinished
        coordinator.isResting = isResting
        // An export may cost the picture, so it is drawn again afterwards.
        if isExporting { coordinator.drawnStyle = nil }
        if isResting, coordinator.drawnStyle != style.id { view.draw() }
    }

    static func dismantleUIView(_ view: MTKView, coordinator: Coordinator) {
        view.isPaused = true
        view.delegate = nil
    }

    @MainActor
    final class Coordinator: NSObject, MTKViewDelegate {
        private let renderer: LightRideRenderer
        private let clock: LightRideClock
        /// On the last picture with nothing else going on: single frames are drawn on demand.
        var isResting = false
        /// The style of the picture on screen.
        var drawnStyle: String?

        init(renderer: LightRideRenderer, clock: LightRideClock) {
            self.renderer = renderer
            self.clock = clock
        }

        func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) {
            // After this call, when the new size has taken effect.
            if isResting { Task { [weak view] in view?.draw() } }
        }

        func draw(in view: MTKView) {
            guard let drawable = view.currentDrawable, let commands = renderer.queue.makeCommandBuffer() else { return }
            let time = clock.advance(now: CACurrentMediaTime(), timeline: renderer.timeline) { renderer.stream?.update(time: $0) ?? true }
            guard !clock.isSeeking else { return }
            renderer.encode(time: time, into: drawable.texture, commands: commands)
            commands.present(drawable)
            commands.commit()
            drawnStyle = renderer.style.id
        }
    }
}
