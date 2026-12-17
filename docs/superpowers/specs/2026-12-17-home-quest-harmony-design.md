# Home and quest style harmony (iOS)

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
