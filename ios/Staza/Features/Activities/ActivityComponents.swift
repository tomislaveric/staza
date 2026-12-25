import SwiftUI

/// Presentation helpers for activities.
enum ActivityStyle {
    static func duration(seconds: Double, locale: Locale) -> String {
        let units: Set<Duration.UnitsFormatStyle.Unit> = seconds >= 3600 ? [.hours, .minutes] : [.minutes]
        return Duration.seconds(seconds).formatted(.units(allowed: units, width: .narrow).locale(locale))
    }

    /// Date label such as "Sat, Sep 26, 2026" / "Sa. 26. Sept. 2026".
    static func overlineDate(_ date: Date, locale: Locale) -> String {
        let locale = StazaFormat.dateLocale(locale)
        var style = Date.FormatStyle(locale: locale).weekday(.abbreviated).day().month(.abbreviated).year()
        style.locale = locale
        return date.formatted(style)
    }
}

/// Big condensed distance with optional duration.
struct ActivityDistanceLine: View {
    @Environment(\.locale) private var locale
    let meters: Double?
    let seconds: Double?

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: StazaSpacing.sm) {
            if let meters {
                Text(verbatim: StazaFormat.distance(meters: meters, locale: locale))
                    .font(StazaFont.metricLarge)
                    .foregroundStyle(StazaColor.textPrimary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
            }
            if let seconds, seconds > 0 {
                Text(verbatim: ActivityStyle.duration(seconds: seconds, locale: locale))
                    .font(StazaFont.metric)
                    .foregroundStyle(StazaColor.textMuted)
                    .lineLimit(1)
            }
        }
    }
}
