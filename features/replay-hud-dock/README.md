# replay-hud-dock

Replay map: slimmer HUD, speed button, recenter (Web and iOS).

**Status:** implemented. Moved from `docs/superpowers/` on 2026-12-18; history: 097c8f9, 2403928 (design and plan); implemented on `main` in 3cae74b, f4c9b4c and follow-ups.

## Why

On the Activity Detail replay map the HUD covers too much of the map, most of all on iPhone during
a Flowline run. The XP box and the km/time box share the top row. The Flowline HUD is a third tall
box (up to five rows) that drops below them on a phone, so together they take about 190 of the
map's 480 pt. The play button only plays and pauses. Once the person moves the map by hand, the
camera stops following and nothing brings it back until the next replay.

## Goals

- The top of the map only holds XP and, during a run, a short Flowline panel.
- Distance and time of day move to the bottom bar, next to the timeline.
- The Flowline HUD becomes a full-width panel with two rows.
- The play button becomes a speed button: 2×, 4×, then skip to the end. There is no pause.
- After the map was moved by hand, the same button becomes "center again".
- Same behaviour on Web and iOS.

## Non-goals

- Android.
- The result bar at the end, "On this ride", the timeline marks and the camera's follow logic stay
  as they are.

## Anti-goals

- The bottom bar grows taller.
- The Flowline panel grows a third row (long names get cut off instead).

## Approaches

- **A: XP stays, Flowline panel full width under it (chosen).** XP stays visible during a run and
  the run gets a short, wide panel. About 110 pt on iPhone instead of about 190.
- B: The Flowline panel replaces the XP box during a run. Uses one band only, but XP disappears
  for the length of the run.
- C: Keep the Flowline HUD as a box, only move the km. Smallest change, but on iPhone the run box
  still drops below and stays tall.

## Design

### Top of the map

- Only the XP box stays in the top-leading corner (XP, level bar, level), as it is now.
- The km/time box is removed from the top.
- **During a run, one band** (changed after the first build: stacking XP above the panel took
  too much space): the XP box gets compact (smaller number, level bar, no level text) and the
  Flowline panel sits beside it in the same row, filling the rest of the width (on web it keeps
  clear of the map's top-right controls). On phones the `FLOWLINE` tag is hidden on web, and the
  panel puts the Flowline's name first (changed again after review):
  - Line 1: the name, the panel's most prominent text, with the whole width to itself (cut off
    only when longer than the panel), then `NEW` when new.
  - Line 2: live speed `34 km/h`, elapsed time `4:12` and the gap to the best (`−0:08`, coloured;
    or `Best 4:20`), and on the trailing side `2.1 / 3.4 km`. When finished, the verdict
    (`New best −0:08`) replaces the live numbers.
  - Line 3: a small `FLOWLINE` tag, then the progress bar and the elevation line with the climb;
    when finished, the tag and the summary (`4:12 · 34.2 km/h avg · +50 XP`).

### Bottom bar

- Distance and time of day sit at the trailing end of the bar, right of the timeline, stacked:
  `42.3 km` on top, `14:32` muted under it, in the HUD's mono/condensed number style. The bar
  keeps its current height. On web the readout sits left of the space kept free for the map
  credits button.

### Play / speed button

One round button left of the timeline, cycling through these states:

| State | Button shows | Tap does |
|---|---|---|
| Not started / map loading | play icon | starts at 1× |
| Playing at 1× | `2×` | switches to 2× |
| Playing at 2× | `4×` | switches to 4× |
| Playing at 4× | skip-to-end icon (⏭) | jumps to the end: final XP, result bar, overview |
| Ended | restart icon | plays again from the start at 1× |
| Map moved by hand while playing | center icon | camera follows the rider again; button returns to the speed state it had |

