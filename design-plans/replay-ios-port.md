# Bring the web activity replay to iOS

Written against: `6bca953` ("make the activity replay nice") on `main`. Check `git status` and
`git log --oneline -8` first: the web replay may have moved on.

## Context

The web replay (Activity Detail → Replay) was reworked in December 2026, from a fixed overview at
constant speed into a guided replay. It has a follow camera, pacing that lingers on what matters,
moments on the map for collectibles, stops and Flowline runs, a live HUD, a timeline with markers,
a slim result bar and an "On this ride" list. The iOS replay still has the old model. Goal: **the
same experience on iOS**, ported from the web logic rather than reinvented, so both feel the same
and tune the same.

Test activity (web and iOS): `b6ee61e8-2487-4c5d-b7ff-bde97f8da55e` ("Mit der Zweierreihe auf
Kaffee und Kuchen", 137 km, 2 collectibles: Col du Pfaffenschlick and Col du Pigeonnier; 11
Flowlines, several back to back; 2 breaks). It was imported before altitude was stored, so it
has no elevation; re-import a GPX/FIT to see elevation.

## Web replay commits, in order

| Commit | What it added |
|---|---|
| `be1a259` | Follow camera (fly in from overview, tilted, rider in lower third, fly out) and event-based pacing: Gaussian hold bumps over activity time; plays ~3 min for a long ride. Moving the map yourself stops following until the next replay. |
| `e57d8d0` | Collectible moment on the map: anticipation (teal medallion, pulsing ring) → collect (gold, burst ring, label "Col du Pigeonnier · 432 m", "+100 XP" rises) → settle. Timed in wall-clock seconds. |
| `8823c9f` | Place card line: Wikidata description under the moment label (server: `src/wikidataPlaceCard.ts` adds `wikidataDescriptions` to collectibles in the replay payload). |
| `bd0558b` | Stops folded into a short beat (0.5 / 1.4 / 2.2 s) with a cup or pause marker and a clock ring; camera ignores stop jitter. Live HUD on the map (XP + level bar, distance, time of day). Timeline with markers that seeks on click, drag or arrow keys. |
| `5d77d8b` | Design plan `design-plans/replay-result-and-collectibles.md` (result bar + "On this ride"). |
| `fc2b4ab` | Built that plan: slim result bar docked at the bottom of the map, "On this ride" section under the map (collectible rows jump the replay to the moment; Flowlines compact with "Show all"). Removed the floating panel. |
| `62c858a` | Flowline runs ("action mode"), the rider and trail made smooth (see below), altitude per track point, previous best per Flowline from the server. |
| `6bca953` | Flowline tuning: the run moves at a fixed on-screen speed, playback eases back up after the finish, the Flowline HUD sits beside the XP HUD and shows only from the start line. |

Older background: `e78891e` / `bb80447` (first replay), `bad21db` (near-miss targets).

## What the web replay does now (the target)

1. **Pacing** (`public/replay-camera.js` `replayPacing`). Playback progress maps to activity time
   through a weight curve. Pieces:
   - Base length `replayDurationSeconds(duration)` = `clamp(duration / 120, 12, 30)` replay units,
     played at `REPLAY_PLAYBACK_RATE = 0.2` units per wall second, so a long ride is about 150 s
     (`public/replay.js`).
   - **Focus bumps** (Gaussian, sigma = 1.2 % of the ride) add hold time at moments:
     collectible 4 s, revisit 2 s, Flowline finish 1 s, start 1.5 s, finish 1 s
     (`HOLD_SECONDS`, `public/components/activity-replay-map.js`). `focusAt(t)` (0..1) also drives
     camera zoom (+1) and pitch (+20°).
   - **Stop folds**: each detected stop takes a fixed time instead of its real share.
   - **Stretches** (Flowline runs): a window gets at least `playSeconds`, an optional `holdSeconds`
     on top (the sharp "GO" brake), and an optional `easeOutMs` after it where the playback rate
     climbs back smoothly (no jump).
   - `maxSeconds` = 240 s caps the total; holds and stretches shrink proportionally to fit.
   - Implementation: weights integrated on a 4000-step grid; `timestampAt(u)`, `progressAt(t)`,
     `activityMsPerSecondAt(u)`.
2. **Follow camera** (`followCamera`, `mixCamera`, `introOutroBlend` in `replay-camera.js`, driven
   by `moveCamera` in `activity-replay-map.js`):
   - Centre = route averaged over a short window; heading over a longer window, limited to riding
     time between stops.
   - Zoom so the map moves about `pxPerSecond` = 110 px per wall second, clamped 10…15.5.
   - Pitch 35°, lead room 30 % (rider in the lower third). Zoom and bearing smoothed with a 0.35 s
     time constant.
   - Overview → follow blend over the first ~2 s, back to the overview over the last 2 s.
   - Speed estimate capped at the base rate inside stops; the camera stops following once the user
     drags, zooms or rotates the map, until the next replay.
