import Foundation
import Observation
import UIKit

/// The player's trails for everything outside the video and the world: their lines, and the pictures behind them. Pictures
/// are made one at a time and only while somebody waits for them.
@MainActor
@Observable
final class TrailPictures {
    typealias Maker = @Sendable (_ activity: String, _ style: LightStyle) async throws -> UIImage

    /// Newest first; nil until an answer arrived.
    private(set) var tracks: [TrailTrack]?
    /// Counts answers of the server, also unchanged ones: the network is there, so missing pictures are worth another try.
    private(set) var answers = 0
    private var byId: [String: TrailTrack] = [:]

    private let api: APIClient
    private let cache: TrailPictureCache
    private let make: Maker
    @ObservationIgnored private let shown = NSCache<NSString, UIImage>()
    /// From videos seen, until their track is known.
    @ObservationIgnored private var handedOver: [String: UIImage] = [:]
    @ObservationIgnored private let turn = Turn()
    @ObservationIgnored private var startedLoads = 0
    @ObservationIgnored private var appliedLoad = 0
    @ObservationIgnored private var answer: LitWorldResponse?

    init(api: APIClient, cache: TrailPictureCache = TrailPictureCache(), maker: Maker? = nil) {
        self.api = api
        self.cache = cache
        if let maker {
            make = maker
        } else {
            let maker = TrailPictureMaker(api: api)
            make = { try await maker.picture(of: $0, style: $1) }
        }
        // About four megabytes each.
        shown.countLimit = 16
    }

    /// Loads the lines. What is there stays when it fails; the lists work without them.
    func load() async {
        startedLoads += 1
        let load = startedLoads
        guard let answer: LitWorldResponse = try? await api.get("/api/world/lit"), load > appliedLoad else { return }
        answers += 1
        guard answer != self.answer else { return }
        let tracks = await Self.tracks(answer)
        // The session may have ended meanwhile, or a later answer was faster.
        guard load > appliedLoad else { return }
        appliedLoad = load
        self.answer = answer
        self.tracks = tracks
        byId = Dictionary(tracks.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
    }

    func track(_ activity: String) -> TrailTrack? { byId[activity] }

    /// At once if it was shown a moment ago.
    func shownPicture(of track: TrailTrack, style: LightStyle) -> UIImage? { shown.object(forKey: track.key(style: style) as NSString) }

    /// The picture for a card: a kept one, or else a new one if `mayMake`. Nil when there is none to be had now.
    func picture(of track: TrailTrack, style: LightStyle, mayMake: Bool = true) async -> UIImage? {
        let key = track.key(style: style), session = cache.session, cache = cache
        if let picture = shown.object(forKey: key as NSString) { return picture }
        if let picture = handedOver.removeValue(forKey: Self.name(track.id, style)) {
            keep(picture, as: key, session: session)
            return picture
        }
        let kept = await Task.detached(priority: .userInitiated) { cache.data(key).flatMap(UIImage.init)?.preparingForDisplay() }.value
        guard cache.session == session else { return nil }
        if let kept {
            shown.setObject(kept, forKey: key as NSString)
            return kept
        }
        guard mayMake, !Task.isCancelled else { return nil }
        return await turn.run { [make] in
            guard let picture = try? await make(track.id, style), !Task.isCancelled, cache.session == session else { return nil }
            self.keep(picture, as: key, session: session)
            return picture
        }
    }

    /// The last picture of a video that was watched, so nobody has to make it again.
    func handOver(_ picture: UIImage, of activity: String, style: LightStyle) {
        if let track = byId[activity] {
            keep(picture, as: track.key(style: style), session: cache.session)
        } else {
            handedOver[Self.name(activity, style)] = picture
        }
    }

    /// Nothing of this player stays on the device.
    func forget() {
        cache.clear()
        shown.removeAllObjects()
        handedOver = [:]
        tracks = nil
        byId = [:]
        answer = nil
        appliedLoad = startedLoads
    }

    private func keep(_ picture: UIImage, as key: String, session: TrailPictureCache.Session) {
        shown.setObject(picture, forKey: key as NSString)
        let cache = cache
        Task.detached(priority: .utility) {
            if let data = picture.heicData() { cache.save(data, as: key, session: session) }
        }
    }

    private static func name(_ activity: String, _ style: LightStyle) -> String { "\(style.id) \(activity)" }

    nonisolated private static func tracks(_ answer: LitWorldResponse) async -> [TrailTrack] {
        await Task.detached(priority: .userInitiated) { answer.activities.reversed().compactMap(TrailTrack.init) }.value
    }
}

/// Lets one piece of work run after the other. Who stops waiting loses the place.
@MainActor
private final class Turn {
    private var isBusy = false
    private var waiting: [(id: UUID, resume: CheckedContinuation<Bool, Never>)] = []

    func run<Value: Sendable>(_ work: @MainActor () async -> Value?) async -> Value? {
        if isBusy {
            let id = UUID()
            let isNext = await withTaskCancellationHandler {
                await withCheckedContinuation { continuation in
                    if Task.isCancelled { continuation.resume(returning: false) } else { waiting.append((id, continuation)) }
                }
            } onCancel: {
                Task { @MainActor in self.leave(id) }
            }
            guard isNext else { return nil }
        }
        isBusy = true
        defer { next() }
        return Task.isCancelled ? nil : await work()
    }

    private func leave(_ id: UUID) {
        guard let index = waiting.firstIndex(where: { $0.id == id }) else { return }
        waiting.remove(at: index).resume.resume(returning: false)
    }

    /// Stays busy when somebody waits, so that no newcomer gets in between.
    private func next() {
        if waiting.isEmpty { isBusy = false } else { waiting.removeFirst().resume.resume(returning: true) }
    }
}
