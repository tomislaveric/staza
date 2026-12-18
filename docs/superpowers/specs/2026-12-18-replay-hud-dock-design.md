# Replay map: slimmer HUD, speed button, recenter (Web and iOS)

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
  name is cut off so the numbers stay on its line. The panel has two lines:
  - Row 1: `FLOWLINE` tag, name (cut off with an ellipsis), `NEW` when new; on the trailing side
    live speed `34 km/h`, elapsed time `4:12` and the gap to the best (`−0:08`, coloured as now;
    or `Best 4:20` when there is no gap yet).
  - Row 2: progress bar with `2.1 / 3.4 km`, then the elevation line and the climb (`+50 m`)
    when there is a profile.
  - When the run is finished, row 1 shows the verdict (`New best −0:08`) on the trailing side
    instead of the live numbers, and row 2 shows the summary (`4:12 · 34.2 km/h avg · +50 XP`)
    in place of the progress and elevation.
  - Speed is smaller than today's large title so it fits a single row (about title2 condensed).
  - At the largest text sizes, row 1's trailing numbers may wrap under the name; the panel never
    gets more than that.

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
