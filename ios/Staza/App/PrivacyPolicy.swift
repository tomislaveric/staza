import Foundation

/// The app's own policy on the website, written in German and English.
enum PrivacyPolicy {
    static func url(for locale: Locale) -> URL {
        locale.language.languageCode == .german
            ? URL(string: "https://staza.world/de/app-datenschutz/")!
            : URL(string: "https://staza.world/app-privacy/")!
    }
}
