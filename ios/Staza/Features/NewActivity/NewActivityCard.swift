import SwiftUI

/// Announces what arrived since the player last looked. The video never starts by itself.
struct NewActivityCard: View {
    @Environment(\.locale) private var locale
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(AppContainer.self) private var container
    /// Newest first, not empty.
    let activities: [ActivityHistoryItem]
    let onOpen: () -> Void
    let onSettle: () -> Void
    @GestureState private var drag: CGFloat = 0
    /// Where a swipe let go, so that the card leaves from there instead of jumping back first.
    @State private var swipedTo: CGFloat = 0

    /// How far sideways a swipe has to go to put the card away.
    private static let swipeDistance: CGFloat = 80

    var body: some View {
        StazaCard {
            // The button moves below the text when both no longer fit side by side.
            ViewThatFits(in: .horizontal) {
                HStack(spacing: StazaSpacing.md) {
                    line
                    summary.fixedSize()
                    Spacer(minLength: 0)
                    watch
                }
                VStack(alignment: .leading, spacing: StazaSpacing.sm) {
                    HStack(spacing: StazaSpacing.md) {
                        line
                        summary
                    }
                    watch
                }
            }
        }
        .contentShape(RoundedRectangle(cornerRadius: StazaRadius.card, style: .continuous))
        .onTapGesture(perform: onOpen)
        .offset(x: reduceMotion ? 0 : drag + swipedTo)
        // Before the button, so that a swipe which starts on it does not open the video.
        .highPriorityGesture(
            DragGesture(minimumDistance: StazaSpacing.md)
                .updating($drag) { value, drag, _ in drag = value.translation.width }
                .onEnded { value in
                    guard abs(value.translation.width) > Self.swipeDistance else { return }
                    swipedTo = value.translation.width
                    onSettle()
                }
        )
        .accessibilityElement(children: .combine)
        .accessibilityAction(named: Text("newActivity.dismiss"), onSettle)
        .accessibilityIdentifier("newActivityCard")
    }

    /// The trail of the newest one, in its style.
    @ViewBuilder
    private var line: some View {
        if let track = activities.first.flatMap({ container.trails.track($0.id) }) {
            TrailLine(track: track, style: container.lightStyles.style(of: track.id, saved: track.style), framing: .tile, width: 1.8)
                .frame(width: 52, height: 52)
        }
    }

    private var summary: some View {
        VStack(alignment: .leading, spacing: StazaSpacing.xs) {
            title
                .font(StazaFont.headline)
                .foregroundStyle(StazaColor.textPrimary)
            if activities.count == 1, let meters = activities.first?.distanceMeters {
                Text(verbatim: StazaFormat.distance(meters: meters, locale: locale))
                    .font(StazaFont.metric)
                    .foregroundStyle(StazaColor.textMuted)
            }
        }
    }

    private var title: Text {
        activities.count == 1 ? Text("newActivity.title") : Text("newActivity.several \(activities.count)")
    }

    private var watch: some View {
        Button("newActivity.watch", action: onOpen)
            .buttonStyle(StazaButtonStyle(kind: .primary))
    }
}
