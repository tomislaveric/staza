# Simpler replay result, and the collectible list under the map

Written against: bd0558b ("Replay: fold stops into a short beat, move live numbers into a map HUD")
on `replay-camera-pacing`. Check `git status` first.

## Evidence chain

- Surface: Activity Detail → Replay (`/activities/:id`), web. Test activity:
  `b6ee61e8-2487-4c5d-b7ff-bde97f8da55e` ("Mit der Zweierreihe auf Kaffee und Kuchen", 137 km,
  2 collectibles: Col du Pfaffenschlick and Col du Pigeonnier; 11 Flowlines; 2 breaks).
- What the page shows today, top to bottom: title, then the replay map (HUD while playing; result
  card over the map when it ends), then nothing (this ride has no quests, so `ActivityOutcome`
  renders nothing).
- Problems found:
  1. **The result card is too loud.** It reuses `ActivityProgress` (`public/components/activity-progress.js`)
     unchanged: "+1,075" at 80 px (`.activity-progress-earned`, 64 px and 40 px in the breakpoints),
     an "XP EARNED" overline, level row with numbers, a progress bar, two captions and a facts line.
     Over the map, with a dark dimming layer, it hides the finished route, which is the ride's
     own reward picture.
  2. **The collectibles live in a floating panel behind a button.** "COLLECTIBLES" (top right of the
     map) opens `mountReplayPanel` (`replay-tab.js`): two collectible rows, then all 11 Flowlines
     with four stats each. The Flowlines dominate, and the panel covers the HUD and the map.
  3. **The rows say almost nothing.** Collectibles show a dot, a name and a state ("UNVISITED" /
     "COMPLETED", World vocabulary). No category, elevation, description or XP, although the replay
     payload has them.
  4. **Panel and result card compete for the same space** at the end; that is why the panel no
     longer opens by itself (bd0558b).

## Starting point (already built)

- `public/components/replay-tab.js`
  - `ReplayTab({ endCard })`: map, HUD (`.replay-hud`), timeline (`[data-replay-timeline]`),
    result overlay (`[data-replay-end]`, wraps `ActivityProgress` markup), the floating panel
    (`[data-replay-panel]`) and its reopen button (`[data-replay-panel-reopen]`).
  - `mountReplayTab`: `showResult()` (end state, also when jumping to the end), `setReplaying`,
    `mountTimeline`, `setPanelOpen`, `panelFitPadding`, `mountReplayPanel` (rows update live via
    `rowStateAt` / `flowlineStateAt`). The XP counter, level bar, skill-point and quest chips are
    animated inside the result card markup (`levelElements`, `setLevelFor`, `setXpTarget`).
  - Player API from `mountReplayMap` (`activity-replay-map.js`): `play`, `pause`, `restart`,
    `seek(progress)`, `progressAt(timestampMs)`, `stops`, `fitRoute`.
- `public/components/activity-detail-page.js`: in the replay layout the top `ActivityProgress` card is
  not rendered; it goes into `ReplayTab({ endCard })`. The Video tab and legacy activities keep it at
  the top. `ActivityOutcome` (quests) renders after the tab content.
- `public/replay-moment.js` `collectibleMoments(activityResult, { locale })`: per event the name,
  category, elevation, Wikidata description (`momentDescription`), XP, repeat and timestamp.
  Reuse it for the list rows.
- Category icons: `/assets/collectible-<category>.svg` (gold = collected) and `-muted` (teal);
  `momentIconUrl(category, collected)` in `replay-moment-overlay.js`.

## Design decision

Go with "list under the map", not "list inside the result overlay". The map stays a stage; the
result becomes a slim bar; the details live in the page, where there is room and nothing is covered.

1. **Result: a slim bar docked at the bottom of the map**, not a centred card with a dark scrim.
   The finished route stays visible above it.
   - One line of hierarchy: **"+1,075 XP"** at about 28–32 px (not 80), then "Level 1 → 5" with a
     thin bar, then the skill-point chip ("+4 Skill Points →") if any.
   - One quiet facts line: "2 collectibles · 11 Flowlines · 137 km".
   - Actions: replay (the existing play button) and "See what you collected ↓" (scrolls to the list).
     Close × stays.
   - Same bar on mobile, full width.
