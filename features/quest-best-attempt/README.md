# quest-best-attempt

Quests: best attempt instead of "fell short".

**Status:** implemented. Moved from `docs/superpowers/` on 2026-12-18; history: 1fde884, 330b949 (design and plan); implemented on `main` in 93b799b, d5adf2e, f6dbbf2.

## Why

Every activity of a quest's sport is checked against each active quest of that sport. When it
doesn't complete the quest, the app shows a red ✗ "Fell short" chip plus the missed goals in red
(Home quest card, Quests list, Progress). Most of these "failures" are ordinary training that was
never meant as an attempt. A recovery run "fails" a 21 km quest. The German "Knapp verfehlt"
("narrowly missed") is wrong for big gaps. The quest should show how close the player has come,
and that should only ever go up.

## Goals

- A missed quest shows the player's **best attempt so far**, in a neutral style: "Best 38/50 km".
- A weaker later activity never replaces a better earlier one.
- No red, no ✗, no "fell short" anywhere a quest is shown.

## Non-goals

- Cumulative progress across activities (quests stay single-activity).
- Changing which activities count, quest content, titles, XP or chains.
- Web and Android (neither shows quest failures today).

## Anti-goals

- Making a player look closer than they are (no mixing results from different activities).

## Approaches considered

1. **Server keeps the best attempt (chosen).** On a miss, replace the stored attempt only if the
   new one is strictly closer. The app shows it as "Best …". No schema change.
2. App-only restyle of the latest miss ("Last try 5/21 km"). Cheaper, but a weaker activity
   overwrites a stronger one, which works against the goal.
3. Best value for each goal separately, across activities. Dropped: quests with two goals must
   be met in one activity, so combining results overstates progress.

## Design

**Server** (`src/persistence/authoredQuestRepository.ts`, `src/authoredQuests/evaluator.ts`)
- Closeness of an attempt = the average over its criteria of `min(current / required, 1)`.
  A sport criterion counts as 1 (only same-sport activities are evaluated anyway).
- On a miss: if no attempt is stored, or the new closeness is strictly greater than the stored
  one, store the new criteria and activity id. Otherwise keep the stored result. Either way,
  `attempt_count` still increments (kept for data, not shown).
- Existing rows hold the latest miss; they become the starting "best". No migration.
- Completing the quest still deletes the attempt row (unchanged).
- API: the quest field `lastFailure` is renamed `bestAttempt` with the same shape
  (`attemptCount`, `criteria`, plus `achievedAt` replacing `failedAt`, meaning when the stored
  best happened). *My call:* older app builds just stop showing the red chip, which is the intent.

**iOS** (`QuestCards.swift`, `HomeComponents.swift`, `QuestModels.swift`)
- Remove the "Fell short" chip and the red criterion chips.
- For each unmet criterion of the best attempt, show one neutral chip: "Best 38/50 km"
  (`quests.pill.best`, de: "Bestwert"). Met criteria aren't shown.
- Chip tint: neutral (default chip), no icon. *My call:* neutral over accent, so XP and NEW stay
  the emphasised chips.
- Remove the `quests.pill.fellShort` string.

**Left to the builder:** test fixtures, naming inside the code, exact chip ordering (best chips
come before difficulty, where the failure chips are today).

## Implementation plan

**Goal:** When an activity misses a quest, the quest shows the player's best attempt so far, as neutral "Best 38/50 km" chips, instead of a red "Fell short".

**Architecture:** On a miss, the server stores the attempt only when it's strictly closer than the stored one. Closeness is the average of each criterion's capped progress. The quest API renames `lastFailure` to `bestAttempt`. iOS drops the red failure chips and renders one neutral chip per unmet criterion of the best attempt.

**Tech Stack:** TypeScript + Postgres + vitest (server), SwiftUI + XCTest (iOS).

### Global Constraints

- Closeness = average over criteria of `min(current / required, 1)`. A criterion with `required <= 0` counts as 1.
- Replace the stored attempt only when the new closeness is **strictly** greater. `attempt_count` increments on every miss.
- No schema migration. Existing `authored_quest_attempts` rows are the starting best.
- API field: `bestAttempt: { attemptCount, achievedAt, criteria? }` replaces `lastFailure: { attemptCount, failedAt, criteria? }`.
- iOS chip copy: en "Best %@", de "Bestwert %@", where %@ is "38/50 km" from `QuestPills.criterion`. Neutral default chip tint, no icon. Only unmet criteria.
- No red, no ✗, and no `quests.pill.fellShort` string left in the app.
- Out of scope: web, Android, the replay/import quest outcomes (`result: "failed"` in outcomes stays).

### Review Focus

