import SwiftUI

/// Loads an activity and shows it as light ride, and from there the way into the lit world.
struct ActivityRideView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(AppContainer.self) private var container
    @State private var model: ActivityDetailModel?
    let activity: ActivityHistoryItem
    /// Called before the ride closes.
    let onShowWorld: () -> Void

    var body: some View {
        Group {
            switch model?.state ?? .loading {
            case .loaded(let detail):
                LightRideView(detail: detail, onShowWorld: showWorld)
            case .failed(let message):
                ZStack {
                    Color.black.ignoresSafeArea()
                    VStack(spacing: StazaSpacing.md) {
                        StazaErrorView(title: "activityDetail.error.title", message: message, retryTitle: "action.retry") { Task { await model?.load() } }
                        Button("lightRide.showWorld", action: showWorld).buttonStyle(.stazaSecondary)
                        Button("action.close") { dismiss() }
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

    private func showWorld() {
        onShowWorld()
        dismiss()
    }
}