3. **Collectible moment** (`public/replay-moment.js` + `components/replay-moment-overlay.js`):
   - Phases: anticipation 3 s, collect 1.8 s, settle 1.2 s, all in **wall-clock seconds** from
     the collect moment (`secondsFrom(t) = (progress − progressAt(t)) · duration / RATE`).
   - `momentVisuals` returns presence, iconScale, ring scale and opacity, label, description, XP
     opacity and rise per frame.
   - Revisits are muted ("Revisited", no XP). The label goes right, left or below, wherever it fits.
4. **Stops** (`public/replay-stops.js`, `components/replay-stop-overlay.js`):
   - Detection: rider within 40 m for at least 2 min; kinds short (< 5 min), pause, break (≥ 10 min).
   - Overlay: cup or pause sign, a ring that fills like a clock, "Break · 38 min". A small marker
     stays afterwards.
5. **Flowline runs** (`public/replay-flowline.js`, `components/replay-flowline-overlay.js`):
   - **Run window:** `[completedAt − elapsedTimeS·1000, completedAt]`; the geometry is reversed for
     `traversalDirection == "b_to_a"`.
   - **Phases** (wall seconds): approach 1.4 s before the start (gate with name and length) → run
     ("GO" for 0.9 s at the gate) → result 2.4 s.
   - **Pacing:** the run plays for `runPlaySeconds` = `clamp(2 + km·1.5, 4, 8)` s. A sharp brake
     right after the start line: `RUN_START_HOLD_SECONDS` = 1.2 over `runStartWindow` (2 s before
     the line to `clamp(8 % of the run, 10 s, 25 s)` after). Ease-out after the finish over
     `runEaseOutMs` = `clamp(run time, 90 s, 240 s)` of ride time.
   - **Action camera:** pitch 60°, lead room 40 %, smoothing 0.2 s, heading from the Flowline
     geometry about 150 m ahead (`bearingAlongLine`). Zoom set for **150 px/s** on screen, clamped
     at 17.
   - **Map:** the whole Flowline dashed ahead (light teal), the ridden part solid gold, a start gate,
     a chequered finish bar that flashes, and a hollow **ghost** dot at the previous best's pace.
   - **Flowline HUD** (beside the XP HUD, only from the start line through the result):
     - name, plus a "New" chip when `hiddenFound`;
     - big speed in km/h (smoothed over ±4 s of ride time);
     - elapsed time;
     - gap to the previous best ("−0:06 vs best", green or red; linear pace model
       `elapsed − best·fraction`);
     - "1.3 / 2.4 km" with a progress bar;
     - elevation: an altitude-profile sparkline with a cursor, current altitude and "+38 m"
       climbed (3 m hysteresis). Hidden without altitude.
   - **Result** in the HUD: "New best −0:08" / "+0:05 vs best" / "First run", then
     "4:12 · 34.2 km/h avg · +50 XP".
   - **Back-to-back Flowlines:** the previous result covers the next approach; the next run's "GO"
     takes over.
   - **Reduced motion:** no action camera and no vignette; the HUD still shows.
6. **Rider and trail** (`public/replay-trail.js`), with lessons that apply 1:1 to MapLibre iOS:
   - The rider is **not** a GeoJSON source. A source update lands a frame or more after the camera
     moves, which looks like stuck, then jump. It is a view positioned with `map.project` right
     after the camera moves.
   - Rider position: smoothed over ±2 s of ride time (5 samples, weights 1-2-3-2-1).
   - Trail: a long **body** source updated only every 150 points, plus a short **tail** source to
     the rider updated every frame.
   - Collectible and Flowline sources only change when their state changes.
   - All position lookups use binary search.
7. **HUD, timeline, result, list** (`components/replay-tab.js`, `public/replay-hud.js`):
   - **XP HUD:** running XP (eased count-up), level bar and level from `outcome.progression`
     (`levelStateAt` in `components/activity-outcome.js`), distance ridden (`routeDistanceAt`,
     scaled to the stated distance), time of day.
   - **Timeline:** fill and markers by activity time; collectibles as gold dots, revisits muted,
     breaks and stops grey, **Flowlines as bars from start to finish**. Tap, drag or keys seek.
   - **Result bar** docked at the bottom when the replay ends: "+1,075 XP", "Level 1 → 5" with a
     bar, skill-point and quest chips, a facts line ("2 collectibles · 11 Flowlines · 137 km"),
     "See what you collected", and a close button. The route is refit above it.
   - **"On this ride":** collectibles with category icon, name, "Mountain pass · 432 m",
     description and "+100 XP". Tapping a row seeks to 3.5 s before the moment and plays. Rows
     not reached yet are dimmed. Flowlines are compact (length · time · speed · "New best"), 3
     shown, "Show all".

