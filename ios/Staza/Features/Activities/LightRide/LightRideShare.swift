import Observation
import SwiftUI
import UIKit

/// Makes the video of a light ride and hands it over for sharing. Finished videos are kept while the
/// screen is open, so sending one to a second app takes no second wait.
@MainActor
@Observable
final class LightRideShare {
    enum State: Equatable {
        case idle
        /// 0 to 1.
        case making(Double)
        case failed(Failure)
    }

    enum Failure: Equatable {
        /// Nothing is left once start and finish are hidden.
        case tooShort
        /// The app went to the background.
        case interrupted
        case other
    }

    /// A finished video, on its way to the share sheet.
    struct Video: Identifiable {
        let url: URL
        var id: URL { url }
    }

    private(set) var state = State.idle
    var video: Video?
    @ObservationIgnored private var task: Task<Void, Never>?
    /// Late progress of a cancelled run must not move the next one's bar.
    @ObservationIgnored private var run = 0
    @ObservationIgnored private var finished: [String: URL] = [:]
    private let folder: URL
    private let format: LightRideExporter.Format

    init(folder: URL = FileManager.default.temporaryDirectory.appending(path: "light-ride", directoryHint: .isDirectory), format: LightRideExporter.Format = .init()) {
        self.folder = folder
        self.format = format
    }

    var isMaking: Bool { if case .making = state { true } else { false } }
    /// A video is being made or handed over.
    var isBusy: Bool { isMaking || video != nil }

    /// `key` names the selected clip; `clip` prepares it.
    func start(key: String, title: String, highlight: String? = nil, distance: String?, clip: @escaping @MainActor () async throws -> LightRideRenderer) {
        guard !isMaking else { return }
        if let url = finished[key], FileManager.default.fileExists(atPath: url.path) {
            video = Video(url: url)
            return
        }
        state = .making(0)
        let previous = task
        run += 1
        let number = run
        task = Task {
            // A cancelled one first puts its file and the screen lock back in order.
            await previous?.value
            guard !Task.isCancelled else { return }
            // The screen would lock and stop the work.
            UIApplication.shared.isIdleTimerDisabled = true
            defer { UIApplication.shared.isIdleTimerDisabled = false }
            do {
                let renderer = try await clip()
                defer { renderer.stream?.stop() }
                let url = try target(key: key, title: title)
                try await LightRideExporter.export(renderer, title: title, highlight: highlight, distance: distance, to: url, format: format) { value in
                    Task { @MainActor in
                        guard number == self.run, case .making(let current) = self.state, value > current else { return }
                        self.state = .making(value)
                    }
                }
                try Task.checkCancellation()
                finished[key] = url
                state = .idle
                video = Video(url: url)
            } catch {
                // A stop has already set its own state.
                guard !Task.isCancelled else { return }
                state = .failed(error as? LightRideModel.Failure == .tooShort ? .tooShort : .other)
            }
        }
    }

    func cancel() { stop(.idle) }

    /// The system allows no graphics work in the background.
    func interrupt() { if isMaking { stop(.failed(.interrupted)) } }

    func dismissFailure() { if case .failed = state { state = .idle } }

    /// Ends the work and deletes the videos; call when the screen closes.
    func close() {
        cancel()
        finished = [:]
        try? FileManager.default.removeItem(at: folder)
    }

    private func stop(_ next: State) {
        task?.cancel()
        state = next
    }

    /// The file's name is what people see in a chat or a mail.
    private func target(key: String, title: String) throws -> URL {
        let folder = folder.appending(path: key, directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let name = title.components(separatedBy: CharacterSet.alphanumerics.union(CharacterSet(charactersIn: " -_.")).inverted).joined()
            .trimmingCharacters(in: CharacterSet(charactersIn: " ."))
        return folder.appending(path: name.isEmpty ? "Staza.mp4" : "Staza - \(name.prefix(60)).mp4")
    }
}

/// The system's share sheet.
struct ActivityShareSheet: UIViewControllerRepresentable {
    let url: URL

    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: [url], applicationActivities: nil)
    }

    func updateUIViewController(_ controller: UIActivityViewController, context: Context) {}
}
