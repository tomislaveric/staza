import Foundation

/// Runs the import of the overlay's current file and hands its result to the overlay.
/// It outlives its screen when the server already has the whole file.
@MainActor
final class ActivityUpload {
    private let model: ActivityImportModel
    private let file: PendingFitImport
    private let container: AppContainer
    private var work: Task<Void, Never>?
    /// The overlay moved on while the server was still processing.
    private var isFinishingAlone = false

    init(file: PendingFitImport, container: AppContainer) {
        self.file = file
        self.container = container
        model = ActivityImportModel(api: container.apiClient, file: file)
        container.overlay.upload = self
    }

    /// Stays as it was once the overlay moved on, so nothing flashes up while the screen slides away.
    var state: ActivityImportModel.State { isFinishingAlone ? .processing : model.state }

    /// Nil when the overlay has moved on already, or when a step still runs, as after a double tap.
    @discardableResult
    func run(_ step: @escaping @MainActor (ActivityImportModel) async -> Void) -> Task<Void, Never>? {
        let overlay = container.overlay
        guard overlay.upload === self, work == nil else { return nil }
        let work = Task {
            await step(model)
            work = nil
            if isFinishingAlone {
                FitFileStaging.discard(file.fileURL)
                // Also after an error: the server may have the activity although its answer got lost.
                container.playerDataChanged()
            } else if overlay.upload === self, case .imported(let id) = model.state {
                overlay.finishImport(activityId: id)
            }
        }
        self.work = work
        return work
    }

    /// The overlay moves on. True when the upload finishes alone and discards the file itself.
    func leave() -> Bool {
        if model.state == .processing {
            isFinishingAlone = true
        } else {
            work?.cancel()
        }
        return isFinishingAlone
    }
}
