# home-quest-harmony

Home and quest style harmony (iOS).

**Status:** implemented. Moved from `docs/superpowers/` on 2026-12-18; history: f2064e1, f72383c (design and plan); implemented on `main` in b00d20f, eb42aed, cc9fbfb.

## Why

Home and the Quests list show the same quests in different styles. XP appears three ways (big
condensed text, small condensed text, a yellow pill). Step appears as an overline on Home but as a
pill in the list. The Up next card has both a stripe and a gold border. The exploration row uses an
icon tile. Yellow is spread over links, XP and chips, so it stops meaning "reward".

## Goals

- One quest anatomy everywhere: stripe, overline "Chain · Step n/m", title, goal, chips
  (difficulty, best attempt, completed), XP as yellow condensed text on the right.
- Home's Up next stays a larger hero variant of that anatomy (chosen option A).
- Yellow is reserved for XP, rewards and the SP chip.

## Non-goals

- Web and Android. The level header, Recent activity, Skill Atlas cards and Achievements tiles
  stay as they are.

## Approaches

- **A: Hero on Home, compact in lists (chosen).** One clear "do this next" moment on Home.
- B: The same compact row everywhere. Most uniform, but Home loses its single next step and grows
  with every active quest.

## Design

- **Up next quest card** (`UpNextSection.featured`): drop the gold border stroke. Keep the raised
  background, the 4 pt stripe, the overline, the title, the goal, the chips, the XP
  (`metricMedium`) and the chevron.
- **Exploration row under it** (`UpNextSection.explorationRow`): replace the icon tile with a 3 pt
  `markerRing` stripe. Overline "Exploration" in `markerRing`, then the title. Show XP (`metric`,
  accent) only when `rewardXp > 0`. Keep the chevron.
- **Quest rows in the Quests list and Progress** (`QuestTaskRow` / `TaskRow`): add an overline
  "Chain · Step n/m" above the title (`StazaFont.overline`, accent; muted when completed). Remove
  the Step and XP pills. Show XP on the trailing edge as condensed accent text (`StazaFont.metric`),
  dimmed with the row when completed. Chips left: Completed, Best …, difficulty.
- **Links:** "Spend n Skill Points ›" on Home becomes muted like "1 more active quest ›".

*My calls:* trailing XP is top-aligned with the overline rather than centred; the overline text
reuses the existing `quests.pill.step` string.

## Home order (agreed 2026-12-17)

Home answers "what do I do next?" and "what did my last ride give me?". New order:

1. **Level strip:** slim, about a third of today's hero height. "Level 6" and "128/600 XP" on one
   line, the trail below. Progress keeps the big `LevelHeroCard`.
2. **Up next** (onboarding card before the first activity).
3. **Skill Atlas highlights:** moved above Recent activity, because spending a Skill Point is the
   one action that can be finished in the app right now. They're already hidden when there's nothing
   to show.
4. **Recent activity.**
5. **Skills & Achievements.**

This reverses the 2026-12-16 design pass, which had moved Recent activity up. That's a deliberate
change.

## Implementation plan

**Goal:** Quests look the same on Home and in the Quests list and Progress, with Home's Up next as a larger version of the same card.

**Architecture:** This is a SwiftUI-only change. One shared overline helper builds "Chain · Step n/m" for both Home and the list rows. `TaskRow` gains an overline slot and a trailing XP slot and loses the XP and Step pills. The Home card and exploration row are restyled in place.

**Tech Stack:** SwiftUI, XCTest.

### Global Constraints

- Yellow (`StazaColor.accent`) is used only for XP, rewards, the SP chip, and quest overlines/stripes.
- XP is always `home.quest.reward %@` text in a condensed metric font, never a chip.
- The UI is iOS only. No string changes beyond reusing `quests.pill.step`.

### Review Focus

1. **Completed quest rows:** the overline and XP must dim with the row, so a finished quest doesn't look active. Check this on Progress's "Finished" group.
2. **Large accessibility text sizes:** the trailing XP must not squeeze the title to nothing. Give it `.fixedSize()` and let the title wrap (it already allows 3 lines at accessibility sizes).
3. **Exploration with reward 0:** no "+0 XP". → Task 1 test on the helper.
4. **Long German chain titles in the overline:** one line, truncated tail.
5. **VoiceOver:** each row stays one combined element, and it reads the overline.

