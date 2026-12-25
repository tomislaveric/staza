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
    /// What is shown must not be replaced: a file until it is imported or closed, also while it asks for the sport or
    /// has failed; a video while it is being made or handed over, which its screen sets.
    var isBusy = false
    /// The upload of the current file, once its screen has appeared.
    @ObservationIgnored var upload: ActivityUpload?

    func open(_ route: Route) {
        guard route != current else { return }
        if isBusy {
            if !waiting.contains(route) { waiting.append(route) }
        } else {
            waiting.removeAll { $0 == route }
            show(route)
        }
    }

    /// For a screen that may already be on its way out: what follows it is not its business.
    func setBusy(_ value: Bool, for route: Route) {
        if route == current { isBusy = value }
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
        if case .file(let file) = current, upload?.leave() != true { FitFileStaging.discard(file.fileURL) }
        upload = nil
        current = route
        if case .file = route { isBusy = true } else { isBusy = false }
    }
}
