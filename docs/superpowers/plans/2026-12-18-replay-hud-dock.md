# Replay map: slimmer HUD, speed button, recenter — Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** On the Activity Detail replay map (Web and iOS), keep only XP at the top, show a two-row
full-width Flowline panel during runs, move distance/time into the bottom bar, and turn the
play/pause button into a 2× → 4× → skip-to-end speed button that becomes "center again" after the
map was moved by hand.

**Architecture:** One small pure state function per platform decides what the button shows and what
a tap does (`replayButtonState` in `public/replay-hud.js`, `ReplayButton.state` in
`ReplayHUDModel.swift`), unit-tested. The players gain a `speed` multiplier on their tick and a
"follow suspended" signal from the map. Layout changes are markup/CSS (web) and SwiftUI views (iOS).

**Tech Stack:** Vanilla JS + CSS, Vitest (web); SwiftUI, MapLibre, XCTest (iOS).

**Spec:** `docs/superpowers/specs/2026-12-18-replay-hud-dock-design.md`

## Global Constraints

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

## Review Focus

- Moving the map *before* the map is ready or while not playing: button must not show "center"
  (center only when playing). Test in both state functions.
- Seeking on the timeline while follow is suspended: follow resumes, button leaves "center".
- Skip at 4× during a Flowline run: run HUD hides, result bar and overview show, XP is final.
- Restart after skip: speed back to 1×.
- Web credits button in the bottom-right must stay tappable with the new readout.

---

### Task 1: Web button state + speed + recenter

**Files:**
- Modify: `public/replay-hud.js`, `public/replay-hud.test.js`
- Modify: `public/components/activity-replay-map.js` (speed, follow signal, `recenter`, `skipToEnd`)
- Modify: `public/components/replay-tab.js` (button wiring), `public/app-locales.js` (de labels)

**Interfaces:**
- Produces: `replayButtonState({ ready, playing, ended, speed, followSuspended }) → { kind: "play"|"speed"|"skip"|"restart"|"center", label: string, nextSpeed?: 2|4 }`
- Player gains: `setSpeed(n)`, `speed` getter, `skipToEnd()`, `recenter()`; `mountReplayMap` option `onFollowChange(suspended: boolean)`.

- [ ] **Step 1: Failing tests** in `replay-hud.test.js`, `describe("replayButtonState")`:
  - not ready → `{ kind: "play", label: "Play replay" }`
  - playing, speed 1 → `{ kind: "speed", nextSpeed: 2, label: "Play at 2× speed" }`
  - playing, speed 2 → `{ kind: "speed", nextSpeed: 4, label: "Play at 4× speed" }`
  - playing, speed 4 → `{ kind: "skip", label: "Skip to end" }`
  - ended (even with followSuspended) → `{ kind: "restart", label: "Replay again" }`
  - playing + followSuspended → `{ kind: "center", label: "Center on rider" }`
  - not playing, not ended, followSuspended → `kind: "play"`
- [ ] **Step 2:** `npx vitest run public/replay-hud.test.js` → FAIL (not exported).
- [ ] **Step 3:** Implement `replayButtonState`. Player: replace the `startedAt` wall-clock formula
  with incremental `elapsed += dt * REPLAY_PLAYBACK_RATE * speed` (dt capped at 0.1 s, like iOS);
  `play()` resets speed to 1 only when restarting from the end; `skipToEnd()` = `seek(1)` then the
  normal completion path (`onPlaybackStateChange(false)`, `onReplayComplete()`); `recenter()` =
  `resetCamera()` + `onFollowChange(false)`; gesture handler calls `onFollowChange(true)`; `seek`
  calls `resetCamera()` and `onFollowChange(false)`. Collectible jump calls `setSpeed(1)`.
  `replay-tab.js` keeps `{ ready, playing, ended, speed, followSuspended }`, renders the button from
  `replayButtonState` (icon `<img>` for play/skip/restart/center, text `2×`/`4×`), and dispatches
  by `kind`.
- [ ] **Step 4:** `npx vitest run public/replay-hud.test.js public/components/replay-tab.test.js` → PASS.
- [ ] **Step 5:** Commit "Web replay: speed button and recenter".

