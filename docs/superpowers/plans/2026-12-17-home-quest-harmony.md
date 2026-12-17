# Home Quest Harmony Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Quests look the same on Home and in the Quests list and Progress, with Home's Up next as a larger version of the same card.

**Architecture:** This is a SwiftUI-only change. One shared overline helper builds "Chain · Step n/m" for both Home and the list rows. `TaskRow` gains an overline slot and a trailing XP slot and loses the XP and Step pills. The Home card and exploration row are restyled in place.

**Tech Stack:** SwiftUI, XCTest.

**Spec:** `docs/superpowers/specs/2026-12-17-home-quest-harmony-design.md`

## Global Constraints

- Yellow (`StazaColor.accent`) is used only for XP, rewards, the SP chip, and quest overlines/stripes.
- XP is always `home.quest.reward %@` text in a condensed metric font, never a chip.
- The UI is iOS only. No string changes beyond reusing `quests.pill.step`.

## Review Focus

1. **Completed quest rows:** the overline and XP must dim with the row, so a finished quest doesn't look active. Check this on Progress's "Finished" group.
2. **Large accessibility text sizes:** the trailing XP must not squeeze the title to nothing. Give it `.fixedSize()` and let the title wrap (it already allows 3 lines at accessibility sizes).
3. **Exploration with reward 0:** no "+0 XP". → Task 1 test on the helper.
4. **Long German chain titles in the overline:** one line, truncated tail.
5. **VoiceOver:** each row stays one combined element, and it reads the overline.

---

### Task 1: Shared overline and XP helpers, plus the Home Up next restyle

**Files:**
- Modify: `ios/Staza/Features/More/QuestCards.swift` (`QuestPills`), `ios/Staza/Features/Home/HomeComponents.swift`
- Test: `ios/StazaTests/QuestListModelTests.swift`

**Interfaces:**
- Produces: `QuestPills.showsReward(_ xp: Double) -> Bool` (true when `xp > 0`).
- Produces: `struct QuestOverline: View { let quest: AuthoredQuest }`, which renders `Text(verbatim: chainTitle) + " · " + Text("quests.pill.step \(step) \(totalSteps)")` in `StazaFont.overline`, accent (`textMuted` when completed), with `lineLimit(1)`.

- [ ] **Step 1:** Add the test `testRewardHiddenWhenZero`: `XCTAssertFalse(QuestPills.showsReward(0))` and `XCTAssertTrue(QuestPills.showsReward(100))`.
- [ ] **Step 2:** Run `xcodebuild test … -only-testing:StazaTests/QuestListModelTests`. Expected: compile FAIL.
- [ ] **Step 3:** Add `showsReward` and `QuestOverline`. In `UpNextSection`, the quest card uses `QuestOverline`, and `featured` drops the `.overlay(shape.strokeBorder…)`. `explorationRow` swaps `IconBadge` for a 3 pt `markerRing` capsule stripe, gives the overline a `markerRing` tint, and shows the XP only `if QuestPills.showsReward(exploration.rewardXp)`. The featured exploration and plan cards (no quest) pass `xp: nil` when the reward is 0.
- [ ] **Step 4:** Run the same test. Expected: PASS.
- [ ] **Step 5:** Commit "iOS Home: Up next quest card without border, exploration row with stripe".

### Task 2: List rows with overline and trailing XP, plus muted links

**Files:**
- Modify: `ios/Staza/Features/More/QuestCards.swift` (`TaskRow`, `QuestTaskRow`), `ios/Staza/Features/Home/HomeComponents.swift` (Skill Atlas spend link)

**Interfaces:**
- Consumes: `QuestOverline` from Task 1.
- Produces: `TaskRow` gets `var overline: AnyView? = nil` and `var xp: Double? = nil`. With `xp`, the trailing edge shows `home.quest.reward` text in `StazaFont.metric`, accent, `.fixedSize()`, top-aligned, before the chevron.

- [ ] **Step 1:** In `QuestTaskRow`, pass `overline: AnyView(QuestOverline(quest: quest))` and `xp: quest.xp`, and remove the Step and XP chips.
- [ ] **Step 2:** Change the Skill Atlas "spend" link's `foregroundStyle` from `StazaColor.accent` to `StazaColor.textMuted`.
- [ ] **Step 3:** Run the full suite: `xcodebuild test -project Staza.xcodeproj -scheme Staza -destination 'id=<simulator>'`. Expected: TEST SUCCEEDED.
- [ ] **Step 4:** Build and launch against the local server. Screenshot Home (Up next and the exploration row), the Quests list, and the Progress Finished group (completed rows dimmed). Check German.
- [ ] **Step 5:** Commit "iOS quests: one row style with chain overline and trailing XP".

### Task 3: Home order and the slim level strip

**Files:**
- Modify: `ios/Staza/Features/Home/HomeView.swift` (`loaded`), `ios/Staza/Features/Home/HomeComponents.swift` (new `LevelStrip`)

**Interfaces:**
- Produces: `struct LevelStrip: View { let progress: PlayerProgress }`. The first row is "Level N" (`home.level %@`, headline) on the left and `home.xp` (`metric`) on the right. Below it is `TrailProgress`, and then `home.remaining` (caption, muted). It's one accessibility element.

- [ ] **Step 1:** Add `LevelStrip`. Home uses it instead of `LevelHeroCard`. Progress is unchanged.
- [ ] **Step 2:** Reorder `loaded`: strip, then Up next or onboarding, then Skill highlights, then Recent activity, then Achievements.
- [ ] **Step 3:** Run the full suite. Expected: TEST SUCCEEDED. Then screenshot the first Home screen in EN and DE.
- [ ] **Step 4:** Commit "iOS Home: slim level strip and new section order".
