import XCTest
@testable import Staza

@MainActor
final class ImportPayoffTests: XCTestCase {
    private let levels: [ReplayOutcome.Level] = [
        .init(level: 1, totalXpRequired: 0), .init(level: 2, totalXpRequired: 100),
        .init(level: 3, totalXpRequired: 300), .init(level: 4, totalXpRequired: 600)
    ]

    /// 50 XP before; `earned` more.
    private func outcome(earned: Double, levels: [ReplayOutcome.Level]? = nil) -> ReplayOutcome {
        ReplayOutcome(xp: .init(total: earned), progression: .init(previousLevel: 1, previousTotalXp: 50, levelsGained: 0, levels: levels ?? self.levels))
    }

    private func payoff(earned: Double) throws -> ImportPayoff {
        try XCTUnwrap(ImportPayoff(outcome: outcome(earned: earned)))
    }

    func testBeforeAndAfterComeFromTheOutcome() throws {
        let payoff = try payoff(earned: 300)
        XCTAssertEqual(payoff.previousLevel, 1)
        XCTAssertEqual(payoff.previousFraction, 0.5, accuracy: 0.0001)
        XCTAssertEqual(payoff.level, 3)
        XCTAssertEqual(payoff.fraction, 50.0 / 300, accuracy: 0.0001)
        XCTAssertEqual(payoff.xpEarned, 300)
        XCTAssertEqual(payoff.remainingXp, 250)
        XCTAssertTrue(payoff.leveledUp)
    }

    func testNoLevelThresholdsMeansNoPayoff() {
        XCTAssertNil(ImportPayoff(outcome: outcome(earned: 20, levels: [])))
    }

    func testPlaysOncePerImport() throws {
        let payoff = try payoff(earned: 20)
        let ledger = ImportPayoffLedger()
        let first = ImportPayoffSequence.steps(for: payoff, importID: "a1", reduceMotion: false, ledger: ledger)
        XCTAssertGreaterThan(first.count, 1)
        XCTAssertEqual(first.first?.frame, payoff.startFrame)
        XCTAssertEqual(first.last?.frame, payoff.endFrame)

        // Re-shown or re-rendered: straight to the end state.
        let again = ImportPayoffSequence.steps(for: payoff, importID: "a1", reduceMotion: false, ledger: ledger)
        XCTAssertEqual(again, [ImportPayoffStep(delay: .zero, frame: payoff.endFrame, motion: .none)])

        // Another import plays again.
        XCTAssertGreaterThan(ImportPayoffSequence.steps(for: payoff, importID: "a2", reduceMotion: false, ledger: ledger).count, 1)
    }

    func testReduceMotionShowsTheEndStateAtOnce() throws {
        let payoff = try payoff(earned: 20)
        let steps = ImportPayoffSequence.steps(for: payoff, importID: "a1", reduceMotion: true, ledger: ImportPayoffLedger())
        XCTAssertEqual(steps, [ImportPayoffStep(delay: .zero, frame: payoff.endFrame, motion: .none)])
    }

    func testReduceMotionKeepsTheLevelUpHapticOnce() throws {
        let payoff = try payoff(earned: 300)
        let ledger = ImportPayoffLedger()
        let steps = ImportPayoffSequence.steps(for: payoff, importID: "a1", reduceMotion: true, ledger: ledger)
        XCTAssertEqual(steps.count, 1)
        XCTAssertTrue(steps[0].haptic)
        XCTAssertFalse(ImportPayoffSequence.steps(for: payoff, importID: "a1", reduceMotion: true, ledger: ledger)[0].haptic)
    }

    func testLevelUpRollsOverWithOneHaptic() throws {
        let payoff = try payoff(earned: 300)
        let steps = ImportPayoffSequence.steps(for: payoff, importID: "a1", reduceMotion: false, ledger: ImportPayoffLedger())
        XCTAssertEqual(steps.filter(\.haptic).count, 1)
        let levelUp = try XCTUnwrap(steps.first(where: \.haptic))
        XCTAssertEqual(levelUp.motion, .levelUp)
        XCTAssertEqual(levelUp.frame.level, 3)
        XCTAssertTrue(levelUp.frame.leveledUp)
        // The marker reaches the end of the old level's trail before the level changes.
        XCTAssertTrue(steps.contains { $0.frame.fraction == 1 && $0.frame.level == 1 })
        XCTAssertEqual(steps.last?.frame, payoff.endFrame)
        // Short: well under 2.5 s plus the travel of the last step.
        let total = steps.reduce(Duration.zero) { $0 + $1.delay } + .seconds(ImportPayoffSequence.travelDuration)
        XCTAssertLessThanOrEqual(total, .milliseconds(2500))
    }

    func testNoLevelUpNoHaptic() throws {
        let payoff = try payoff(earned: 20)
        let steps = ImportPayoffSequence.steps(for: payoff, importID: "a1", reduceMotion: false, ledger: ImportPayoffLedger())
        XCTAssertFalse(payoff.leveledUp)
        XCTAssertTrue(steps.allSatisfy { !$0.haptic && !$0.frame.leveledUp })
        XCTAssertTrue(steps.allSatisfy { $0.frame.level == 1 })
    }
}