- The button shows what the next tap does, so the label is the next speed, not the current one.
- Speed multiplies the whole playback, holds and Flowline stretches included.
- There is no pause in the UI. The replay still pauses internally when the screen goes away.
- Scrubbing the timeline keeps the current speed and starts following again (as now).
- Tapping a collectible in "On this ride" jumps there and plays at 1×.
- Restart always starts at 1×.
- After the end, moving the map does not turn the button into "center"; it stays restart.
- Accessibility labels: "Play replay", "Play at 2× speed", "Play at 4× speed", "Skip to end",
  "Replay again", "Center on rider".

## Left to the builder

- Exact icons (SF Symbols on iOS: `play.fill`, `forward.end.fill`, `arrow.counterclockwise`,
  `location.fill`; matching SVGs on web) and the `2×`/`4×` type size inside the 44/40 pt button.
- How the renderer tells the model / replay tab that follow was suspended (iOS: coordinator to
  `ReplayModel`; web: `activity-replay-map.js` to `replay-tab.js`).
- Updating existing unit and e2e tests that press play/pause.

## Implementation plan

**Goal:** On the Activity Detail replay map (Web and iOS), keep only XP at the top, show a two-row
full-width Flowline panel during runs, move distance/time into the bottom bar, and turn the
play/pause button into a 2× → 4× → skip-to-end speed button that becomes "center again" after the
map was moved by hand.

**Architecture:** One small pure state function per platform decides what the button shows and what
a tap does (`replayButtonState` in `public/replay-hud.js`, `ReplayButton.state` in
`ReplayHUDModel.swift`), unit-tested. The players gain a `speed` multiplier on their tick and a
"follow suspended" signal from the map. Layout changes are markup/CSS (web) and SwiftUI views (iOS).

**Tech Stack:** Vanilla JS + CSS, Vitest (web); SwiftUI, MapLibre, XCTest (iOS).

### Global Constraints

- Speeds: 1, 2, 4. Button shows the *next* action: `2×` at 1×, `4×` at 2×, skip-to-end at 4×.
- No pause in the UI; internal pause on leaving the screen stays.
- Restart and "On this ride" jumps play at 1×. Scrubbing keeps speed and resumes following.
- After the end, moving the map does not show "center"; button stays restart.
- Bottom bar keeps its height. Flowline panel never exceeds two rows (except row-1 wrap at the
  largest Dynamic Type sizes).
- Accessibility labels (en/de): "Play replay"/"Wiedergabe starten", "Play at 2× speed"/"Mit 2×
  Geschwindigkeit abspielen", "Play at 4× speed"/"Mit 4× Geschwindigkeit abspielen", "Skip to
  end"/"Zum Ende springen", "Replay again"/"Erneut abspielen", "Center on rider"/"Auf Fahrer
  zentrieren".

### Review Focus

- Moving the map *before* the map is ready or while not playing: button must not show "center"
  (center only when playing). Test in both state functions.
- Seeking on the timeline while follow is suspended: follow resumes, button leaves "center".
- Skip at 4× during a Flowline run: run HUD hides, result bar and overview show, XP is final.
- Restart after skip: speed back to 1×.
- Web credits button in the bottom-right must stay tappable with the new readout.

---

#### Task 1: Web button state + speed + recenter

**Files:**
- Modify: `public/replay-hud.js`, `public/replay-hud.test.js`
- Modify: `public/components/activity-replay-map.js` (speed, follow signal, `recenter`, `skipToEnd`)
- Modify: `public/components/replay-tab.js` (button wiring), `public/app-locales.js` (de labels)

**Interfaces:**
- Produces: `replayButtonState({ ready, playing, ended, speed, followSuspended }) → { kind: "play"|"speed"|"skip"|"restart"|"center", label: string, nextSpeed?: 2|4 }`
- Player gains: `setSpeed(n)`, `speed` getter, `skipToEnd()`, `recenter()`; `mountReplayMap` option `onFollowChange(suspended: boolean)`.

