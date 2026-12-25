import SwiftUI

/// An activity in Trails: its trail glows at once as a line, then the real city appears around it.
struct TrailCard: View {
    @Environment(\.locale) private var locale
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(AppContainer.self) private var container
    let activity: ActivityHistoryItem
    @State private var picture: Picture?

    private static let framing = TrailFraming.card
    /// Cards that only fly by are not worth the work.
    private static let patience = Duration.milliseconds(200)

    private struct Picture: Equatable {
        let key: String
        let image: UIImage
    }

    private struct Request: Equatable {
        let key: String?
        /// A video that is open needs the graphics chip.
        let mayMake: Bool
        /// Another try for cards that stayed without a picture.
        let answers: Int
    }

    var body: some View {
        let track = container.trails.track(activity.id)
        let style = container.lightStyles.style(of: activity.id, saved: track?.style)
        VStack(alignment: .leading, spacing: 0) {
            date
                .padding(.horizontal, StazaSpacing.md)
                .padding(.top, StazaSpacing.md)
                .padding(.bottom, StazaSpacing.sm)
            if let track {
                // Below the date, over which the picture reaches.
                trail(track, style).zIndex(-1)
            }
            texts
                .padding(.horizontal, StazaSpacing.md)
                .padding(.top, track == nil ? 0 : StazaSpacing.md)
                .padding(.bottom, StazaSpacing.md)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(track == nil ? StazaColor.surface : style.night)
        .clipShape(shape)
        .overlay(shape.strokeBorder(StazaColor.border, lineWidth: 1))
        .contentShape(shape)
        .accessibilityElement(children: .combine)
        .task(id: Request(key: track?.key(style: style), mayMake: container.overlay.current == nil, answers: container.trails.answers)) {
            if let track { await load(track, style) }
        }
        // Pictures out of sight are kept by the store, which limits how many.
        .onDisappear { picture = nil }
    }

    private var shape: RoundedRectangle { RoundedRectangle(cornerRadius: StazaRadius.card, style: .continuous) }

    /// The room of the trail. The picture reaches out of it, under the texts. Larger text makes the card taller and moves
    /// nothing over the trail.
    private func trail(_ track: TrailTrack, _ style: LightStyle) -> some View {
        let framing = Self.framing, aspect = CGFloat(framing.aspect)
        return Color.clear
            .aspectRatio(aspect / framing.box.height, contentMode: .fit)
            .background {
                GeometryReader { proxy in
                    let size = CGSize(width: proxy.size.width, height: proxy.size.width / aspect)
                    ZStack {
                        TrailLine(track: track, style: style, framing: framing)
                        if let image = shown(track, style) {
                            Image(uiImage: image).resizable().transition(.opacity)
                        }
                    }
                    .overlay {
                        // Dark behind the texts, clear in the room of the trail.
                        LinearGradient(stops: [
                            .init(color: .black.opacity(0.6), location: 0), .init(color: .clear, location: framing.box.minY),
                            .init(color: .clear, location: framing.box.maxY - 0.04), .init(color: .black.opacity(0.72), location: framing.box.maxY + 0.12),
                            .init(color: .black.opacity(0.8), location: 1),
                        ], startPoint: .top, endPoint: .bottom)
                    }
                    // Runs out into the card where large text makes it longer than the picture.
                    .mask(LinearGradient(stops: [.init(color: .clear, location: 0), .init(color: .black, location: 0.1),
                                                 .init(color: .black, location: 0.9), .init(color: .clear, location: 1)],
                                         startPoint: .top, endPoint: .bottom))
                    .frame(width: size.width, height: size.height)
                    .offset(y: -size.height * framing.box.minY)
                }
            }
            .accessibilityHidden(true)
    }

    private func shown(_ track: TrailTrack, _ style: LightStyle) -> UIImage? {
        let key = track.key(style: style)
        return picture?.key == key ? picture?.image : container.trails.shownPicture(of: track, style: style)
    }

    private func load(_ track: TrailTrack, _ style: LightStyle) async {
        let trails = container.trails, key = track.key(style: style)
        guard shown(track, style) == nil else { return }
        var image = await trails.picture(of: track, style: style, mayMake: false)
        if image == nil, container.overlay.current == nil {
            try? await Task.sleep(for: Self.patience)
            guard !Task.isCancelled else { return }
            image = await trails.picture(of: track, style: style)
        }
        guard let image, !Task.isCancelled else { return }
        withAnimation(reduceMotion ? nil : .easeOut(duration: 0.6)) { picture = Picture(key: key, image: image) }
    }

    private var date: some View {
        HStack(spacing: StazaSpacing.sm) {
            if container.newActivities.isUnopened(activity) { unopenedDot }
            if let date = activity.startedDate {
                Text(verbatim: ActivityStyle.overlineDate(date, locale: locale))
                    .font(StazaFont.overline)
                    .foregroundStyle(StazaColor.textPrimary.opacity(0.85))
            }
        }
    }

    private var texts: some View {
        HStack(alignment: .lastTextBaseline, spacing: StazaSpacing.sm) {
            VStack(alignment: .leading, spacing: StazaSpacing.xxs) {
                Text(verbatim: activity.title)
                    .font(StazaFont.headline)
                    .foregroundStyle(StazaColor.textPrimary)
                    .lineLimit(2)
                ActivityDistanceLine(meters: activity.distanceMeters, seconds: activity.durationSeconds)
            }
            Spacer(minLength: 0)
            Image(systemName: "play.fill")
                .font(.footnote.weight(.semibold))
                .foregroundStyle(StazaColor.textPrimary.opacity(0.7))
                .accessibilityHidden(true)
        }
    }

    private var unopenedDot: some View {
        Circle()
            .fill(StazaColor.accent)
            .frame(width: StazaSpacing.sm, height: StazaSpacing.sm)
            .accessibilityElement()
            .accessibilityLabel(Text("activities.unopened"))
    }
}

/// The trail as a glowing line, seen like its picture.
struct TrailLine: View {
    let track: TrailTrack
    let style: LightStyle
    let framing: TrailFraming
    var width: CGFloat = 2

    var body: some View {
        let lines = track.points(in: framing)
        GlowLine(colors: GlowColors(style), width: width, isAsynchronous: true) { size in
            var path = Path()
            for line in lines { path.addLines(line.map { CGPoint(x: $0.x * size.width, y: $0.y * size.height) }) }
            return path
        }
    }
}
