import SwiftUI

/// A ride: its title in the navigation bar, the replay map with its HUD, and what was collected below it.
struct ActivityDetailView: View {
    @Environment(AppContainer.self) private var container
    @State private var model: ActivityDetailModel?
    let activity: ActivityHistoryItem
    /// True right after an import: the XP payoff plays above the replay.
    var showsImportPayoff = false

    var body: some View {
        ScrollViewReader { proxy in
        ScrollView {
            VStack(alignment: .leading, spacing: StazaSpacing.md) {
                switch model?.state ?? .loading {
                case .loading:
                    StazaLoadingView(title: "activityDetail.loading")
                case .failed(let message):
                    StazaErrorView(title: "activityDetail.error.title", message: message) {
                        Task { await model?.load() }
                    }
                case .loaded(let detail):
                    if showsImportPayoff, let payoff = detail.replay?.outcome.flatMap(ImportPayoff.init(outcome:)) {
                        ImportPayoffCard(payoff: payoff, importID: activity.id)
                    }
                    if ReplayTimeline(detail: detail) != nil {
                        ReplayView(detail: detail) { anchor in
                            withAnimation(.snappy) { proxy.scrollTo(anchor, anchor: anchor == ReplayView.mapAnchor ? .center : .top) }
                        }
                    } else {
                        StazaCard {
                            StazaStateView(systemImage: "map", title: Text("activityDetail.replay.unavailable"))
                        }
                        .accessibilityIdentifier("activityDetailReplay")
                    }
                }
            }
            .padding(.horizontal, StazaSpacing.md)
            .padding(.vertical, StazaSpacing.sm)
        }
        .stazaScreen()
        .navigationTitle(activity.title)
        .navigationBarTitleDisplayMode(.inline)
        .task {
            let model = self.model ?? ActivityDetailModel(api: container.apiClient, activityId: activity.id)
            self.model = model
            await model.load()
        }
        .refreshable { await model?.load() }
        }
    }
}
