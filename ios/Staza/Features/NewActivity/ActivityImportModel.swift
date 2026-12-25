import Foundation
import Observation

enum ImportSport: String, CaseIterable, Identifiable, Sendable {
    case cycling, running, hiking
    var id: String { rawValue }

    var titleKey: LocalizedStringResource {
        switch self {
        case .cycling: "addActivity.sport.cycling"
        case .running: "addActivity.sport.running"
        case .hiking: "addActivity.sport.hiking"
        }
    }
}

struct ImportedActivityResponse: Decodable, Sendable {
    struct Activity: Decodable, Sendable { let id: String }
    let activity: Activity
}

private struct InspectResponse: Decodable, Sendable { let sport: String? }

/// Inspects and uploads one staged file. When its task is cancelled it stops without a new state.
@MainActor
@Observable
final class ActivityImportModel {
    enum State: Equatable {
        case inspecting
        case needsSport
        case uploading(Double)
        case processing
        case failed(String)
        case imported(String)
    }

    private(set) var state: State = .inspecting
    private let api: APIClient
    private let file: PendingFitImport
    /// Nil until the file or the player says it.
    private var sport: ImportSport?
    /// One key per file, so the server recognises a retry.
    private let idempotencyKey = UUID().uuidString

    init(api: APIClient, file: PendingFitImport) {
        self.api = api
        self.file = file
    }

    /// Inspects the file and uploads it when the sport is known.
    func start() async {
        state = .inspecting
        do {
            let inspected: InspectResponse = try await api.upload("/api/activities/inspect", file: multipart)
            if Task.isCancelled { return }
            sport = inspected.sport.flatMap(ImportSport.init(rawValue:))
        } catch {
            fail(error)
            return
        }
        if let sport { await upload(sport) } else { state = .needsSport }
    }

    func choose(_ sport: ImportSport) async {
        guard state == .needsSport else { return }
        self.sport = sport
        await upload(sport)
    }

    /// Goes on where it failed.
    func retry() async {
        guard case .failed = state else { return }
        if let sport { await upload(sport) } else { await start() }
    }

    private var multipart: MultipartFile {
        MultipartFile(fieldName: "fit", fileName: file.fileName, mimeType: "application/octet-stream", fileURL: file.fileURL)
    }

    private func upload(_ sport: ImportSport) async {
        state = .uploading(0)
        do {
            let response: ImportedActivityResponse = try await api.upload(
                "/api/activities/import",
                file: multipart,
                fields: ["sport": sport.rawValue],
                headers: ["Idempotency-Key": idempotencyKey],
                progress: { [weak self] fraction in
                    Task { @MainActor in self?.uploadProgressed(fraction) }
                }
            )
            if Task.isCancelled { return }
            state = .imported(response.activity.id)
        } catch {
            fail(error)
        }
    }

    private func fail(_ error: Error) {
        // The client wraps a cancelled request like any other failure.
        if Task.isCancelled { return }
        state = .failed((error as? APIError)?.errorDescription ?? error.localizedDescription)
    }

    private func uploadProgressed(_ fraction: Double) {
        guard case .uploading = state else { return }
        state = fraction >= 1 ? .processing : .uploading(fraction)
    }
}
