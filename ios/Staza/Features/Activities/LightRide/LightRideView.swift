import SwiftUI

/// The light ride in full screen: the city lights up behind the rider, no map panels on top.
/// Personal highlights and collectibles are part of the scene.
struct LightRideView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.locale) private var locale
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(AppContainer.self) private var container
    @State private var model: LightRideModel?
    @State private var clock = LightRideClock()
    @State private var share = LightRideShare()
    @Environment(\.scenePhase) private var scenePhase
    let detail: ActivityDetail
    /// The way on into the lit world.
    var onShowWorld: (() -> Void)?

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
                LightRideMetalView(renderer: renderer, clock: clock, style: model?.style ?? .sodium,
                                   isExporting: share.isMaking || share.video != nil)
                    // A new clip gets a new view and starts from its beginning.
                    .id(ObjectIdentifier(renderer))
                    .accessibilityElement()
                    .accessibilityLabel(Text("lightRide.accessibility \(detail.title)"))
                    .accessibilityIdentifier("lightRideScene")
                title
            }
        }
        .ignoresSafeArea()
        .overlay(alignment: .topTrailing) {
            HStack(spacing: StazaSpacing.sm) {
                if case .loaded = model?.state { shareButton }
                closeButton
            }
            .padding(StazaSpacing.md)
        }
        .overlay(alignment: .bottom) {
            VStack(spacing: 0) {
                if case .loaded = model?.state { controls }
                if let onShowWorld {
                    Button { onShowWorld() } label: { Label("lightRide.showWorld", systemImage: "globe.europe.africa.fill") }
                        .buttonStyle(.stazaPrimaryWide)
                        .padding(.horizontal, StazaSpacing.md)
                        .padding(.vertical, StazaSpacing.sm)
                        .background { Color.black.opacity(0.75).ignoresSafeArea() }
                        .accessibilityIdentifier("lightRideShowWorld")
                }
            }
        }
        .overlay { if case .making(let progress) = share.state { making(progress) } }
        .sheet(item: $share.video) { video in
            ActivityShareSheet(url: video.url)
                .presentationDetents([.medium, .large])
                .ignoresSafeArea()
        }
        .alert("lightRide.share.failed", isPresented: Binding(get: { failure != nil }, set: { if !$0 { share.dismissFailure() } }), presenting: failure) { _ in
            Button("action.close", role: .cancel) {}
        } message: { failure in Text(message(failure)) }
        .onChange(of: scenePhase) { if scenePhase == .background { share.interrupt() } }
        .statusBarHidden()
        .task {
            guard model == nil else { return }
            let created = LightRideModel(api: container.apiClient, detail: detail,
                                         style: container.lightStyles.style(of: detail.id, saved: detail.lightStyle), reduceMotion: reduceMotion, locale: locale)
            model = created
            await created.load()
        }
        .onDisappear {
            share.close()
            model?.stop()
            // The world and the lists follow once the choice is saved.
            let container = container
            Task { if await container.lightStyles.finish() { container.playerDataChanged() } }
        }
    }

    /// The name and one number, once the whole ride is in view.
    private var title: some View {
        VStack(spacing: StazaSpacing.xs) {
            Text(verbatim: detail.title)
                .font(StazaFont.title)
                .multilineTextAlignment(.center)
                .lineLimit(1)
                .minimumScaleFactor(0.65)
            if let highlight {
                Text(verbatim: highlight)
                    .font(StazaFont.headline)
                    .multilineTextAlignment(.center)
                    .accessibilityIdentifier("lightRideHighlight")
            }
            if let distance = detail.distanceMeters {
                Text(verbatim: StazaFormat.kilometres(distance, locale: locale))
                    .font(StazaFont.metricLarge)
                    .foregroundStyle(StazaColor.accent)
            }
        }
        .foregroundStyle(StazaColor.textPrimary)
        .shadow(color: .black.opacity(0.6), radius: 12)
        .padding(.horizontal, StazaSpacing.xl)
        // Below the buttons, which stay on top.
        .padding(.top, 124)
        .frame(maxHeight: .infinity, alignment: .top)
        .opacity(clock.showsTitle ? 1 : 0)
        .animation(.easeOut(duration: 0.8), value: clock.showsTitle)
    }

    /// The main highlight, also when it has no gate because it lies in the hidden area.
    private var highlight: String? { detail.highlights?.items.first?.summary(locale: locale) }

    private var closeButton: some View {
        Button { dismiss() } label: { roundIcon("xmark") }
            .accessibilityLabel(Text("lightRide.close"))
            .accessibilityIdentifier("lightRideClose")
    }

    private var shareButton: some View {
        Button {
            guard let model else { return }
            share.start(key: "\(model.mode.rawValue)-\(model.style.id)", title: detail.title, highlight: highlight,
                        distance: detail.distanceMeters.map { StazaFormat.kilometres($0, locale: locale) }) { try await model.sharedClip() }
        } label: { roundIcon("square.and.arrow.up") }
            .accessibilityLabel(Text("lightRide.share"))
            .accessibilityIdentifier("lightRideShare")
    }

    private func roundIcon(_ name: String) -> some View {
        Image(systemName: name)
            .font(.headline)
            .foregroundStyle(StazaColor.textPrimary)
            .frame(width: 44, height: 44)
            .background(.black.opacity(0.35), in: Circle())
    }

    private func making(_ progress: Double) -> some View {
        VStack(spacing: StazaSpacing.md) {
            Text("lightRide.share.making")
                .font(StazaFont.title3)
                .foregroundStyle(StazaColor.textPrimary)
            ProgressView(value: progress)
                .tint(StazaColor.accent)
                .accessibilityIdentifier("lightRideShareProgress")
            Text("lightRide.share.keepOpen")
                .font(StazaFont.footnote)
                .foregroundStyle(StazaColor.textMuted)
            Button("action.cancel") { share.cancel() }
                .buttonStyle(.stazaSecondary)
                .accessibilityIdentifier("lightRideShareCancel")
        }
        .multilineTextAlignment(.center)
        .padding(StazaSpacing.lg)
        .frame(maxWidth: 320)
        .background(StazaColor.surface, in: RoundedRectangle(cornerRadius: StazaRadius.panel))
        .padding(StazaSpacing.lg)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(.black.opacity(0.6))
        .accessibilityAddTraits(.isModal)
    }

    private var failure: LightRideShare.Failure? { if case .failed(let failure) = share.state { failure } else { nil } }

    private func message(_ failure: LightRideShare.Failure) -> LocalizedStringKey {
        switch failure {
        case .tooShort: "lightRide.share.error.tooShort"
        case .interrupted: "lightRide.share.error.interrupted"
        case .other: "lightRide.share.error.other"
        }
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
            if container.lightStyles.unsaved.contains(detail.id) {
                Text("lightRide.style.notSaved")
                    .font(StazaFont.footnote)
                    .foregroundStyle(StazaColor.danger)
                    .accessibilityIdentifier("lightStyleNotSaved")
            }
            // Required wherever the map data is shown, exported pictures included.
            Text(verbatim: LightRideBranding.credits)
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
        return Button {
            guard model?.style != style else { return }
            model?.style = style
            container.lightStyles.choose(style, for: detail.id)
        } label: {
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
