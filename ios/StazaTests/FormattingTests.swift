import XCTest
@testable import Staza

final class FormattingTests: XCTestCase {
    func testNumberUsesLocaleSeparators() {
        XCTAssertEqual(StazaFormat.number(12345.5, locale: Locale(identifier: "en_US"), fractionDigits: 1), "12,345.5")
        XCTAssertEqual(StazaFormat.number(12345.5, locale: Locale(identifier: "de_DE"), fractionDigits: 1), "12.345,5")
    }

    func testDistanceUsesLocaleUnits() {
        XCTAssertTrue(StazaFormat.distance(meters: 5000, locale: Locale(identifier: "de_DE")).contains("km"))
        XCTAssertTrue(StazaFormat.distance(meters: 5000, locale: Locale(identifier: "en_US")).contains("mi"))
    }

    func testDateLabelsFollowTheLanguageNotARegionFromAnotherLanguage() {
        let date = ISO8601DateFormatter().date(from: "2026-12-06T10:00:00Z")!
        let englishInGermany = ActivityStyle.overlineDate(date, locale: Locale(identifier: "en_DE"))
        XCTAssertEqual(englishInGermany, ActivityStyle.overlineDate(date, locale: Locale(identifier: "en")))
        XCTAssertFalse(englishInGermany.contains("6."), englishInGermany)
        XCTAssertTrue(ActivityStyle.overlineDate(date, locale: Locale(identifier: "de_DE")).contains("Dez"))
    }

    func testKilometresHaveOneDecimalBelowAHundred() {
        XCTAssertEqual(StazaFormat.kilometres(64_230, locale: Locale(identifier: "de_DE")), "64,2 km")
        XCTAssertEqual(StazaFormat.kilometres(137_331, locale: Locale(identifier: "en_US")), "137 km")
    }
}
