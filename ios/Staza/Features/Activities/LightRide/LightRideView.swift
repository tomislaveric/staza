import MetalKit
import SwiftUI

/// The light ride in full screen: the city lights up behind the rider, no map panels on top.
/// Flowlines and collectibles are part of the scene.
struct LightRideView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.locale) private var locale
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(AppContainer.self) private var container
    @State private var model: LightRideModel?
    @State private var clock = LightRideClock()
    let detail: ActivityDetail

    var body: some View {
        ZStack {
            Color.black
            switch model?.state ?? .loading {
            case .loading:
                StazaLoadingView(title: "lightRide.loading")
            case .failed(let failure):
                StazaStateView(systemImage: "moon.stars", title: Text(message(failure)))
                    .padding(StazaSpacing.lg)
            case .loaded(let renderer):
                LightRideMetalView(renderer: renderer, clock: clock)
                    // A new clip gets a new view and starts from its beginning.
                    .id(ObjectIdentifier(renderer))
                    .accessibilityElement()
                    .accessibilityLabel(Text("lightRide.accessibility \(detail.title)"))
                    .accessibilityIdentifier("lightRideScene")
                title
            }
        }
        .ignoresSafeArea()
        .overlay(alignment: .topTrailing) { closeButton }
        .overlay(alignment: .bottom) { if case .loaded = model?.state { controls } }
        .statusBarHidden()
        .task {
            guard model == nil else { return }
            let created = LightRideModel(api: container.apiClient, detail: detail, reduceMotion: reduceMotion, locale: locale)
            model = created
            await created.load()
        }
        .onDisappear { model?.stop() }
    }

    /// The name and one number, once the whole ride is in view.
    private var title: some View {
        VStack(spacing: StazaSpacing.xs) {
            Text(verbatim: detail.title)
                .font(StazaFont.title)
                .multilineTextAlignment(.center)
            if let distance = detail.distanceMeters {
                Text(verbatim: ReplayHUD.distanceLabel(distance, locale: locale))
                    .font(StazaFont.metricLarge)
                    .foregroundStyle(StazaColor.accent)
            }
        }
        .foregroundStyle(StazaColor.textPrimary)
        .shadow(color: .black.opacity(0.6), radius: 12)
        .padding(.horizontal, StazaSpacing.xl)
        .padding(.top, 96)
        .frame(maxHeight: .infinity, alignment: .top)
        .opacity(clock.showsTitle ? 1 : 0)
        .animation(.easeOut(duration: 0.8), value: clock.showsTitle)
    }

    private var closeButton: some View {
        Button { dismiss() } label: {
            Image(systemName: "xmark")
                .font(.headline)
                .foregroundStyle(StazaColor.textPrimary)
                .frame(width: 44, height: 44)
                .background(.black.opacity(0.35), in: Circle())
        }
        .padding(StazaSpacing.md)
        .accessibilityLabel(Text("lightRide.close"))
        .accessibilityIdentifier("lightRideClose")
    }

    private var controls: some View {
        VStack(spacing: StazaSpacing.md) {
            Picker("lightRide.mode", selection: Binding(get: { model?.mode ?? .full }, set: { mode in Task { await model?.select(mode) } })) {
                Text("lightRide.mode.full").tag(LightRideTimeline.Mode.full)
                Text("lightRide.mode.highlights").tag(LightRideTimeline.Mode.highlights)
            }
            .pickerStyle(.segmented)
            .frame(maxWidth: 260)
            .accessibilityIdentifier("lightRideMode")
            HStack(spacing: StazaSpacing.md) {
                ForEach(LightStyle.all) { style in styleButton(style) }
            }
            // Required wherever the map data is shown, exported pictures included.
            Text(verbatim: "OpenFreeMap © OpenMapTiles Data from OpenStreetMap")
                .font(.caption2)
                .foregroundStyle(.white.opacity(0.8))
        }
        .padding(.top, StazaSpacing.xl)
        .padding(.bottom, StazaSpacing.sm)
        .frame(maxWidth: .infinity)
        // Keeps the map credits readable over the bright route.
        .background { LinearGradient(colors: [.clear, .black.opacity(0.75)], startPoint: .top, endPoint: .center).ignoresSafeArea() }
    }

    private func styleButton(_ style: LightStyle) -> some View {
        let isSelected = model?.style == style
        return Button { model?.style = style } label: {
            Circle()
                .fill(LinearGradient(colors: [color(style.trail), color(style.windowC)], startPoint: .topLeading, endPoint: .bottomTrailing))
                .frame(width: 32, height: 32)
                .overlay(Circle().strokeBorder(.white.opacity(isSelected ? 0.95 : 0.25), lineWidth: isSelected ? 3 : 1))
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(name(style)))
        .accessibilityAddTraits(isSelected ? .isSelected : [])
        .accessibilityIdentifier("lightStyle-\(style.id)")
    }

    private func color(_ value: SIMD3<Float>) -> Color {
        Color(.sRGBLinear, red: Double(value.x), green: Double(value.y), blue: Double(value.z))
    }

    private func name(_ style: LightStyle) -> LocalizedStringKey {
        switch style.effect {
        case .windows: "lightRide.style.sodium"
        case .neon: "lightRide.style.neon"
        case .aurora: "lightRide.style.aurora"
        case .ember: "lightRide.style.ember"
        }
    }

    private func message(_ failure: LightRideModel.Failure) -> LocalizedStringKey {
        switch failure {
        case .tooShort: "lightRide.error.tooShort"
        case .map: "lightRide.error.map"
        case .graphics: "lightRide.error.graphics"
        }
    }
}

