# Quests: best attempt instead of "fell short"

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
