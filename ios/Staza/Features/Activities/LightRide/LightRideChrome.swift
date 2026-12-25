import Observation

/// Which controls lie on the picture. ✕ and the map credits always do.
struct LightRideChrome: Equatable {
    let showsStyles, showsSkip, showsMode, showsReplay, showsActions: Bool

    init(isFinished: Bool, isTapped: Bool, isVoiceOver: Bool) {
        // With VoiceOver nobody can guess that a tap brings them.
        showsSkip = !isFinished && (isTapped || isVoiceOver)
        showsStyles = isFinished || showsSkip
        showsMode = isFinished
        showsReplay = isFinished
        showsActions = isFinished
    }
}

/// A tap on the picture, which shows the controls for a few seconds.
@MainActor
@Observable
final class LightRideTap {
    private(set) var isActive = false
    @ObservationIgnored private var timer: Task<Void, Never>?
    private let duration: Duration

    init(duration: Duration = .seconds(4)) { self.duration = duration }

    func toggle() { if isActive { end() } else { begin() } }

    /// The controls are in use, so their time starts again.
    func extend() { if isActive { begin() } }

    func end() {
        timer?.cancel()
        isActive = false
    }

    private func begin() {
        timer?.cancel()
        isActive = true
        timer = Task { [weak self, duration] in
            try? await Task.sleep(for: duration)
            if !Task.isCancelled { self?.isActive = false }
        }
    }
}
