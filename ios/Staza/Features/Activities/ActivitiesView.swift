import SwiftUI

/// All activities; each opens its light ride.
struct ActivitiesView: View {
    @Environment(\.locale) private var locale
    @Environment(AppContainer.self) private var container
    @State private var model: ActivitiesModel?
    var onAddActivity: () -> Void = {}

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: StazaSpacing.md) {
                switch model?.state ?? .loading {
                case .loading:
                    StazaLoadingView(title: "activities.loading")
                case .failed(let message):
                    StazaErrorView(title: "activities.error.title", message: message) {
                        Task { await model?.load() }
                    }
                case .loaded(let content):
                    if content.activities.isEmpty {
                        StazaStateView(systemImage: "figure.outdoor.cycle", tint: StazaColor.accent, title: Text("activities.empty")) {
                            Button { onAddActivity() } label: { Label("action.addActivity", systemImage: "plus") }
                                .buttonStyle(.stazaPrimaryWide)
                        }
                        .accessibilityIdentifier("activitiesEmpty")
                    } else {
                        summaryRow(content.summary)
                        credits
                        ForEach(content.activities) { activity in row(activity) }
                    }
                }
            }
            .padding(.horizontal, StazaSpacing.md)
            .padding(.vertical, StazaSpacing.sm)
        }
        .stazaScreen()
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button { onAddActivity() } label: { Label("action.addActivity", systemImage: "plus") }
                    .accessibilityIdentifier("addActivityButton")
            }
        }
        .task(id: container.dataRevision) {
            let model = self.model ?? ActivitiesModel(api: container.apiClient)
            self.model = model
            await model.load()
            // The shell loads them with every change; this is for a time without a network.
            if container.trails.tracks == nil { await container.trails.load() }
        }
        .refreshable {
            await model?.load()
            await container.trails.load()
        }
    }

    private func summaryRow(_ summary: ActivityHistorySummary) -> some View {
        StazaCard {
            HStack(alignment: .top, spacing: StazaSpacing.md) {
                StatTile(label: "profile.activities", value: StazaFormat.number(Double(summary.count), locale: locale))
                StatTile(label: "profile.distance", value: StazaFormat.distance(meters: summary.distanceMeters, locale: locale))
                StatTile(label: "profile.collectibles", value: StazaFormat.number(Double(summary.collected), locale: locale), tint: StazaColor.accent)
            }
        }
        .accessibilityElement(children: .combine)
    }

    /// Required wherever the map data is shown; once for all pictures.
    private var credits: some View {
        Text(verbatim: LightRideBranding.credits)
            .font(.caption2)
            .foregroundStyle(StazaColor.textSubtle)
            .frame(maxWidth: .infinity)
            .multilineTextAlignment(.center)
    }

    private func row(_ activity: ActivityHistoryItem) -> some View {
        Button { container.overlay.open(.activity(activity.id)) } label: { TrailCard(activity: activity) }
            .buttonStyle(.plain)
            .accessibilityIdentifier("activityRow")
    }
}

#Preview {
    NavigationStack {
        ActivitiesView().navigationTitle("tab.activities")
    }
    .environment(AppContainer())
    .preferredColorScheme(.dark)
}