2. **"On this ride" section directly under the map**, replacing the floating panel and its button:
   - **Collectibles first**, one row each: category icon (gold), name, "Mountain pass · 432 m",
     the Wikidata description on one line if there is one, "+100 XP" right-aligned (revisits:
     muted, "Revisited", no XP). Tapping a row jumps the replay to just before that moment
     (`player.seek(player.progressAt(timestamp) - ~3 s of playback)`) and scrolls the map into view.
     While the replay plays, rows not yet reached are dimmed and light up when collected (reuse the
     `rowStateAt` timing).
   - **Flowlines second, compact**: name, length, time, average speed on one line; show the first 3
     and "Show all 11" to expand. Keep the live state dot.
   - Empty state for rides without either: one muted line, no section header noise.
3. **Sizes and tone across the replay**: HUD XP stays at 22 px; the result bar is the only place with
   a larger number (28–32 px). Replace "UNVISITED" / "COMPLETED" with replay words ("Collected",
   nothing before it is reached).

## Changes (proposed; adjust after reading the code)

1. `public/components/replay-tab.js`
   - New `ReplayResultBar` markup instead of wrapping `ActivityProgress` in `[data-replay-end]`.
     Move the result-specific bits it needs (XP total, level text and bar, skill-point chip, facts)
     out of `ActivityProgress` or rebuild them small; keep `levelStateAt` for the level maths.
   - Remove the floating panel, the reopen button, `setPanelOpen`, `panelFitPadding` and the
     `.maplibregl-ctrl-top-right` offset that made room for the button; `refitRoute` then uses the
     plain padding (plus the bar's height at the end, so the route isn't hidden under it).
   - New `RideCollectionSection` rendered after the replay section, with a live updater replacing
     `mountReplayPanel`. Row click → `player.seek(...)`.
   - Preserve: the live HUD, `showResult()` semantics (end reached by playing or by the timeline),
     skill-point and quest pulses (they can pulse in the bar now).
2. `public/components/activity-detail-page.js`: render the section between the replay and
   `ActivityOutcome`.
3. `public/styles/app-shell.css`: bar, section and rows; drop `.replay-end` scrim styles and the
   panel styles that become unused. Check the 720 px breakpoint.
4. Tests: replay-tab tests that cover the panel move to the section; add a test for the row
   timing and for the seek target of a row click.

## Scope

- Inherit: all collectible categories, revisits, Flowlines, rides with neither.
- Keep: the Video tab and legacy activities show `ActivityProgress` at the top as today (only the
  replay layout changes). If the 80 px number looks too big there too, reduce it in the same pass,
  but don't redesign that card.
- Exclude: breaks in the list (they stay on the map and the timeline), photos on the place card,
  quest results (`ActivityOutcome` stays as is), iOS.

## Validation

- Product: watch the test ride to the end. The route stays visible with the result bar under it,
  "+1,075 XP" reads at a glance without shouting, and the two cols are listed under the map with
  elevation and XP. Tapping "Col du Pigeonnier" jumps to its moment. Check at 375 px wide too.
- Technique used so far: a temporary hook in `mountReplayMap`
  (`globalThis.__replayDebug = { seek(u), pacing, map, moments, stops }`) to jump and screenshot;
  remove it afterwards. Note: since bd0558b the real timeline (End key, click) is enough for most
  checks.
- Repository: `npx vitest run` → all pass (847 at bd0558b).
- Known stale test: `e2e/mobile-ux.e2e.ts` ("Activity replay map") looks for a "Show activity
  report" button that no longer exists; update it to the new section while you are here.

## Stop conditions

- Stop and ask if removing the panel breaks something outside the replay. At bd0558b
  `shared/collection-panel.js` (`CollectionPanel`, `collectionStateLabel`) is used only by
  `replay-tab.js`, so it can go too; search again before deleting.
- Stop and ask before changing `ActivityProgress` in a way that alters the Video tab or legacy
  activities beyond a font-size reduction.
