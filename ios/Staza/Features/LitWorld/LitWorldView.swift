import SwiftUI

/// The player's own world in full screen: a still map on which every ride glows in its colour.
struct LitWorldView: View {
    @Environment(AppContainer.self) private var container
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var model: LitWorldModel?
    var onAddActivity: (AddActivityView.Start) -> Void = { _ in }

    var body: some View {
        ZStack {
            Color(LitWorldStyle.night).ignoresSafeArea()
            switch model?.state ?? .loading {
            case .loading:
                message { StazaLoadingView(title: "litWorld.loading") }
            case .empty:
                message { empty }
            case .failed(let failure):
                message {
                    StazaErrorView(title: "litWorld.error.title", message: failure, retryTitle: "action.retry") { Task { await load() } }
                        .padding(.horizontal, StazaSpacing.lg)
                }
            case .loaded(let content):
                LitWorldMapView(content: content)
                    .ignoresSafeArea()
                    .accessibilityLabel(Text("litWorld.accessibility \(content.count)"))
                    .accessibilityIdentifier("litWorldMap")
            }
        }
        .overlay(alignment: .topTrailing) { if isLoaded { addButton } }
        // An inset, so that the card never lies on a message or its buttons; the map runs on underneath.
        .safeAreaInset(edge: .bottom, spacing: 0) { bottom }
        .toolbar(.hidden, for: .navigationBar)
        .toolbarBackground(.hidden, for: .tabBar)
        .task(id: Trigger(revision: container.dataRevision, focus: container.litWorldFocus)) { await load() }
    }

    /// Centred, and scrollable when large text needs more than the screen.
    private func message(@ViewBuilder _ content: () -> some View) -> some View {
        let content = content()
        return GeometryReader { proxy in
            ScrollView {
                content.frame(maxWidth: .infinity, minHeight: proxy.size.height)
            }
            .scrollBounceBehavior(.basedOnSize)
        }
    }

    private var empty: some View {
        StazaStateView(systemImage: "moon.stars.fill", tint: StazaColor.accent, title: Text("litWorld.empty.title"), message: Text("litWorld.empty.body")) {
            VStack(spacing: StazaSpacing.sm) {
                Button("litWorld.empty.strava") { onAddActivity(.strava) }
                    // Not next to the shining button of the card.
                    .buttonStyle(StazaButtonStyle(kind: .primary, fullWidth: true, glows: container.newActivities.card.isEmpty))
                    .accessibilityIdentifier("litWorldAddFirst")
                Button("litWorld.empty.file") { onAddActivity(.file) }
                    .buttonStyle(StazaButtonStyle(kind: .secondary, fullWidth: true))
                    .accessibilityIdentifier("litWorldUploadFile")
            }
            // Large text wraps the button titles.
            .multilineTextAlignment(.center)
        }
        .padding(.horizontal, StazaSpacing.lg)
        .accessibilityIdentifier("litWorldEmpty")
    }

    private var bottom: some View {
        let card = container.newActivities.card
        return VStack(spacing: StazaSpacing.sm) {
            if !card.isEmpty {
                NewActivityCard(activities: card, onOpen: openNewest, onSettle: settle)
                    .padding(.horizontal, StazaSpacing.md)
                    .transition(.asymmetric(insertion: .move(edge: .bottom).combined(with: .opacity), removal: .opacity))
            }
            if isLoaded { credits }
        }
        .padding(.bottom, card.isEmpty && !isLoaded ? 0 : StazaSpacing.sm)
        .animation(reduceMotion ? nil : .snappy, value: card.isEmpty)
    }

    private func openNewest() {
        // Read before settling, which empties the card.
        guard let newest = container.newActivities.card.first?.id else { return }
        settle()
        container.overlay.open(.activity(newest))
    }

    private func settle() {
        Task { await container.newActivities.settle() }
    }

    private struct Trigger: Equatable {
        let revision: Int
        let focus: WorldFocus?
    }

    private var isLoaded: Bool { if case .loaded = model?.state { true } else { false } }

    private func load() async {
        let model = self.model ?? LitWorldModel(api: container.apiClient)
        self.model = model
        await model.load(focus: container.litWorldFocus)
    }

    private var addButton: some View {
        Button { onAddActivity(.choice) } label: {
            Image(systemName: "plus")
                .font(.headline)
                // The circle does not grow with the text size.
                .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
                .foregroundStyle(StazaColor.textPrimary)
                .frame(width: 44, height: 44)
                .background(.black.opacity(0.45), in: Circle())
        }
        .accessibilityLabel(Text("action.addActivity"))
        .accessibilityIdentifier("addActivityButton")
        .padding(StazaSpacing.md)
    }

    private var credits: some View {
        // Required wherever the map data is shown.
        Text(verbatim: LightRideBranding.credits)
            .font(.caption2)
            .foregroundStyle(.white.opacity(0.8))
            .padding(.horizontal, StazaSpacing.sm)
            .padding(.vertical, StazaSpacing.xs)
            .background(.black.opacity(0.45), in: Capsule())
            .allowsHitTesting(false)
    }
}
