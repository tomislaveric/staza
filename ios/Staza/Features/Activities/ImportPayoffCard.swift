import SwiftUI

/// The payoff at the top of a fresh import's result: level, XP earned and the trail to the next
/// level, played once as `ImportPayoffSequence` describes.
struct ImportPayoffCard: View {
    let payoff: ImportPayoff
    /// The imported activity's id; the sequence plays once per id.
    let importID: String
    @Environment(AppContainer.self) private var container
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.locale) private var locale
    @State private var frame: ImportPayoffFrame?
    @State private var levelUps = 0

    /// Before `.task` runs: the start frame if the sequence is about to play, else the end state,
    /// so neither case flashes the other.
    private var shown: ImportPayoffFrame {
        frame ?? (reduceMotion || container.importPayoffs.hasPlayed(importID) ? payoff.endFrame : payoff.startFrame)
    }

    var body: some View {
        let shown = shown
        StazaCard {
            VStack(alignment: .leading, spacing: StazaSpacing.md) {
                ViewThatFits(in: .horizontal) {
                    HStack(alignment: .bottom, spacing: StazaSpacing.md) {
                        levelColumn(shown)
                        Spacer(minLength: StazaSpacing.sm)
                        xpColumn(shown, alignment: .trailing)
                            .padding(.bottom, StazaSpacing.sm)
                    }
                    VStack(alignment: .leading, spacing: StazaSpacing.xs) {
                        levelColumn(shown)
                        xpColumn(shown, alignment: .leading)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                TrailProgress(value: shown.fraction, background: StazaColor.surface)
                footer(shown)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilitySummary)
        .accessibilityIdentifier("importPayoff")
        .sensoryFeedback(.levelChange, trigger: levelUps)
        .task(id: importID) { await play() }
    }

    private func levelColumn(_ shown: ImportPayoffFrame) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            OverlineText("home.levelLabel")
            HeroNumber(text: StazaFormat.number(Double(shown.level), locale: locale))
                .contentTransition(.numericText(value: Double(shown.level)))
                .fixedSize()
        }
    }

    private func xpColumn(_ shown: ImportPayoffFrame, alignment: HorizontalAlignment) -> some View {
        VStack(alignment: alignment, spacing: StazaSpacing.xxs) {
            OverlineText("home.recent.xpEarned")
            XPValue(xp: shown.xp, font: StazaFont.metricLarge)
                .contentTransition(.numericText(value: shown.xp))
        }
    }

    /// Chip and remaining XP in one row; stacked when they don't fit (large text sizes).
    private func footer(_ shown: ImportPayoffFrame) -> some View {
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .firstTextBaseline, spacing: StazaSpacing.sm) {
                levelUpChip(shown)
                Spacer(minLength: 0)
                remaining(shown).multilineTextAlignment(.trailing).lineLimit(1)
            }
            VStack(alignment: .leading, spacing: StazaSpacing.xs) {
                levelUpChip(shown)
                remaining(shown).fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    // Laid out from the start on a level-up, so the card doesn't grow when it appears.
    @ViewBuilder
    private func levelUpChip(_ shown: ImportPayoffFrame) -> some View {
        if payoff.leveledUp {
            StazaChip(levelUpText, systemImage: "arrow.up", tint: StazaColor.accent)
                .fixedSize()
                .scaleEffect(shown.leveledUp ? 1 : 0.6)
                .opacity(shown.leveledUp ? 1 : 0)
        }
    }

    private func remaining(_ shown: ImportPayoffFrame) -> some View {
        Text(remainingText)
            .font(StazaFont.caption)
            .foregroundStyle(StazaColor.textMuted)
            .opacity(shown.isComplete ? 1 : 0)
    }

    private var levelUpText: LocalizedStringKey {
        "replay.levelUp \(StazaFormat.number(Double(payoff.previousLevel), locale: locale)) \(StazaFormat.number(Double(payoff.level), locale: locale))"
    }

    private var remainingText: LocalizedStringKey {
        "home.remaining \(StazaFormat.number(payoff.remainingXp, locale: locale)) \(StazaFormat.number(Double(payoff.level + 1), locale: locale))"
    }

    /// VoiceOver hears the result, not the animation.
    private var accessibilitySummary: Text {
        var summary = Text("home.level \(StazaFormat.number(Double(payoff.level), locale: locale))")
            + Text(verbatim: ", ") + Text("activities.row.xp \(StazaFormat.number(payoff.xpEarned, locale: locale))")
        if payoff.leveledUp { summary = summary + Text(verbatim: ", ") + Text(levelUpText) }
        return summary + Text(verbatim: ", ") + Text(remainingText)
    }

    private func play() async {
        let firstShowing = !container.importPayoffs.hasPlayed(importID)
        let steps = ImportPayoffSequence.steps(for: payoff, importID: importID, reduceMotion: reduceMotion, ledger: container.importPayoffs)
        for step in steps {
            if step.delay > .zero {
                do { try await Task.sleep(for: step.delay) } catch {
                    // Left mid-sequence: settle on the end state.
                    frame = payoff.endFrame
                    return
                }
            }
            apply(step)
        }
        if firstShowing {
            // TODO(E6): play the highlight clip here once it's ready.
        }
    }

    private func apply(_ step: ImportPayoffStep) {
        switch step.motion {
        case .none:
            var transaction = Transaction()
            transaction.disablesAnimations = true
            withTransaction(transaction) { frame = step.frame }
        case .travel:
            withAnimation(.spring(duration: ImportPayoffSequence.travelDuration, bounce: 0.15)) { frame = step.frame }
        case .levelUp:
            withAnimation(.snappy(duration: 0.35)) { frame = step.frame }
        }
        if step.haptic { levelUps += 1 }
    }
}
