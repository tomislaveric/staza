import SwiftUI
import UIKit
import XCTest
@testable import Staza

final class LookTests: XCTestCase {
    func testTextIsReadableOnEverySurface() {
        let texts = [("primary", StazaColor.textPrimary), ("muted", StazaColor.textMuted), ("subtle", StazaColor.textSubtle),
                     ("accent", StazaColor.accent), ("danger", StazaColor.danger), ("success", StazaColor.success)]
        let surfaces = [("canvas", StazaColor.canvas), ("surface", StazaColor.surface), ("raised", StazaColor.surfaceRaised)]
        for text in texts {
            for surface in surfaces {
                XCTAssertGreaterThanOrEqual(contrast(text.1, surface.1), 4.5, "\(text.0) on \(surface.0)")
            }
        }
        for gold in [StazaColor.accent, StazaColor.accentPressed] {
            XCTAssertGreaterThanOrEqual(contrast(StazaColor.onAccent, gold), 4.5)
        }
    }

    func testAccentAssetIsTheGold() throws {
        let asset = try XCTUnwrap(UIColor(named: "AccentColor"))
        XCTAssertEqual(contrast(Color(asset), StazaColor.accent), 1, accuracy: 0.02)
    }

    func testBrandPicturesAndFilmShipWithTheApp() {
        for name in ["StazaLogo", "StazaMark", "SignIn"] { XCTAssertNotNil(UIImage(named: name), name) }
        XCTAssertNotNil(Bundle.main.url(forResource: "SignIn", withExtension: "mp4"))
    }

    @MainActor
    func testFilmRunsOnceAndEndsWithThePicture() async throws {
        let film = AuthFilm()
        film.play()
        XCTAssertFalse(film.isFinished)
        for _ in 0..<80 where !film.isFinished { try await Task.sleep(for: .milliseconds(100)) }
        XCTAssertTrue(film.isFinished)
        film.play()
        XCTAssertTrue(film.isFinished)
        XCTAssertEqual(film.player.rate, 0)
    }

    @MainActor
    func testWallOfTrailsHasAtMostFourRows() {
        XCTAssertEqual([1, 3, 4, 8, 9, 15, 16, TrailWall.maximum].map(TrailWall.columns), [3, 3, 4, 4, 5, 5, 6, 6])
        for count in 1...TrailWall.maximum { XCTAssertLessThanOrEqual((count - 1) / TrailWall.columns(count) + 1, 4) }
    }

    private func contrast(_ one: Color, _ other: Color) -> Double {
        let values = [luminance(one), luminance(other)].sorted()
        return (values[1] + 0.05) / (values[0] + 0.05)
    }

    private func luminance(_ color: Color) -> Double {
        var red: CGFloat = 0, green: CGFloat = 0, blue: CGFloat = 0
        UIColor(color).getRed(&red, green: &green, blue: &blue, alpha: nil)
        let linear = [red, green, blue].map { $0 <= 0.04045 ? $0 / 12.92 : pow(($0 + 0.055) / 1.055, 2.4) }
        return 0.2126 * linear[0] + 0.7152 * linear[1] + 0.0722 * linear[2]
    }
}
