import Foundation

/// Locale-aware formatting. All functions take a `Locale` so views can pass
/// `@Environment(\.locale)` and tests can pin a locale.
enum StazaFormat {
    static func number(_ value: Double, locale: Locale, fractionDigits: Int = 0) -> String {
        value.formatted(.number.precision(.fractionLength(fractionDigits...fractionDigits)).locale(locale))
    }

    static func date(_ date: Date, locale: Locale, timeZone: TimeZone = .current) -> String {
        let locale = dateLocale(locale)
        var style = Date.FormatStyle(date: .abbreviated, time: .omitted, locale: locale, timeZone: timeZone)
        style.locale = locale
        return date.formatted(style)
    }

    /// The locale date labels are written in: the language alone (`en` / `de`). With the region
    /// kept, English on a German-region device renders hybrids such as "Sun 6. Dec 2026".
    static func dateLocale(_ locale: Locale) -> Locale {
        guard let language = locale.language.languageCode?.identifier else { return locale }
        return Locale(identifier: language)
    }

    /// Distance in meters rendered with the locale's measurement system
    /// (km/m or mi/ft).
    static func distance(meters: Double, locale: Locale) -> String {
        let measurement = Measurement(value: meters, unit: UnitLength.meters)
        return measurement.formatted(
            .measurement(width: .abbreviated, usage: .road, numberFormatStyle: .number.precision(.fractionLength(0...1)))
                .locale(locale)
        )
    }

    /// "64.2 km" (one decimal below 100 km, none above).
    static func kilometres(_ meters: Double, locale: Locale) -> String {
        let km = meters / 1000
        return "\(number(km, locale: locale, fractionDigits: km < 100 ? 1 : 0)) km"
    }
}