/// Clip time, looping. It waits when the city ahead is not loaded yet, like a video that buffers.
@MainActor
@Observable
final class LightRideClock {
    private(set) var showsTitle = false
    @ObservationIgnored private var elapsed = 0.0
    @ObservationIgnored private var last: CFTimeInterval?

    func restart() {
        elapsed = 0
        last = nil
        showsTitle = false
    }

    func advance(now: CFTimeInterval, timeline: LightRideTimeline, isReady: (Double) -> Bool) -> Double {
        // A pause (app in the background) does not skip ahead.
        var next = elapsed + (last.map { min(0.1, max(0, now - $0)) } ?? 0)
        last = now
        if next > timeline.duration { next = 0 }
        if isReady(next) { elapsed = next }
        let isTitle = elapsed > timeline.rideEnd + 2
        if isTitle != showsTitle { showsTitle = isTitle }
        return elapsed
    }
}

private struct LightRideMetalView: UIViewRepresentable {
    let renderer: LightRideRenderer
    let clock: LightRideClock

    func makeCoordinator() -> Coordinator { Coordinator(renderer: renderer, clock: clock) }

    func makeUIView(context: Context) -> MTKView {
        let view = MTKView(frame: .zero, device: renderer.device)
        view.colorPixelFormat = LightRideRenderer.outputFormat
        view.preferredFramesPerSecond = 60
        view.isOpaque = true
        view.delegate = context.coordinator
        clock.restart()
        return view
    }

    func updateUIView(_ view: MTKView, context: Context) {}

    static func dismantleUIView(_ view: MTKView, coordinator: Coordinator) {
        view.isPaused = true
        view.delegate = nil
    }

    @MainActor
    final class Coordinator: NSObject, MTKViewDelegate {
        private let renderer: LightRideRenderer
        private let clock: LightRideClock

        init(renderer: LightRideRenderer, clock: LightRideClock) {
            self.renderer = renderer
            self.clock = clock
        }

        func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) {}

        func draw(in view: MTKView) {
            guard let drawable = view.currentDrawable, let commands = renderer.queue.makeCommandBuffer() else { return }
            let time = clock.advance(now: CACurrentMediaTime(), timeline: renderer.timeline) { renderer.stream?.update(time: $0) ?? true }
            renderer.encode(time: time, into: drawable.texture, commands: commands)
            commands.present(drawable)
            commands.commit()
        }
    }
}