---

#### Task 1: Shared overline and XP helpers, plus the Home Up next restyle

**Files:**
- Modify: `ios/Staza/Features/More/QuestCards.swift` (`QuestPills`), `ios/Staza/Features/Home/HomeComponents.swift`
- Test: `ios/StazaTests/QuestListModelTests.swift`

**Interfaces:**
- Produces: `QuestPills.showsReward(_ xp: Double) -> Bool` (true when `xp > 0`).
- Produces: `struct QuestOverline: View { let quest: AuthoredQuest }`, which renders `Text(verbatim: chainTitle) + " · " + Text("quests.pill.step \(step) \(totalSteps)")` in `StazaFont.overline`, accent (`textMuted` when completed), with `lineLimit(1)`.

- **Step 1:** Add the test `testRewardHiddenWhenZero`: `XCTAssertFalse(QuestPills.showsReward(0))` and `XCTAssertTrue(QuestPills.showsReward(100))`.
- **Step 2:** Run `xcodebuild test … -only-testing:StazaTests/QuestListModelTests`. Expected: compile FAIL.
- **Step 3:** Add `showsReward` and `QuestOverline`. In `UpNextSection`, the quest card uses `QuestOverline`, and `featured` drops the `.overlay(shape.strokeBorder…)`. `explorationRow` swaps `IconBadge` for a 3 pt `markerRing` capsule stripe, gives the overline a `markerRing` tint, and shows the XP only `if QuestPills.showsReward(exploration.rewardXp)`. The featured exploration and plan cards (no quest) pass `xp: nil` when the reward is 0.
- **Step 4:** Run the same test. Expected: PASS.
- **Step 5:** Commit "iOS Home: Up next quest card without border, exploration row with stripe".

#### Task 2: List rows with overline and trailing XP, plus muted links

**Files:**
- Modify: `ios/Staza/Features/More/QuestCards.swift` (`TaskRow`, `QuestTaskRow`), `ios/Staza/Features/Home/HomeComponents.swift` (Skill Atlas spend link)

**Interfaces:**
- Consumes: `QuestOverline` from Task 1.
- Produces: `TaskRow` gets `var overline: AnyView? = nil` and `var xp: Double? = nil`. With `xp`, the trailing edge shows `home.quest.reward` text in `StazaFont.metric`, accent, `.fixedSize()`, top-aligned, before the chevron.

- **Step 1:** In `QuestTaskRow`, pass `overline: AnyView(QuestOverline(quest: quest))` and `xp: quest.xp`, and remove the Step and XP chips.
- **Step 2:** Change the Skill Atlas "spend" link's `foregroundStyle` from `StazaColor.accent` to `StazaColor.textMuted`.
- **Step 3:** Run the full suite: `xcodebuild test -project Staza.xcodeproj -scheme Staza -destination 'id=<simulator>'`. Expected: TEST SUCCEEDED.
- **Step 4:** Build and launch against the local server. Screenshot Home (Up next and the exploration row), the Quests list, and the Progress Finished group (completed rows dimmed). Check German.
- **Step 5:** Commit "iOS quests: one row style with chain overline and trailing XP".

#### Task 3: Home order and the slim level strip

**Files:**
- Modify: `ios/Staza/Features/Home/HomeView.swift` (`loaded`), `ios/Staza/Features/Home/HomeComponents.swift` (new `LevelStrip`)

**Interfaces:**
- Produces: `struct LevelStrip: View { let progress: PlayerProgress }`. The first row is "Level N" (`home.level %@`, headline) on the left and `home.xp` (`metric`) on the right. Below it is `TrailProgress`, and then `home.remaining` (caption, muted). It's one accessibility element.

- **Step 1:** Add `LevelStrip`. Home uses it instead of `LevelHeroCard`. Progress is unchanged.
- **Step 2:** Reorder `loaded`: strip, then Up next or onboarding, then Skill highlights, then Recent activity, then Achievements.
- **Step 3:** Run the full suite. Expected: TEST SUCCEEDED. Then screenshot the first Home screen in EN and DE.
- **Step 4:** Commit "iOS Home: slim level strip and new section order".