## Server payload (no server work needed)

`GET /api/activities/:id` → `replay` already carries everything (web reads it). iOS currently
decodes only `replay.activity.route` (lat, lon, ts), `activityResult.nearMisses` and
`fartlekCompletions` (name, completedAt, geometry, hiddenFound). It also needs:

- `replay.activity`:
  - `startedAt`, `endedAt` (ms);
  - `route[].elevationM?` (new, optional; only rides imported after `62c858a`).
- `replay.activityResult`:
  - `duration`, `distance`;
  - `events[]`: `sourceId`, `activityTimestamp`, `value`, `repeat`, lat/lon (iOS gets these from
    `detail.events` today);
  - `collectibles[]`: `id`, `name`, `primaryCategory`, `elevationMeters?`, lat/lon,
    `wikidataDescriptions?` (`{ en?, de? }`);
  - `fartlekCompletions[]`: `elapsedTimeS`, `averageSpeedMps`, `maxSpeedMps?`,
    `traversalDirection`, `fartlekLengthMSnapshot`, `xp?`, `fartlekId`;
  - `previousBestElapsedTimeS?` on each completion: added when the ride is read
    (`withPreviousFlowlineBests`, `src/persistence/activityRepository.ts`), absent on a first run.
- `replay.outcome?`: `xp.{ total, quests, flowlines }`;
  `progression.{ previousLevel, previousTotalXp, levelsGained, skillPointsEarned, levels[] }`;
  `collectibles.{ newCount, revisitCount }`; `flowlines.completedCount`; `quests[]`. It's missing
  on older rides; fall back to `xpEarned`, `collectedCount`, `flowlineCount`.

## iOS today

`ios/Staza/Features/Activities/`:

- **`ReplayModel.swift`:** constant 30 s playback, driven by a `Task.sleep` loop at 30 Hz (not
  synced to the display), progress 0..1 linear in time.
- **`ReplayTimeline.swift`:**
  - decodes the route and reveals;
  - `position(atMs:)` already uses binary search;
  - `traveled(atMs:)` rebuilds the whole route with `prefix` on every tick.
- **`ReplayMapView.swift`** (MapLibre `MLNMapView`, `UIViewRepresentable`):
  - fixed fit-bounds camera, no follow;
  - the travelled route is re-sent in full every tick;
  - the rider is an `MLNShapeSource` (same lag problem as the old web);
  - collectibles and Flowlines are revealed by count.
- **`ReplayView.swift`:** 360 pt map, a glass control bar (play/pause, `Slider`, elapsed time),
  and a growing "revealed" list under the map.
- **Shared code:** `StazaMapLayers` (route, subdued route, Flowlines), `CollectibleMapIcons`,
  `MapPalette` (served palette, same values as `public/components/shared/map/staza-map-palette.js`).
- **Also uses `ReplayTimeline`:** the Home card (`HomeComponents.swift` `RecentActivityCard`,
  static still). Keep its still rendering working.
- **Tests:** `ios/StazaTests/ActivityDetailModelTests.swift`. Run with
  `xcodebuild test -project Staza.xcodeproj -scheme Staza -destination 'platform=iOS Simulator,name=…'`
  (see `ios/README.md`).

## Proposed iOS design

Port the **pure** web modules to plain Swift value types first, with their unit tests translated
1:1 (same inputs, same expected numbers). Then build the rendering on top.
`public/*.test.js` are the spec.

| Web (source of truth) | iOS (new) |
|---|---|
| `replay.js` (`replayDurationSeconds`, `REPLAY_PLAYBACK_RATE`, `interpolatePosition`) | `ReplayClock.swift` or fold into `ReplayTimeline` |
| `replay-camera.js` (`replayPacing`, `followCamera`, `mixCamera`, `introOutroBlend`) | `ReplayPacing.swift`, `ReplayCamera.swift` |
| `replay-moment.js` | `ReplayMoments.swift` |
| `replay-stops.js` | `ReplayStops.swift` |
| `replay-flowline.js` | `ReplayFlowlineRuns.swift` |
| `replay-trail.js` | `ReplayTrail.swift` |
| `replay-hud.js` (`routeDistanceAt`, `timelineMarks`) | `ReplayHUDModel.swift` |
| `components/activity-outcome.js` `levelStateAt` | small helper next to the HUD model |

Rendering:

- **Frame driver:** `CADisplayLink` (or SwiftUI `TimelineView(.animation)`) instead of
  `Task.sleep`. Each frame does the following, in this order (the same as web `render`):
  1. progress → activity time;
  2. active Flowline run and stats;
  3. camera: `map.setCamera(MLNMapCamera, animated: false)`; pitch and heading through
     `MLNMapCamera`, lead room through `contentInset` or a centre offset;
  4. rider view position;
  5. trail tail;
  6. change-only source updates;
  7. overlay views;
  8. HUD state.
