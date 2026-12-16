# Make the collectible moment visible in the activity replay

Written against: d15deaaf5fde30ec85f4a02aef63e601031ea692, plus the **uncommitted** replay camera and
pacing work described under "Starting point" (check `git status` first; commit it before branching
if it is still uncommitted).

## Evidence chain

- Surface: Activity Detail → Replay (`/activities/:id`), web. Test activity:
  `b6ee61e8-2487-4c5d-b7ff-bde97f8da55e` ("Mit der Zweierreihe auf Kaffee und Kuchen", 107 km,
  2 collectibles: Col du Pfaffenschlick and Col du Pigeonnier, both mountain passes on the route;
  11 Flowlines).
- Problem: the replay camera now flies to the rider, follows, and slows down and zooms in at each
  collectible (zoom ~14.3, pitch ~55°). But at that exact moment nothing on the map marks it. The
  collectible is a small dark category icon (`collectible-mountain-pass-muted.svg`) hidden under
  the rider's yellow position dot. The only readable text is the basemap's own pass label. The
  "+100 XP" reward chip appears in the XP card above the map, disconnected from the place.
- Why it matters: collecting places worth visiting is Staza's core. The replay should make each
  collection the high point of the replay, on the map, at the place.

## Starting point (already built, uncommitted)

- `public/replay-camera.js` (new, tested in `public/replay-camera.test.js`):
  - `replayPacing(...)` maps playback progress to activity time, with Gaussian "hold" bumps around
    focus moments. `pacing.focusAt(timestampMs)` returns 0 far from any moment and 1 right at one:
    use it to drive the moment's animation intensity.
  - `followCamera`, `mixCamera`, `introOutroBlend`: the follow camera.
- `public/components/activity-replay-map.js`:
  - `replayFocusMoments(activity, activityResult)`: holds per moment (collectible 4 s, revisit 2 s,
    Flowline 1.5 s, start 1.5 s, finish 1 s, in wall-clock seconds).
  - `mountReplayMap`: `render(progress, { camera })` sets sources each frame;
    `moveCamera` places the camera (rider in the lower third via `padding.top`, `LEAD_ROOM = 0.3`).
- `public/replay.js`: `REPLAY_PLAYBACK_RATE = 0.2` (slowed 10× on request; a long ride plays in
  ~3 min). `markerState(sourceId, events, ts)` → `available | collecting | collected`, with
  `FEEDBACK_DURATION_MS = 1_500` of **activity** time for `collecting`. Note: at the slowed rate
  1.5 s of activity time is a tiny fraction of a wall-clock second, so `collecting` is effectively
  invisible today. Base the moment on `pacing.focusAt` or on wall-clock time instead.
- `public/components/replay-tab.js`: XP card, reward chips (`replayRewardItems`,
  `replayRewardStateAt`, `REWARD_WINDOW_MS`), level bar. Driven by `onProgress(timestamp, progress)`.

## Data available per collectible event

- `activityResult.events[]` (`GameEvent`, `src/domain.ts`): `sourceId`, `collectible.name`,
  `collectible.type`, `value` (XP), `latitude`, `longitude`, `activityTimestamp`, `repeat`.
- `activityResult.collectibles[]` (`Collectible`): `primaryCategory` (castle, mountain_pass, peak,
  viewpoint, place, waterfall), `elevationMeters`, `description`, `wikidataQid`,
  `wikipediaReference`.
- Category icons: `COLLECTIBLE_CATEGORY_ICONS` in
  `public/components/shared/map/staza-collectible-layers.js` (`/assets/collectible-*.svg`, each
  with a `-muted` variant).
- Wikidata cache: `data/osm-wikidata-cache/<QID>.json` (labels and descriptions in en and de;
  `config.wikidataCacheDir`). Not served to the client today.

## Design decision

At each collectible the map itself carries the moment, in three beats tied to `focusAt`:

1. **Anticipation** (focus rising, before `activityTimestamp`): the upcoming collectible's icon
   scales up and gets a pulsing teal ring, so the eye finds it before the rider arrives.
2. **Collect** (at `activityTimestamp`): ring turns gold and bursts outward once; the icon swaps to
   the full-colour variant at medallion size; a label with name and elevation appears beside it
   (e.g. "Col du Pigeonnier · 432 m"); "+100 XP" rises from the spot. Revisits (`repeat: true`)
   get the same beat, muted, with "Revisited" instead of XP.
3. **Settle** (focus falling): medallion shrinks to the normal collected marker; label fades.

Render the rider dot **below** the active collectible during its moment so it can't cover it.
Keep everything presentation-only: no domain or World state changes (same rule as
`activityCollectibleSources`).

## Changes (proposed; adjust after reading the code)

1. `public/components/activity-replay-map.js`
   - Add an "active moment" source/layer set: ring (circle layer, animated radius/opacity), icon at
     medallion size, and a symbol label. Drive it from `pacing.focusAt(timestamp)` and whether
     `timestamp >= event.activityTimestamp`.
   - Layer order during the moment: route → position → active-moment layers.
   - Verify: at the Pfaffenschlick moment the icon and label are clearly visible and not covered.
2. `public/components/replay-tab.js` (or a small new module)
   - "+XP" float: an HTML element positioned with `map.project([lng, lat])` each frame, rising and
     fading; optionally flies into the XP counter.
   - Preserve: the existing reward chip and XP counter behaviour.
3. Optional, separate step: a place card with a photo and one-line description from Wikidata
   (needs a small server endpoint or adding the description to the replay payload).

## Scope

- Inherit: every collectible category and revisits; Flowlines keep their current behaviour.
- Exclude: Flowline sweep animation, 3D terrain, near-miss markers (separate items).

## Validation

- Product: watch the test activity replay. Each col is easy to spot before the rider arrives, the
  collection is unmistakable, and the "+100 XP" appears at the place.
- Technique used during the camera work: a temporary hook in `mountReplayMap`
  (`globalThis.__replayDebug = { seek(u), pacing, map }`) to jump to
  `pacing.progressAt(event.activityTimestamp)` and screenshot. Let camera smoothing settle
  (~150 frames) before judging. Remove the hook afterwards.
- Repository: `npx vitest run public/` → pass. Unit-test the moment's state function
  (anticipation / collect / settle from `focusAt` and timestamps) without MapLibre.
- Known unrelated failure: `public/components/shared/map/staza-map-palette.test.js` fails because
  `node_modules` has the wrong esbuild binary (also breaks `tsx`); `npm rebuild esbuild` should fix it.

## Stop conditions

- Stop if MapLibre's per-frame `setData` on the moment layers drops frames noticeably; switch to
  HTML markers for the moment instead.
- Stop and ask before adding a server endpoint for Wikidata cards.
