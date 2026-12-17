import Foundation

/// Before and after of one import, from the activity's frozen `replay.outcome` (the server's own
/// `previousTotalXp`, XP total and level thresholds), so no extra request or client-side level
/// formula is needed.
struct ImportPayoff: Equatable, Sendable {
    let xpEarned: Double
    let previousLevel: Int
    let previousFraction: Double
    let level: Int
    let fraction: Double
    /// XP still needed for `level + 1` after the import.
    let remainingXp: Double

    var leveledUp: Bool { level > previousLevel }

    init(xpEarned: Double, previousLevel: Int, previousFraction: Double, level: Int, fraction: Double, remainingXp: Double) {
        self.xpEarned = xpEarned
        self.previousLevel = previousLevel
        self.previousFraction = previousFraction
        self.level = level
        self.fraction = fraction
        self.remainingXp = remainingXp
    }

    /// Nil when the outcome has no level thresholds (an old or malformed snapshot).
    init?(outcome: ReplayOutcome) {
        let levels = outcome.progression.levels
        guard !levels.isEmpty, outcome.xp.total.isFinite else { return nil }
        let earned = max(0, outcome.xp.total)
        let before = ReplayHUD.levelState(outcome, gainedXp: 0)
        let after = ReplayHUD.levelState(outcome, gainedXp: earned)
        let next = levels.first { $0.level == after.level + 1 }?.totalXpRequired
        self.init(
            xpEarned: earned,
            previousLevel: before.level,
            previousFraction: before.progressToNextLevel,
            level: after.level,
            fraction: after.progressToNextLevel,
            remainingXp: next.map { max(0, $0 - after.totalXp) } ?? 0
        )
    }

    var startFrame: ImportPayoffFrame {
        ImportPayoffFrame(level: previousLevel, fraction: previousFraction, xp: 0, leveledUp: false, isComplete: false)
    }

    var endFrame: ImportPayoffFrame {
        ImportPayoffFrame(level: level, fraction: fraction, xp: xpEarned, leveledUp: leveledUp, isComplete: true)
    }
}

/// What the payoff card shows at one moment of the sequence.
struct ImportPayoffFrame: Equatable, Sendable {
    var level: Int
    /// Marker position on the trail to the next level, 0...1.
    var fraction: Double
    /// Earned XP counted so far.
    var xp: Double
    var leveledUp: Bool
    var isComplete: Bool
}

struct ImportPayoffStep: Equatable, Sendable {
    enum Motion: Equatable, Sendable {
        /// Applied without animation (first frame, the marker's jump back to the trail start).
        case none
        /// Marker travel and XP count.
        case travel
        /// The level number rolling over.
        case levelUp
    }

    /// Wait before this step is applied.
    let delay: Duration
    let frame: ImportPayoffFrame
    let motion: Motion
    var haptic = false
}

/// The once-per-import payoff sequence after an import: the trail marker moves forward by the
/// XP earned, the level counts up, and a haptic plays on level-up. About 1.1 s without a level-up
/// and 1.9 s with one.
enum ImportPayoffSequence {
    static let travelDuration = 0.7

    @MainActor
    static func steps(for payoff: ImportPayoff, importID: String, reduceMotion: Bool, ledger: ImportPayoffLedger) -> [ImportPayoffStep] {
        guard ledger.claim(importID) else {
            // Re-shown, re-rendered or reloaded: the payoff already happened.
            return [ImportPayoffStep(delay: .zero, frame: payoff.endFrame, motion: .none)]
        }
        guard !reduceMotion else {
            // Reduce Motion: the end state at once. The haptic isn't motion, so a level-up keeps it.
            return [ImportPayoffStep(delay: .zero, frame: payoff.endFrame, motion: .none, haptic: payoff.leveledUp)]
        }
        return animated(payoff)
    }

    static func animated(_ payoff: ImportPayoff) -> [ImportPayoffStep] {
        let start = payoff.startFrame
        let end = payoff.endFrame
        let travel = Duration.seconds(travelDuration)
        var steps = [ImportPayoffStep(delay: .zero, frame: start, motion: .none)]
        guard payoff.leveledUp else {
            steps.append(ImportPayoffStep(delay: .milliseconds(350), frame: end, motion: .travel))
            return steps
        }
        // To the end of the current level's trail, then roll the level over and continue from the
        // start of the next one. Several levels at once roll over in one step.
        var toTrailEnd = start
        toTrailEnd.fraction = 1
        toTrailEnd.xp = payoff.xpEarned
        steps.append(ImportPayoffStep(delay: .milliseconds(350), frame: toTrailEnd, motion: .travel))
        var reset = toTrailEnd
        reset.fraction = 0
        steps.append(ImportPayoffStep(delay: travel, frame: reset, motion: .none))
        var levelUp = reset
        levelUp.level = payoff.level
        levelUp.leveledUp = true
        steps.append(ImportPayoffStep(delay: .zero, frame: levelUp, motion: .levelUp, haptic: true))
        steps.append(ImportPayoffStep(delay: .milliseconds(150), frame: end, motion: .travel))
        return steps
    }
}

/// Activity ids whose payoff has played this session, so it runs once per import and not again
/// when the result view re-renders, is shown again or reloads after a data revision.
@MainActor
final class ImportPayoffLedger {
    private var played: Set<String> = []

    func hasPlayed(_ importID: String) -> Bool { played.contains(importID) }

    /// True the first time for an id, false afterwards.
    func claim(_ importID: String) -> Bool { played.insert(importID).inserted }
}