- **Step 1: Failing tests** in `replay-hud.test.js`, `describe("replayButtonState")`:
  - not ready → `{ kind: "play", label: "Play replay" }`
  - playing, speed 1 → `{ kind: "speed", nextSpeed: 2, label: "Play at 2× speed" }`
  - playing, speed 2 → `{ kind: "speed", nextSpeed: 4, label: "Play at 4× speed" }`
  - playing, speed 4 → `{ kind: "skip", label: "Skip to end" }`
  - ended (even with followSuspended) → `{ kind: "restart", label: "Replay again" }`
  - playing + followSuspended → `{ kind: "center", label: "Center on rider" }`
  - not playing, not ended, followSuspended → `kind: "play"`
- **Step 2:** `npx vitest run public/replay-hud.test.js` → FAIL (not exported).
- **Step 3:** Implement `replayButtonState`. Player: replace the `startedAt` wall-clock formula
  with incremental `elapsed += dt * REPLAY_PLAYBACK_RATE * speed` (dt capped at 0.1 s, like iOS);
  `play()` resets speed to 1 only when restarting from the end; `skipToEnd()` = `seek(1)` then the
  normal completion path (`onPlaybackStateChange(false)`, `onReplayComplete()`); `recenter()` =
  `resetCamera()` + `onFollowChange(false)`; gesture handler calls `onFollowChange(true)`; `seek`
  calls `resetCamera()` and `onFollowChange(false)`. Collectible jump calls `setSpeed(1)`.
  `replay-tab.js` keeps `{ ready, playing, ended, speed, followSuspended }`, renders the button from
  `replayButtonState` (icon `<img>` for play/skip/restart/center, text `2×`/`4×`), and dispatches
  by `kind`.
- **Step 4:** `npx vitest run public/replay-hud.test.js public/components/replay-tab.test.js` → PASS.
- **Step 5:** Commit "Web replay: speed button and recenter".

#### Task 2: Web layout — readout in the dock, two-row Flowline panel

**Files:** `public/components/replay-tab.js`, `public/styles/app-shell.css`, new icons in `public/assets/` (skip, restart, center SVGs, 16×16, same style as `activity-detail-play.svg`).

- **Step 1:** Move `data-hud-distance`/`data-hud-time` into `.replay-controls` after the
  timeline as `.replay-readout` (two stacked lines, right-aligned, mono 13/11 px); remove
  `.replay-hud-clock`.
- **Step 2:** Restructure `FlowlineRunHud` into `.replay-hud-run-row` ×2: row 1 = head (kind,
  name with ellipsis, new) + live (speed, time, gap) or verdict; row 2 = progress + elevation or
  summary. `.replay-hud-run` becomes `flex-basis: 100%` (wraps under XP), speed 22 px.
- **Step 3:** `npx vitest run public` → PASS; check in browser (Task 5).
- **Step 4:** Commit "Web replay: km in the dock, two-row Flowline panel".

#### Task 3: iOS button state + speed + recenter

**Files:**
- Modify: `ios/Staza/Features/Activities/Replay/ReplayHUDModel.swift` (add `ReplayButton`)
- Modify: `ios/Staza/Features/Activities/ReplayModel.swift` (speed, followSuspended, skipToEnd, recenter; protocol gains nothing new — `resetCamera(resumeFollowing:)` already exists)
- Modify: `ios/Staza/Features/Activities/Replay/ReplayPlayerMapView.swift` (gesture → `model.followSuspended = true`)
- Modify: `ios/Staza/Resources/Localizable.xcstrings`
- Test: `ios/StazaTests/ReplayPortTests.swift`

**Interfaces:**
- Produces: `enum ReplayButton: Equatable { case play, speed(next: Int), skip, restart, center }` with
  `static func state(ready: Bool, playing: Bool, ended: Bool, speed: Int, followSuspended: Bool) -> ReplayButton`,
  `var systemImage: String?` (`play.fill`, `forward.end.fill`, `arrow.counterclockwise`, `location.fill`; nil for speed),
  `var accessibilityKey: LocalizedStringKey`.
