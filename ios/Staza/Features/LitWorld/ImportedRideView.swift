import SwiftUI

/// What follows an import: the new ride as light ride, and from there into the lit world.
struct ImportedRideView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(AppContainer.self) private var container
    @State private var model: ActivityDetailModel?
    let activity: ActivityHistoryItem

    var body: some View {
        Group {
            switch model?.state ?? .loading {
            case .loaded(let detail):
                LightRideView(detail: detail, onShowWorld: { dismiss() })
            case .failed(let message):
                ZStack {
                    Color.black.ignoresSafeArea()
                    VStack(spacing: StazaSpacing.md) {
                        StazaErrorView(title: "activityDetail.error.title", message: message, retryTitle: "action.retry") { Task { await model?.load() } }
                        Button("lightRide.showWorld") { dismiss() }.buttonStyle(.stazaSecondary)
                    }
                    .padding(StazaSpacing.lg)
                }
            case .loading:
                ZStack {
                    Color.black.ignoresSafeArea()
                    StazaLoadingView(title: "lightRide.loading")
                }
            }
        }
        .task {
            let model = self.model ?? ActivityDetailModel(api: container.apiClient, activityId: activity.id)
            self.model = model
            await model.load()
        }
    }
}