- **Overlays** (rider, collectible moment, stop beat, gate, finish, ghost): `UIView`s, or SwiftUI
  views in an overlay, positioned with `map.convert(_:toPointTo:)` after each camera change and
  in `mapViewRegionIsChanging`. This is the iOS `map.project`, and it keeps them in step with the
  camera.
- **Line layers:** the Flowline run line (dashed track plus ridden part) on one
  `MLNShapeSource` with two features, filtered by a `part` attribute, opacity from a feature
  attribute.
- **HUD:** SwiftUI over the map, top-leading: the XP HUD, with the Flowline HUD beside it (wraps
  below on narrow widths).
- **Bottom of the map:** the timeline with markers replaces the plain `Slider`. The result bar
  docks above it when the replay ends.
- **Below the map:** "On this ride" replaces the reveal list.
- **Design tokens:** `StazaColor`, `StazaFont`, `StazaSpacing`. Map overlay colours from
  `MapPalette`. Teal `#9fd3e4` for the Flowline track and gate. Gold for collected, ridden and
  the position.
- **Reduced motion:** `@Environment(\.accessibilityReduceMotion)`, with the same rules as web: no
  action camera, a muted pulse, the HUD still updates.
- **User interaction:** a pan, zoom or rotate gesture suspends following until the next play.
  Today the map has `isRotateEnabled = false`; allow rotation, or keep it off on purpose.

## Suggested order (each step shippable)

1. **Pure ports + tests:** pacing (with folds, stretches, `holdSeconds`, `easeOutMs`, cap),
   camera maths, stops, moments, Flowline runs, trail, HUD maths. Extend `ActivityDetail.Replay`
   decoding with the payload fields above (all optional where web treats them as optional).
2. **Engine:** display-link driver, paced progress, the follow camera with intro and outro, the
   rider as a view, trail body and tail, change-only sources. Check it plays smoothly on device.
3. **Stops and collectible moments** on the map.
4. **HUD** (XP, level, distance, time) and the **timeline** with markers and seeking.
5. **Flowline runs:** gate, run line, ghost, action camera, Flowline HUD, result, start brake,
   ease-out.
6. **Result bar** and **"On this ride"** (rows seek to the moment), replacing the reveal list.
   Keep the Home still card working.

## Lessons from the web iterations (don't repeat)

- **Rider and camera in the same frame**, or the dot visibly stutters. Smoothing the rider over
  ±2 s of ride time removes jerks at GPS points when playback is slow.
- **Don't re-send the whole travelled route every frame.** Thousands of points per frame cause
  garbage-collection pauses on web and will cost allocations on iOS.
- **On-screen speed is what people feel.** Measure it as ground metres per wall second divided by
  metres per pixel at the current zoom. Normal riding is ~110 px/s; Flowline ~150 px/s.
  - A fixed extra zoom in action mode made runs 2.5× faster on screen, and the step back to full
    speed at the finish spiked to ~440 px/s.
  - The fix was zooming by target px/s plus the ease-out stretch.
- **A focus bump is too wide for a sharp brake.** Sigma is about 5 min of a 7 h ride, so it
  spreads over the whole run. Use a short `holdSeconds` stretch for the "GO" brake.
- **Tried and reverted:** holding the camera on the finish line for 1.4 s, then catching up.
  With back-to-back Flowlines it jumped too often. The end follows normally.
- **Time all on-map beats in wall-clock seconds** from the pacing, not in activity time, so pause
  and seek are deterministic.

## Scope

- In: everything under "What the web replay does now", for rides with and without collectibles,
  Flowlines, stops, altitude, previous bests or a frozen `outcome`.
- Out: server changes (the payload is complete), the Video tab, iPad-specific layouts, Android.

## Verification

- Unit tests: XCTest ports of `public/replay-camera.test.js`, `replay-moment.test.js`,
  `replay-stops.test.js`, `replay-flowline.test.js`, `replay-trail.test.js`, `replay-hud.test.js`
  with the same numbers. Plus decoding tests for the new payload fields (with and without
  `outcome`, `previousBestElapsedTimeS`, `elevationM`).
- Simulator and device, on the test activity:
  - the replay flies in, follows and flies out;
  - both cols show their moment with description and XP;
  - the 2 breaks fold into short beats;
  - each Flowline shows gate → GO → action camera → Flowline HUD → result, and back-to-back
    ones hand over cleanly;
  - the whole replay is about 170 s;
  - the rider moves smoothly (check on a real device; the simulator is not representative);
  - tapping a collectible row jumps to its moment;
  - scrubbing into the middle of a run picks it up;
  - reduced motion behaves as described.
- Compare side by side with the web replay of the same ride at similar points in time.
