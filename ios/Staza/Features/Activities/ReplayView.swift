import SwiftUI

/// Activity Detail → Replay: the guided replay on the map with its live HUD, a timeline with
/// markers, the result bar at the end, and "On this ride" under the map (`replay-tab.js`).
struct ReplayView: View {
    static let mapAnchor = "replayMapAnchor"
    static let collectionAnchor = "replayCollectionAnchor"

    @Environment(\.locale) private var locale
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(AppContainer.self) private var container
    @State private var model: ReplayModel?
    @State private var showsLightRide = false
    let detail: ActivityDetail
    /// Scrolls the enclosing screen to an anchor (`mapAnchor`, `collectionAnchor`).
    var scrollTo: (String) -> Void = { _ in }

    var body: some View {
        VStack(alignment: .leading, spacing: StazaSpacing.lg) {
            if let model {
                mapPanel(model).id(Self.mapAnchor)
                lightRideButton(model)
                RideCollectionSection(model: model) { scrollTo(Self.mapAnchor) }
                    .id(Self.collectionAnchor)
            } else {
                // Holds the map's place until the model exists, so the view has a size and its
                // `.task` runs (an empty view is never shown, so it would never start).
                StazaColor.map
                    .overlay { StazaLoadingView(title: "activityDetail.loading") }
                    .frame(height: 480)
                    .clipShape(RoundedRectangle(cornerRadius: StazaRadius.panel, style: .continuous))
            }
        }
        .task {
            guard model == nil, let script = ReplayScript(detail: detail, locale: locale.language.languageCode?.identifier ?? "en") else { return }
            let created = ReplayModel(api: container.apiClient, script: script)
            created.reduceMotion = reduceMotion
            model = created
            await created.loadBasemap()
        }
        .onChange(of: reduceMotion) { _, value in model?.reduceMotion = value }
        .onDisappear { model?.pause() }
        .accessibilityIdentifier("activityDetailReplay")
    }

    private func lightRideButton(_ model: ReplayModel) -> some View {
        Button {
            model.pause()
            showsLightRide = true
        } label: {
            Label("lightRide.open", systemImage: "moon.stars.fill")
                .font(StazaFont.headline)
                .foregroundStyle(StazaColor.onAccent)
                .frame(maxWidth: .infinity, minHeight: 50)
                .background(StazaColor.accent, in: RoundedRectangle(cornerRadius: StazaRadius.card, style: .continuous))
        }
        .buttonStyle(.plain)
        .fullScreenCover(isPresented: $showsLightRide) { LightRideView(detail: detail) }
        .accessibilityIdentifier("lightRideOpen")
    }

    private func mapPanel(_ model: ReplayModel) -> some View {
        let shape = RoundedRectangle(cornerRadius: StazaRadius.panel, style: .continuous)
        return ZStack(alignment: .bottom) {
            if let basemap = model.basemap, let url = URL(string: basemap.styleUrl) {
                ReplayPlayerMapView(styleURL: url, model: model, palette: basemap.mapPalette, reduceMotion: reduceMotion, locale: locale)
                    .accessibilityIdentifier("replayMap")
                ActionVignette(model: model)
            } else {
                StazaColor.map.overlay {
                    if model.basemapFailed {
                        StazaStateView(systemImage: "map", title: Text("activityDetail.replay.mapUnavailable"))
                    } else {
                        StazaLoadingView(title: "activityDetail.loading")
                    }
                }
            }
            ReplayHUDLayer(model: model)
            ReplayDock(model: model, detail: detail) { scrollTo(Self.collectionAnchor) }
                .padding(StazaSpacing.sm)
        }
        .frame(height: 480)
        .clipShape(shape)
        .overlay(shape.strokeBorder(StazaColor.border, lineWidth: 1))
    }
}

/// The HUD in the top-leading corner while the replay plays.
private struct ReplayHUDLayer: View {
    let model: ReplayModel