- `ReplayModel`: `private(set) var speed = 1`, `var followSuspended = false`, `func tapButton()`, `func skipToEnd()`, `func recenter()`, `var button: ReplayButton`.

- **Step 1: Failing tests** `testReplayButtonCycle` with the same seven cases as Task 1 Step 1.
- **Step 2:** Run `xcodebuild test -project ios/Staza.xcodeproj -scheme "Staza Dev" -destination 'platform=iOS Simulator,name=iPhone 17' -only-testing:StazaTests/ReplayPortTests` → FAIL.
- **Step 3:** Implement. `tick` uses `dt * playbackRate * Double(speed)`. `play()` from the end
  sets speed 1. `skipToEnd()` → progress 1, pause, finish. `recenter()` →
  `renderer?.resetCamera(resumeFollowing: true)`, `followSuspended = false`. `seek` clears
  `followSuspended`. `playMoment` sets speed 1. The coordinator sets `model.followSuspended = true`
  on the gesture (only when the model is playing, so the state function matches).
- **Step 4:** Rerun → PASS.
- **Step 5:** Commit "iOS replay: speed button and recenter".

#### Task 4: iOS layout — readout in the dock, two-row Flowline panel

**Files:** `ios/Staza/Features/Activities/ReplayView.swift`, `ios/Staza/Features/Activities/Replay/ReplayHUDViews.swift`

- **Step 1:** `ReplayDock.controls`: button renders from `model.button` (`2×`/`4×` text in
  `HUDStyle.xp`-like condensed bold, else SF Symbol); after `ReplayTimelineBar` add a trailing
  `VStack(alignment: .trailing)` with distance (`HUDStyle.readout`) and time (`metricTiny`, muted),
  `fixedSize()`.
- **Step 2:** `ReplayHUDOverlay`: drop `clockPanel` and `ViewThatFits`; `VStack(alignment: .leading)` of XP panel, then `ReplayRunHUD` with `.frame(maxWidth: .infinity)`.
- **Step 3:** `ReplayRunHUD` → two rows: row 1 `HStack` (tag, name `lineLimit(1)` with layout
  priority lower than the numbers, NEW, `Spacer`, speed in `Font.title2` condensed + `km/h`, clock,
  gap — or verdict when finished); row 2 `HStack` (ThinBar flexible, `x / y km`, elevation canvas
  96×18 + gain — or summary when finished). Wrap row 1 in `ViewThatFits` so its numbers drop under
  the name only when they cannot fit.
- **Step 4:** Build for simulator; check (Task 5).
- **Step 5:** Commit "iOS replay: km in the dock, two-row Flowline panel".

#### Task 5: Verify

- `npm test` → all pass.
- iOS unit tests → pass.
- Web: open an activity with a Flowline in the browser pane; check HUD during a run, the
  readout, button cycle 2×→4×→⏭→↻, drag map → center → follows again; credits button reachable.
- iOS simulator: same checks on an iPhone; at a large Dynamic Type size, panel stays ≤ 2 rows
  (+ wrap).

## Changes after the plan

Made during implementation on 2026-12-18. These replace the matching parts of the design and plan above.

- **Speeds:** 4× was too fast, so 2× is the only extra speed. The button goes play → `2×` → skip to end →
  restart (and "center again" after the map was moved by hand). Ignore `4×` steps, labels and tests above.
- **During a Flowline run** the compact XP and the Flowline panel share one row instead of stacking: the XP
  shrinks and drops the level text, and the Flowline name is cut off so speed and time stay on its line. The
  panel fits the map width on phones.
- **Run panel order:** the Flowline name leads the panel; the tag moves to the progress line.
- **After skip:** the finished route is framed in full. Web eases to the fitted camera with the follow
  padding cleared; iOS fits on a flat, north-up camera.