### Task 2: Web layout — readout in the dock, two-row Flowline panel

**Files:** `public/components/replay-tab.js`, `public/styles/app-shell.css`, new icons in `public/assets/` (skip, restart, center SVGs, 16×16, same style as `activity-detail-play.svg`).

- [ ] **Step 1:** Move `data-hud-distance`/`data-hud-time` into `.replay-controls` after the
  timeline as `.replay-readout` (two stacked lines, right-aligned, mono 13/11 px); remove
  `.replay-hud-clock`.
- [ ] **Step 2:** Restructure `FlowlineRunHud` into `.replay-hud-run-row` ×2: row 1 = head (kind,
  name with ellipsis, new) + live (speed, time, gap) or verdict; row 2 = progress + elevation or
  summary. `.replay-hud-run` becomes `flex-basis: 100%` (wraps under XP), speed 22 px.
- [ ] **Step 3:** `npx vitest run public` → PASS; check in browser (Task 5).
- [ ] **Step 4:** Commit "Web replay: km in the dock, two-row Flowline panel".

### Task 3: iOS button state + speed + recenter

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

- [ ] **Step 1: Failing tests** `testReplayButtonCycle` with the same seven cases as Task 1 Step 1.
- [ ] **Step 2:** Run `xcodebuild test -project ios/Staza.xcodeproj -scheme "Staza Dev" -destination 'platform=iOS Simulator,name=iPhone 17' -only-testing:StazaTests/ReplayPortTests` → FAIL.
- [ ] **Step 3:** Implement. `tick` uses `dt * playbackRate * Double(speed)`. `play()` from the end
  sets speed 1. `skipToEnd()` → progress 1, pause, finish. `recenter()` →
  `renderer?.resetCamera(resumeFollowing: true)`, `followSuspended = false`. `seek` clears
  `followSuspended`. `playMoment` sets speed 1. The coordinator sets `model.followSuspended = true`
  on the gesture (only when the model is playing, so the state function matches).
- [ ] **Step 4:** Rerun → PASS.
- [ ] **Step 5:** Commit "iOS replay: speed button and recenter".

### Task 4: iOS layout — readout in the dock, two-row Flowline panel

**Files:** `ios/Staza/Features/Activities/ReplayView.swift`, `ios/Staza/Features/Activities/Replay/ReplayHUDViews.swift`

- [ ] **Step 1:** `ReplayDock.controls`: button renders from `model.button` (`2×`/`4×` text in
  `HUDStyle.xp`-like condensed bold, else SF Symbol); after `ReplayTimelineBar` add a trailing
  `VStack(alignment: .trailing)` with distance (`HUDStyle.readout`) and time (`metricTiny`, muted),
  `fixedSize()`.
- [ ] **Step 2:** `ReplayHUDOverlay`: drop `clockPanel` and `ViewThatFits`; `VStack(alignment: .leading)` of XP panel, then `ReplayRunHUD` with `.frame(maxWidth: .infinity)`.
- [ ] **Step 3:** `ReplayRunHUD` → two rows: row 1 `HStack` (tag, name `lineLimit(1)` with layout
  priority lower than the numbers, NEW, `Spacer`, speed in `Font.title2` condensed + `km/h`, clock,
  gap — or verdict when finished); row 2 `HStack` (ThinBar flexible, `x / y km`, elevation canvas
  96×18 + gain — or summary when finished). Wrap row 1 in `ViewThatFits` so its numbers drop under
  the name only when they cannot fit.
- [ ] **Step 4:** Build for simulator; check (Task 5).
- [ ] **Step 5:** Commit "iOS replay: km in the dock, two-row Flowline panel".

### Task 5: Verify

- [ ] `npm test` → all pass.
- [ ] iOS unit tests → pass.
- [ ] Web: open an activity with a Flowline in the browser pane; check HUD during a run, the
  readout, button cycle 2×→4×→⏭→↻, drag map → center → follows again; credits button reachable.
- [ ] iOS simulator: same checks on an iPhone; at a large Dynamic Type size, panel stays ≤ 2 rows
  (+ wrap).