1. **A criterion with required 0** (category quests where `minCategoryCollectibles` is absent default to 0): closeness must not be NaN or Infinity. → Task 1 test `attemptCloseness treats a zero requirement as met`.
2. **An equally close later attempt:** it must keep the earlier best, so the stored activity doesn't jump around. → Task 2 repository test.
3. **An old row with `result` NULL:** it counts as closeness 0, so the next miss replaces it. → Task 1 test `attemptCloseness of no criteria is 0`. The repository treats a missing `criteria` as `[]`.
4. **A quest completed after a stored best:** it shows `completed` with no `bestAttempt` (the row is deleted as today). → Task 2 repository test, last assertion.
5. **A wrong-sport activity:** it never touches the best. The existing test "ignores an activity of the wrong sport" already covers this and must still pass.

---

#### Task 1: Server: closeness, best-attempt storage, API rename

**Files:**
- Modify: `src/authoredQuests/evaluator.ts`
- Modify: `src/persistence/authoredQuestRepository.ts`
- Test: `src/authoredQuests/evaluator.test.ts`, `src/persistence/authoredQuestRepository.test.ts`

**Interfaces:**
- Produces: `export const attemptCloseness = (criteria: readonly QuestCriterionResult[]): number` in `evaluator.ts`. An empty list returns 0.
- Produces: `export interface AuthoredQuestBestAttemptView { attemptCount: number; achievedAt: string; criteria?: QuestCriterionResult[] }`, replacing `AuthoredQuestFailureView`.
- Produces: on `AuthoredQuestView`, `bestAttempt?: AuthoredQuestBestAttemptView` replaces `lastFailure`. The 3rd parameter of `buildAuthoredQuestViews` becomes `bestAttemptsByQuestId: ReadonlyMap<string, AuthoredQuestBestAttemptView>`.

- **Step 1: Write the failing evaluator tests** in `evaluator.test.ts` (`describe("authored quest evaluation")`)

```ts
it("attemptCloseness averages capped progress", () => {
  expect(attemptCloseness([
    { label: "Distance", current: 25, required: 50, met: false, unit: "km" },
    { label: "Collectibles", current: 6, required: 3, met: true }
  ])).toBe(0.75);
});
it("attemptCloseness treats a zero requirement as met", () => {
  expect(attemptCloseness([{ label: "x", current: 0, required: 0, met: true }])).toBe(1);
});
it("attemptCloseness of no criteria is 0", () => {
  expect(attemptCloseness([])).toBe(0);
});
```

Also update the existing test "activates quests when available, with the last failure…". Rename it to "…with the best attempt…", use `{ attemptCount: 2, achievedAt: "2026-01-02T00:00:00.000Z" }`, and expect `bestAttempt: attempt`.

- **Step 2: Run** `npx vitest run src/authoredQuests/evaluator.test.ts`. Expected: FAIL, because `attemptCloseness` is not exported.

- **Step 3: Implement** `attemptCloseness` and the type/field rename in `evaluator.ts`. Update the doc comment on the type to say "the closest miss so far".

- **Step 4: Run** `npx vitest run src/authoredQuests/evaluator.test.ts`. Expected: PASS.

- **Step 5: Write the failing repository test** in `authoredQuestRepository.test.ts`. Replace the `lastFailure` assertions in "records a failure, keeps the quest active…" with `bestAttempt`. Add:

```ts
it("keeps the closest miss as the best attempt", async () => {
  await unlock("endurance-i", "2026-05-01T00:00:00Z"); // distance-quests:1 needs 30 km
  const distanceOf = async () => (await quest("distance-quests:1")).bestAttempt!.criteria!.find((c) => c.label === "Distance")!.current;
  await activities!.persistCompletedActivity(playerId, ride("k".repeat(48), 20_000), result("k".repeat(48)));
  expect(await distanceOf()).toBe(20);
  await activities!.persistCompletedActivity(playerId, ride("l".repeat(48), 10_000), result("l".repeat(48)));
  expect(await distanceOf()).toBe(20);
  expect((await quest("distance-quests:1")).bestAttempt!.attemptCount).toBe(2);
  await activities!.persistCompletedActivity(playerId, ride("m".repeat(48), 20_000), result("m".repeat(48)));
  expect((await pool!.query("SELECT activity_id FROM authored_quest_attempts WHERE quest_id = 'distance-quests:1'")).rows[0].activity_id).toBe("k".repeat(48));
  await activities!.persistCompletedActivity(playerId, ride("n".repeat(48), 25_000), result("n".repeat(48)));
  expect(await distanceOf()).toBe(25);
  await activities!.persistCompletedActivity(playerId, ride("o".repeat(48), 31_000), result("o".repeat(48)));
  expect(await quest("distance-quests:1")).toMatchObject({ state: "completed" });
  expect((await quest("distance-quests:1")).bestAttempt).toBeUndefined();
});
```

