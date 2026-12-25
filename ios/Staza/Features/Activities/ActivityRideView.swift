import SwiftUI

/// Loads an activity and shows it as light ride, and from there the way into the lit world.
struct ActivityRideView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(AppContainer.self) private var container
    @State private var model: ActivityDetailModel?
    let activityId: String
    /// Closes the ride as well.
    let onShowWorld: () -> Void

    var body: some View {
        Group {
            switch model?.state ?? .loading {
            case .loaded(let detail):
                LightRideView(detail: detail, onShowWorld: onShowWorld)
                    .task { await container.newActivities.opened(activityId) }
            case .failed(let message):
                ZStack {
                    Color.black.ignoresSafeArea()
                    VStack(spacing: StazaSpacing.md) {
                        StazaErrorView(title: "activityDetail.error.title", message: message, retryTitle: "action.retry") { Task { await model?.load() } }
                        Button("lightRide.showWorld", action: onShowWorld).buttonStyle(.stazaSecondary)
                        Button("action.close") { dismiss() }
                    }
                    .padding(StazaSpacing.lg)
                }
            case .loading:
                ZStack {
                    Color.black.ignoresSafeArea()
                    StazaLoadingView(title: "lightRide.loading")
                }
                .overlay(alignment: .topTrailing) { OverlayCloseButton { dismiss() } }
            }
        }
        .task {
            let model = self.model ?? ActivityDetailModel(api: container.apiClient, activityId: activityId)
            self.model = model
            await model.load()
        }
    }
}
