import AVFoundation
import SwiftUI

/// Dark Berlin seen from above. A trail in the shape of the S runs through it once and lights the city, then the picture
/// stands still. Film and picture ship with the app and are made by `SignInFilmTests`.
struct AuthBackdrop: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase
    @State private var film = AuthFilm()

    var body: some View {
        ZStack {
            if film.isFinished || reduceMotion {
                Image("SignIn").resizable().scaledToFit()
            } else {
                AuthFilmView(player: film.player).aspectRatio(AuthFilm.aspect, contentMode: .fit)
            }
        }
        .mask { fade(.horizontal, 0.2) }
        .mask { fade(.vertical, 0.08) }
        .onAppear { if !reduceMotion { film.play() } }
        // The system stops the film when the app leaves the screen; then the last picture is there on return.
        .onChange(of: scenePhase) { if scenePhase == .background { film.finish() } }
        .onChange(of: reduceMotion) { if reduceMotion { film.finish() } }
        .accessibilityHidden(true)
    }

    /// The city ends in the background of the app, without an edge.
    private func fade(_ axis: Axis, _ share: Double) -> some View {
        LinearGradient(
            stops: [.init(color: .clear, location: 0), .init(color: .black, location: share),
                    .init(color: .black, location: 1 - share), .init(color: .clear, location: 1)],
            startPoint: axis == .horizontal ? .leading : .top,
            endPoint: axis == .horizontal ? .trailing : .bottom
        )
    }
}

/// Plays the film once. Without a film there is the last picture.
@MainActor
@Observable
final class AuthFilm {
    static let aspect: CGFloat = 0.8
    private(set) var isFinished = false
    @ObservationIgnored let player = AVPlayer()
    @ObservationIgnored private var hasStarted = false
    @ObservationIgnored private var watch: Task<Void, Never>?

    func play() {
        guard !hasStarted else { return }
        hasStarted = true
        guard let url = Bundle.main.url(forResource: "SignIn", withExtension: "mp4") else { return finish() }
        let item = AVPlayerItem(url: url)
        player.isMuted = true
        player.preventsDisplaySleepDuringVideoPlayback = false
        player.actionAtItemEnd = .pause
        player.replaceCurrentItem(with: item)
        player.play()
        watch = Task { [weak self] in
            // The film takes 3.2 seconds. If it cannot be played, the picture still comes.
            let limit = ContinuousClock.now + .seconds(6)
            while !Task.isCancelled, ContinuousClock.now < limit, item.status != .failed,
                  item.duration.isNumeric == false || item.currentTime() < item.duration {
                try? await Task.sleep(for: .milliseconds(100))
            }
            if !Task.isCancelled { self?.finish() }
        }
    }

    func finish() {
        hasStarted = true
        watch?.cancel()
        player.pause()
        isFinished = true
    }
}

private struct AuthFilmView: UIViewRepresentable {
    let player: AVPlayer

    final class PlayerView: UIView {
        override class var layerClass: AnyClass { AVPlayerLayer.self }
    }

    func makeUIView(context: Context) -> PlayerView {
        let view = PlayerView()
        (view.layer as? AVPlayerLayer)?.player = player
        return view
    }

    func updateUIView(_ view: PlayerView, context: Context) {}
}