- **Step 6: Run** `TEST_DATABASE_URL=<local test db> npx vitest run src/persistence/authoredQuestRepository.test.ts`. Expected: FAIL, because the second (10 km) ride overwrites the distance with 10. Without `TEST_DATABASE_URL` the suite is skipped, so find the local test DB in `docker-compose.yml` / README.

- **Step 7: Implement in `resolveAuthoredQuestAttemptsWithClient`.** On a miss, read the stored row (`SELECT result FROM authored_quest_attempts WHERE player_id = $1 AND quest_id = $2 FOR UPDATE`). Compute `better = attemptCloseness(criteria) > attemptCloseness(stored?.result?.criteria ?? [])`, where no row means better. Upsert with `attempt_count + 1` always. Only when `better`, overwrite `result`, `activity_id` and `failed_at`: pass `better` as a parameter and use `CASE WHEN $5 THEN EXCLUDED.x ELSE authored_quest_attempts.x END`. The column `failed_at` keeps its name and now means "when the best was achieved". In `list()`, map rows to `bestAttempt` with `achievedAt: row.failed_at.toISOString()`.

- **Step 8: Run** `npm test` (with `TEST_DATABASE_URL` set) and `npm run build`. Expected: all tests PASS, and tsc has no errors (`grep -rn lastFailure src` returns nothing).

- **Step 9: Commit**

```bash
git add src/authoredQuests src/persistence/authoredQuestRepository.ts src/persistence/authoredQuestRepository.test.ts
git commit -m "Quests: keep the closest miss as bestAttempt"
```

#### Task 2: iOS: neutral "Best" chips

**Files:**
- Modify: `ios/Staza/Features/More/QuestModels.swift`, `ios/Staza/Features/More/QuestCards.swift`, `ios/Staza/Features/Home/HomeComponents.swift`, `ios/Staza/Features/Home/LoadingPlaceholders.swift`, `ios/Staza/Resources/Localizable.xcstrings`
- Test: `ios/StazaTests/QuestListModelTests.swift`, `ios/StazaTests/HomeModelTests.swift`, `ios/StazaTests/ProgressDashboardModelTests.swift`

**Interfaces:**
- Consumes: API field `bestAttempt` from Task 1 (`attemptCount`, `criteria`; `achievedAt` is not decoded).
- Produces: `AuthoredQuest.bestAttempt: BestAttempt?` with `struct BestAttempt { attemptCount: Int; criteria: [Criterion]? }`. `Criterion` keeps its current shape and moves under `BestAttempt`. `QuestPills.criterion(_:locale:)` keeps its signature with the new type.

- **Step 1: Write the failing test.** In `QuestListModelTests.testDecodesCompactCardFields`, change the JSON key to `"bestAttempt"` and read `quest?.bestAttempt?.criteria?.first`. Keep the `"12.5/30 km"` assertion. Rename `lastFailure` to `bestAttempt` in the fixtures in `HomeModelTests` (line 21) and `ProgressDashboardModelTests` (line 32).

- **Step 2: Run** `cd ios && xcodebuild test -project Staza.xcodeproj -scheme Staza -destination 'platform=iOS Simulator,name=<available iPhone>' -only-testing:StazaTests/QuestListModelTests`. Expected: FAIL to compile (`bestAttempt` unknown).

- **Step 3: Implement.** Rename the model (`Failure` → `BestAttempt`, `lastFailure` → `bestAttempt`). In `QuestTaskRow` and in Home's `questCard`, replace the failure block with one `StazaChip("quests.pill.best \(QuestPills.criterion(criterion, locale: locale))")` per unmet criterion. Use the default tint, no `systemImage`, in the same position as before. `QuestTaskRow` keeps its `state == .active` guard. In `Localizable.xcstrings`, add `quests.pill.best %@` (en "Best %@", de "Bestwert %@") and delete `quests.pill.fellShort`. Fix the placeholder in `LoadingPlaceholders.swift`.

- **Step 4: Run** the full suite with the same xcodebuild command, without `-only-testing`. Expected: `** TEST SUCCEEDED **`. Also check that `grep -rn "fellShort\|lastFailure" ios` returns nothing.

- **Step 5: Look at it.** Build and launch on the simulator with a quest that has a best attempt (dev data, or a local server after Task 1). Check that the Home card and the Quests list show "Best x/y km" in neutral, with no red chip. Check German too.

- **Step 6: Commit**

```bash
git add ios/Staza ios/StazaTests
git commit -m "iOS quests: neutral best-attempt chips instead of fell short"
```
