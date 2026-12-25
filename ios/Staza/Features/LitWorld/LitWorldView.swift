import SwiftUI

/// The player's own world in full screen: a still map on which every ride glows in its colour.
struct LitWorldView: View {
    @Environment(AppContainer.self) private var container
    @State private var model: LitWorldModel?
    var onAddActivity: () -> Void = {}

    var body: some View {
        ZStack {
            Color(LitWorldStyle.night)
            switch model?.state ?? .loading {
            case .loading:
                StazaLoadingView(title: "litWorld.loading")
            case .empty:
                StazaStateView(systemImage: "moon.stars.fill", tint: StazaColor.accent, title: Text("litWorld.empty.title"), message: Text("litWorld.empty.body")) {
                    Button { onAddActivity() } label: { Label("litWorld.empty.action", systemImage: "plus") }
                        .buttonStyle(.stazaPrimaryWide)
                        .accessibilityIdentifier("litWorldAddFirst")
                }
                .padding(.horizontal, StazaSpacing.lg)
                .accessibilityIdentifier("litWorldEmpty")
            case .failed(let message):
                StazaErrorView(title: "litWorld.error.title", message: message, retryTitle: "action.retry") { Task { await load() } }
                    .padding(.horizontal, StazaSpacing.lg)
            case .loaded(let content):
                LitWorldMapView(content: content)
                    .accessibilityLabel(Text("litWorld.accessibility \(content.count)"))
                    .accessibilityIdentifier("litWorldMap")
            }
        }
        .ignoresSafeArea()
        .overlay(alignment: .topTrailing) { if isLoaded { addButton } }
        .overlay(alignment: .bottom) { if isLoaded { credits } }
        .toolbar(.hidden, for: .navigationBar)
        .toolbarBackground(.hidden, for: .tabBar)
        .task(id: Trigger(revision: container.dataRevision, focus: container.litWorldFocus)) { await load() }
    }

    private struct Trigger: Equatable {
        let revision: Int
        let focus: String?
    }

    private var isLoaded: Bool { if case .loaded = model?.state { true } else { false } }

    private func load() async {
        let model = self.model ?? LitWorldModel(api: container.apiClient)
        self.model = model
        await model.load(focus: container.litWorldFocus)
    }

    private var addButton: some View {
        Button { onAddActivity() } label: {
            Image(systemName: "plus")
                .font(.headline)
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
            .padding(.bottom, StazaSpacing.sm)
            .allowsHitTesting(false)
    }
}
