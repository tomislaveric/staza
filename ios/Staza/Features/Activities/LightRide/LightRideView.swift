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
    @State private var tap = LightRideTap()
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityVoiceOverEnabled) private var isVoiceOver
    @Environment(\.verticalSizeClass) private var verticalSizeClass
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
                LightRideMetalView(renderer: renderer, clock: clock, style: model?.style ?? .sodium, isExporting: share.isBusy)
                    // A new clip gets a new view and starts from its beginning.
                    .id(ObjectIdentifier(renderer))
                    .onTapGesture { if !clock.isFinished { tap.toggle() } }
                    .accessibilityElement()
                    .accessibilityLabel(Text("lightRide.accessibility \(detail.title)"))
                    .accessibilityIdentifier("lightRideScene")
            }
        }
        .ignoresSafeArea()
        .overlay { controls }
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
        // The last picture is the one on the card in Trails.
        .task(id: LastPicture(isSeen: clock.isFinished && !share.isBusy, style: model?.style)) {
            guard clock.isFinished, !share.isBusy, let model, let picture = await model.lastPicture(), !Task.isCancelled else { return }
            container.trails.handOver(picture.image, of: detail.id, style: picture.style)
        }
        // Another activity waits meanwhile instead of taking the video away.
        .onChange(of: share.isBusy) { container.overlay.setBusy(share.isBusy, for: .activity(detail.id)) }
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
            // A view that is gone no longer hears of the change above.
            container.overlay.setBusy(false, for: .activity(detail.id))
            model?.stop()
            // The world and the lists follow once the choice is saved.
            let container = container
            Task { if await container.lightStyles.finish() { container.playerDataChanged() } }
        }
    }

    private struct LastPicture: Equatable {
        let isSeen: Bool
        let style: LightStyle?
    }

    /// Nil while there is no picture to control.
    private var chrome: LightRideChrome? {
        guard case .loaded = model?.state else { return nil }
        return LightRideChrome(isFinished: clock.isFinished, isTapped: tap.isActive, isVoiceOver: isVoiceOver)
    }

    /// Everything on top of the picture, in one column so that nothing overlaps. The title gets the room that is left.
    private var controls: some View {
        VStack(spacing: 0) {
            HStack {
                if chrome?.showsReplay == true { replayButton.transition(.opacity) }
                Spacer()
                closeButton
            }
            .padding(StazaSpacing.md)
            .layoutPriority(1)
            Group {
                if chrome != nil { title } else { Color.clear }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            // The picture below takes the taps.
            .allowsHitTesting(false)
            bottom.layoutPriority(1)
        }
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.25), value: chrome)
    }

    /// The name and one number, once the whole ride is in view.
    private var title: some View {
        ViewThatFits(in: .vertical) {
            titleText
            titleText.dynamicTypeSize(...DynamicTypeSize.large)
            titleText.dynamicTypeSize(.xSmall)
        }
        .foregroundStyle(StazaColor.textPrimary)
        .shadow(color: .black.opacity(0.6), radius: 12)
        .padding(.horizontal, StazaSpacing.xl)
        .opacity(clock.showsTitle ? 1 : 0)
        .animation(.easeOut(duration: 0.8), value: clock.showsTitle)
        .accessibilityHidden(!clock.showsTitle)
    }

    private var titleText: some View {
        VStack(spacing: StazaSpacing.xs) {
            Text(verbatim: detail.title)
                .font(StazaFont.title)
                .lineLimit(2)
            if let highlight {
                Text(verbatim: highlight)
                    .font(StazaFont.headline)
                    .accessibilityIdentifier("lightRideHighlight")
            }
            if let distance = detail.distanceMeters {
                Text(verbatim: StazaFormat.kilometres(distance, locale: locale))
                    .font(StazaFont.metricLarge)
                    .foregroundStyle(StazaColor.accent)
            }
        }
        .multilineTextAlignment(.center)
        .minimumScaleFactor(0.65)
    }

    /// The main highlight, also when it has no gate because it lies in the hidden area.
    private var highlight: String? { detail.highlights?.items.first?.summary(locale: locale) }

    private var closeButton: some View {
        StazaRoundButton(systemImage: "xmark", label: "lightRide.close") { dismiss() }
            .accessibilityIdentifier("lightRideClose")
    }

    private var replayButton: some View {
        StazaRoundButton(systemImage: "arrow.counterclockwise", label: "lightRide.replay") { replay() }
            .accessibilityIdentifier("lightRideReplay")
    }

    private var shareButton: some View {
        Button {
            guard let model else { return }
            share.start(key: "\(model.mode.rawValue)-\(model.style.id)", title: detail.title, highlight: highlight,
                        distance: detail.distanceMeters.map { StazaFormat.kilometres($0, locale: locale) }) { try await model.sharedClip() }
        } label: { Label("lightRide.share", systemImage: "square.and.arrow.up") }
            .buttonStyle(.stazaPrimaryWide)
            .accessibilityIdentifier("lightRideShare")
    }

    @ViewBuilder
    private var worldButton: some View {
        if let onShowWorld {
            Button("lightRide.showWorld", action: onShowWorld)
                .buttonStyle(.stazaSecondary)
                .accessibilityIdentifier("lightRideShowWorld")
        }
    }

    /// Starts over with a clean picture.
    private func replay() {
        tap.end()
        clock.replay()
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

    private var bottom: some View {
        // An iPhone on its side has no room for one below the other.
        let row = verticalSizeClass == .compact ? AnyLayout(HStackLayout(spacing: StazaSpacing.md)) : AnyLayout(VStackLayout(spacing: StazaSpacing.md))
        return VStack(spacing: StazaSpacing.md) {
            if let chrome {
                Group {
                    if chrome.showsStyles {
                        row {
                            if chrome.showsMode { modePicker }
                            styles
                        }
                        if container.lightStyles.unsaved.contains(detail.id) { notSaved }
                    }
                    if chrome.showsSkip {
                        Button("lightRide.skip") {
                            tap.end()
                            clock.skipToEnd()
                        }
                        .buttonStyle(.stazaSecondary)
                        .accessibilityIdentifier("lightRideSkip")
                    }
                    if chrome.showsActions {
                        row {
                            shareButton
                            worldButton
                        }
                        .frame(maxWidth: 520)
                    }
                }
                .transition(.opacity)
                // Required wherever the map data is shown, exported pictures included.
                Text(verbatim: LightRideBranding.credits)
                    .font(.caption2)
                    // Never cut off, also with large text.
                    .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
                    .foregroundStyle(.white.opacity(0.8))
            } else if case .failed = model?.state {
                worldButton
            }
        }
        // Large text gets smaller before it pushes a button off the screen.
        .lineLimit(1)
        .minimumScaleFactor(0.5)
        .padding(.horizontal, StazaSpacing.md)
        .padding(.top, StazaSpacing.xl)
        .padding(.bottom, StazaSpacing.sm)
        .frame(maxWidth: .infinity)
        .background {
            if chrome != nil {
                // Keeps the map credits readable over the bright route.
                LinearGradient(colors: [.clear, .black.opacity(0.75)], startPoint: .top, endPoint: .center)
                    .ignoresSafeArea()
                    .allowsHitTesting(false)
            }
        }
    }

    private var modePicker: some View {
        Picker("lightRide.mode", selection: Binding(get: { model?.mode ?? .full }, set: { mode in
            tap.end()
            model?.select(mode, replay: clock.replay)
        })) {
            Text("lightRide.mode.full").tag(LightRideTimeline.Mode.full)
            Text("lightRide.mode.highlights").tag(LightRideTimeline.Mode.highlights)
        }
        .pickerStyle(.segmented)
        .frame(maxWidth: 260)
        .accessibilityIdentifier("lightRideMode")
    }

    private var styles: some View {
        HStack(spacing: StazaSpacing.md) {
            ForEach(LightStyle.all) { style in styleButton(style) }
        }
        // A near miss is not a tap on the picture.
        .background { Color.clear.contentShape(Rectangle()).onTapGesture { tap.extend() }.accessibilityHidden(true) }
    }

    /// A whole sentence, so it wraps instead of getting smaller.
    private var notSaved: some View {
        Text("lightRide.style.notSaved")
            .font(StazaFont.footnote)
            .foregroundStyle(StazaColor.danger)
            .multilineTextAlignment(.center)
            .lineLimit(nil)
            .minimumScaleFactor(1)
            .fixedSize(horizontal: false, vertical: true)
            // Leaves room for the buttons.
            .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
            .accessibilityIdentifier("lightStyleNotSaved")
    }

    private func styleButton(_ style: LightStyle) -> some View {
        let isSelected = model?.style == style
        return Button {
            tap.extend()
            guard model?.style != style else { return }
            model?.style = style
            container.lightStyles.choose(style, for: detail.id)
        } label: {
            Circle()
                .fill(LinearGradient(colors: [LightStyle.color(style.trail), LightStyle.color(style.windowC)], startPoint: .topLeading, endPoint: .bottomTrailing))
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
