import XCTest
@testable import Staza

final class PrivacyTests: XCTestCase {
    func testPolicyFollowsTheLanguageNotTheRegion() {
        for german in ["de", "de_DE", "de_CH", "de_US"] {
            XCTAssertEqual(PrivacyPolicy.url(for: Locale(identifier: german)).absoluteString, "https://staza.world/de/app-datenschutz/", german)
        }
        for other in ["en", "en_DE", "fr_FR"] {
            XCTAssertEqual(PrivacyPolicy.url(for: Locale(identifier: other)).absoluteString, "https://staza.world/app-privacy/", other)
        }
    }

    func testManifestIsInTheAppAndDeclaresNoTracking() throws {
        let url = try XCTUnwrap(Bundle.main.url(forResource: "PrivacyInfo", withExtension: "xcprivacy"))
        let manifest = try XCTUnwrap(PropertyListSerialization.propertyList(from: Data(contentsOf: url), format: nil) as? [String: Any])
        XCTAssertEqual(manifest["NSPrivacyTracking"] as? Bool, false)
        XCTAssertEqual((manifest["NSPrivacyTrackingDomains"] as? [String])?.isEmpty, true)
        let collected = try XCTUnwrap(manifest["NSPrivacyCollectedDataTypes"] as? [[String: Any]])
        XCTAssertFalse(collected.isEmpty)
        XCTAssertTrue(collected.allSatisfy { $0["NSPrivacyCollectedDataTypeTracking"] as? Bool == false })
    }
}
