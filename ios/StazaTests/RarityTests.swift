import XCTest
@testable import Staza

final class RarityTests: XCTestCase {
    func testEachRarityHasADistinctPipCount() {
        XCTAssertEqual(StazaRarity.allCases.map(\.pips), [1, 2, 3, 4])
        XCTAssertEqual(StazaRarity.maxPips, 4)
    }

    func testXPTiers() {
        XCTAssertEqual(StazaRarity(xp: 0), .common)
        XCTAssertEqual(StazaRarity(xp: 99), .common)
        XCTAssertEqual(StazaRarity(xp: 100), .rare)
        XCTAssertEqual(StazaRarity(xp: 250), .epic)
        XCTAssertEqual(StazaRarity(xp: 500), .legendary)
    }
}