    var body: some View {
        VStack {
            HStack {
                ReplayHUDOverlay(model: model)
                Spacer(minLength: 0)
            }
            Spacer(minLength: 0)
        }
        .padding(12)
        .opacity(model.isEnded ? 0 : 1)
        .animation(.easeOut(duration: 0.24), value: model.isEnded)
    }
}

/// Darkens the edges a little in Flowline action mode.
private struct ActionVignette: View {
    let model: ReplayModel

    var body: some View {
        RadialGradient(colors: [.clear, .black.opacity(0.55)], center: .center, startRadius: 120, endRadius: 360)
            .opacity(model.hud.action * 0.8)
            .allowsHitTesting(false)
    }
}

/// The bottom of the map: the result bar (when the replay has ended) above the play button and timeline.
private struct ReplayDock: View {
    let model: ReplayModel
    let detail: ActivityDetail
    var onSeeCollection: () -> Void

    var body: some View {
        VStack(spacing: StazaSpacing.sm) {
            if model.isEnded && !model.resultDismissed {
                ReplayResultBar(model: model, detail: detail,
                                hasCollection: !model.script.moments.isEmpty || !model.script.completions.isEmpty,
                                onSeeCollection: onSeeCollection)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
            controls
        }
        .animation(.snappy, value: model.isEnded && !model.resultDismissed)
        .background(GeometryReader { proxy in
            Color.clear.onChange(of: proxy.size.height, initial: true) { _, height in
                // The finished route is framed above the dock.
                model.dockHeight = height + StazaSpacing.sm
                model.refitOverview()
            }
        })
    }

    private var controls: some View {
        HStack(spacing: StazaSpacing.md) {
            ReplayRoundButton(model: model)
            ReplayTimelineBar(model: model)
            ReplayReadout(model: model)
        }
        .padding(.leading, StazaSpacing.xs + StazaSpacing.xxs)
        .padding(.trailing, StazaSpacing.md)
        .padding(.vertical, StazaSpacing.xs + StazaSpacing.xxs)
        .stazaGlass(cornerRadius: StazaRadius.panel + StazaSpacing.xs)
    }
}

/// The round button left of the timeline: play, 2×, skip to the end, restart,
/// or center again after the map was moved (`ReplayButton`).
private struct ReplayRoundButton: View {
    let model: ReplayModel

    var body: some View {
        let state = model.button
        Button {
            model.tapButton()
        } label: {
            Group {
                if let symbol = state.systemImage {
                    Image(systemName: symbol)
                        .font(.title3.weight(.bold))
                        .contentTransition(.symbolEffect(.replace))
                } else if case .speed(let next) = state {
                    Text(verbatim: "\(next)×")
                        .font(.system(size: 17, weight: .bold).width(.condensed).monospacedDigit())
                }
            }
            .foregroundStyle(StazaColor.onAccent)
            .frame(width: 44, height: 44)
            .background(StazaColor.accent, in: Circle())
        }
        .buttonStyle(.plain)
        .disabled(model.basemap == nil)
        .animation(.snappy, value: state)
        .accessibilityLabel(Text(state.accessibilityLabel))
        .accessibilityIdentifier("replayPlayPause")
    }
}

/// Distance ridden and time of day, at the trailing end of the timeline.
private struct ReplayReadout: View {
    @Environment(\.locale) private var locale
    let model: ReplayModel

    var body: some View {
        let hud = model.hud
        VStack(alignment: .trailing, spacing: 2) {
            Text(verbatim: ReplayHUD.distanceLabel(hud.distanceMeters, locale: locale))
                .font(Font.footnote.weight(.medium).width(.condensed).monospacedDigit())
                .foregroundStyle(StazaColor.textPrimary)
            Text(Date(timeIntervalSince1970: hud.timestampMs / 1000), format: .dateTime.hour().minute())
                .font(StazaFont.metricTiny)
                .foregroundStyle(StazaColor.textMuted)
        }
        .lineLimit(1)
        .fixedSize()
        .dynamicTypeSize(...DynamicTypeSize.accessibility1)
        .accessibilityElement(children: .combine)
    }
}
