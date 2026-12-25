import SwiftUI

/// What the player has done, as light: the newest trails, the total distance, and small who it is.
struct ProfileHeader: View {
    @Environment(\.locale) private var locale
    @Environment(AppContainer.self) private var container
    @ScaledMetric(relativeTo: .largeTitle) private var distanceSize: CGFloat = 60
    let profile: PlayerProfile
    let email: String?
    let onAddActivity: () -> Void

    var body: some View {
        VStack(spacing: StazaSpacing.md) {
            if profile.activityCount == 0 {
                empty
            } else {
                TrailWall(tracks: container.trails.tracks, expected: profile.activityCount)
                numbers
            }
            VStack(spacing: StazaSpacing.xxs) {
                Text(verbatim: profile.displayName)
                    .font(StazaFont.subheadline.weight(.semibold))
                    .foregroundStyle(StazaColor.textPrimary)
                if let email, email != profile.displayName {
                    Text(verbatim: email)
                        .font(StazaFont.footnote)
                        .foregroundStyle(StazaColor.textMuted)
                }
            }
            .lineLimit(1)
            .truncationMode(.middle)
            .accessibilityElement(children: .combine)
        }
        .frame(maxWidth: .infinity)
        .multilineTextAlignment(.center)
    }

    private var numbers: some View {
        VStack(spacing: 0) {
            Text(verbatim: StazaFormat.distance(meters: profile.distanceMeters, locale: locale))
                .font(.system(size: distanceSize, weight: .semibold).width(.condensed).monospacedDigit())
                .foregroundStyle(StazaColor.textPrimary)
                .lineLimit(1)
                .minimumScaleFactor(0.4)
            // One below the other when large text needs the room.
            ViewThatFits(in: .horizontal) {
                HStack(spacing: StazaSpacing.sm) {
                    activities
                    Text(verbatim: "·").accessibilityHidden(true)
                    places
                }
                VStack(spacing: StazaSpacing.xxs) {
                    activities
                    places
                }
            }
            .font(StazaFont.subheadline)
            .foregroundStyle(StazaColor.textMuted)
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("profileNumbers")
    }

    private var activities: Text { Text("profile.count.activities \(profile.activityCount)") }
    private var places: Text { Text("profile.count.places \(profile.collectedCount)") }

    /// Still dark.
    private var empty: some View {
        Button(action: onAddActivity) {
            Text("profile.empty")
                .font(StazaFont.headline)
                .foregroundStyle(StazaColor.accent)
                .padding(StazaSpacing.lg)
                .frame(maxWidth: .infinity, minHeight: 180)
                .background(Color.black, in: RoundedRectangle(cornerRadius: StazaRadius.card, style: .continuous))
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("profileEmpty")
    }
}

/// The newest trails, each small and equally large, whatever its length. Lines only, no city.
struct TrailWall: View {
    @Environment(AppContainer.self) private var container
    /// Newest first; nil while they load.
    let tracks: [TrailTrack]?
    /// Keeps the room meanwhile, so that nothing jumps.
    let expected: Int

    static let maximum = 24

    /// Few trails are larger, many are smaller; a full wall has four rows.
    static func columns(_ count: Int) -> Int {
        switch count {
        case ...3: 3
        case ...8: 4
        case ...15: 5
        default: 6
        }
    }

    var body: some View {
        // Activities without a track to show need no room.
        if tracks?.isEmpty != true { wall }
    }

    private var wall: some View {
        let shown = Array((tracks ?? []).prefix(Self.maximum)), count = tracks == nil ? min(max(expected, 1), Self.maximum) : shown.count
        let columns = Self.columns(count), rows = (count + columns - 1) / columns
        return Color.clear
            .aspectRatio(CGFloat(columns) / CGFloat(rows), contentMode: .fit)
            .overlay {
                GeometryReader { proxy in
                    let side = proxy.size.width / CGFloat(columns)
                    // Centred rows, so that a last one with few trails does not look torn off.
                    VStack(spacing: 0) {
                        ForEach(0..<rows, id: \.self) { row in
                            HStack(spacing: 0) {
                                ForEach(shown[min(row * columns, shown.count)..<min((row + 1) * columns, shown.count)]) { track in
                                    TrailLine(track: track, style: container.lightStyles.style(of: track.id, saved: track.style), framing: .tile, width: columns > 4 ? 1.6 : 2)
                                        .frame(width: side, height: side)
                                }
                            }
                            .frame(maxWidth: .infinity)
                        }
                    }
                }
            }
        .accessibilityHidden(true)
    }
}

/// Quiet icon of a row.
struct ProfileIcon: View {
    let systemImage: String
    var tint: Color = StazaColor.textMuted

    var body: some View {
        Image(systemName: systemImage)
            .font(.body)
            .foregroundStyle(tint)
            .frame(width: 28)
            .accessibilityHidden(true)
    }
}

/// List row with a leading icon.
struct ProfileRow: View {
    let title: LocalizedStringKey
    let systemImage: String
    var tint: Color = StazaColor.textMuted
    var titleColor: Color = StazaColor.textPrimary

    var body: some View {
        HStack(spacing: StazaSpacing.md) {
            ProfileIcon(systemImage: systemImage, tint: tint)
            Text(title).font(StazaFont.body).foregroundStyle(titleColor)
        }
        .padding(.vertical, StazaSpacing.xs)
    }
}
