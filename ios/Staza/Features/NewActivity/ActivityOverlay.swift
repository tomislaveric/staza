import Foundation
import Observation

/// What the full-screen overlay shows. Every way to a new activity goes through `open`.
@MainActor
@Observable
final class ActivityOverlay {
    enum Route: Hashable {
        /// A staged file; it turns into its video once it is imported.
        case file(PendingFitImport)
        case activity(String)
    }

    private(set) var current: Route?
    /// Shown one after the other, each when the one before is closed.
    private(set) var waiting: [Route] = []
    /// An upload runs, or a video is being made or handed over. Set by the views.
    var isBusy = false

    func open(_ route: Route) {
        guard route != current else { return }
        if isBusy {
            if !waiting.contains(route) { waiting.append(route) }
        } else {
            waiting.removeAll { $0 == route }
            show(route)
        }
    }

    /// The upload becomes the video, in place.
    func finishImport(activityId: String) {
        guard case .file = current else { return }
        show(.activity(activityId))
    }

    /// Shows the next waiting route, if any.
    func close() {
        show(waiting.isEmpty ? nil : waiting.removeFirst())
    }

    private func show(_ route: Route?) {
        if case .file(let file) = current { FitFileStaging.discard(file.fileURL) }
        current = route
        isBusy = false
    }
}
