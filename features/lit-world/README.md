# lit-world

Your own world: every ride lights up the map in the colour the player chose for it (iOS first).

**Status:** built for iOS and checked in the simulator, 2026-12-25, on branch `lit-world`, which starts from
`light-ride-replay`. Not tried on a real iPhone yet.

## Goal

The light ride video becomes what drives the app. In the end Staza needs only two things:

1. **The video:** a ride, full screen, that lights up the city ([light-ride-replay](../light-ride-replay/README.md)).
2. **The world:** a map on which everything the player has ridden glows. The rest is dark and not explored yet.

The whole flow: upload a file → watch the video and choose a colour → that area glows in the world.
Players colour their world as they like: a yellow area here, a purple one there.

**Bar for the look:** the world is as cool as the video, and full screen as well.

## Scope

- The Progress tab is hidden; the world takes its place.
- Every ride remembers its light style (Gold, Neon, Aurora, Ember).
- All rides of a player appear in the world, each in its own style.
- After an upload the way leads straight into the video and from there into the world.

**Not now:** animation in the world, deleting other features (only after the user's tests; the Progress code
stays), Web and Android, unlocking styles, sharing the world, statistics.

## Decisions

Decided by the user, 2026-12-25:

- **The world is a still picture.** It shows only the lit ways and the visited places that lit up with them. No
  animation, no rider, no flight.
- **Every ride is shown completely**, also around home, because only the player sees their own world. The video keeps
  its hidden 500 m. If the world ever becomes visible to others, hiding is reconsidered first. So the endpoint
  returns tracks to their own player only, and `LightRideRoute` with its private zones does not fit here unchanged.
- **One colour per ride.** What is not explored stays dark.
- **Progress is hidden, not deleted.**
- **Strava's terms are not a limit** (see light-ride-replay, "Sources of rides").

Proposed after the trial of the look and confirmed by the user, 2026-12-25:

- **Technique:** light tiles drawn with Metal, in the look of the video, on a dark MapLibre map.
- **Overlaps:** the newest ride decides the colour, with a soft transition. That way players repaint their world.
- **Old rides** glow in Gold from the start, so the world is not empty when it opens for the first time.
- **New rides** start with the style chosen last. The colour can be changed in the video at any time, also of old
  rides, and the world follows. "Chosen last" is the last choice made, also when it was made for an old ride.
- **First view:** the map opens where the player rode last. After a video it opens at that ride.
- **Dark means dark:** unexplored land is only hinted at, enough to find one's way.
- **No ride yet:** a dark world with a clear call to upload the first file.
- **Name of the tab:** "My World" / "Meine Welt". The Explore map stays on its own tab.

## How it works

- **Server:** migration `044_activity_light_style` adds `light_style`, `light_style_chosen_at` and `lit_lines` (the simplified
  track as encoded polylines, one per stretch without a hole of more than 1.5 km) and fills them for old rides.
  `src/litWorld.ts` simplifies. `GET /api/world/lit` returns all of the player's own tracks with style and collected
  places, oldest first; `POST /api/activities/:id/light-style` changes the colour.
- **iOS:** `LitWorldModel` loads, `LitWorldTiles` answers MapLibre's tile requests inside the app, `LitWorldRenderer` draws.
  `LightStyleStore` saves the colour; the last of several fast choices wins, a failure is shown in the video.
- **Flow:** the import sets `AppContainer.importedRide`; `AppShellView` closes the sheet, shows the light ride
  (`ImportedRideView`) and then opens the world. "See it in my world" is there from the first moment, also when a
  ride is too short for a video.
- **All activities** moved from the hidden Progress tab to Profile.
- **Same light at every zoom:** a ride lights 820 m around it, no matter how far away the map is. At first the light
  was at least 64 points wide on the screen; zoomed out to Europe, one ride near Karlsruhe lit everything up to
  Zürich (found on 2026-12-25, fixed). Very far out the light is only as wide as the line of the ride.

## Starting point in the code (before this feature)

Paths are in `ios/Staza/Features/`.

| Topic | Today | Missing |
|---|---|---|
| Tab | `AppTab` in `Shell/AppShellView.swift`; `world` is the Explore map and stays | The lit world instead of `ProgressView_` |
| Style | `LightStyle` has four styles with an `id`; the choice lasts while the video is open | A column in `activities`, an endpoint to change it, a field in the response |
| Tracks | In `activities.replay_snapshot` → `activity.route` (JSONB), hundreds of kB per ride | An endpoint with all tracks of a player, simplified, with their style |
| Light | `LightField` covers one ride, about 1,400 cells per side | Light for many rides in different colours |
| Map | `LightRideOverview` and `LightRideStream` load tiles for one known ride | Loading by visible area and zoom |
| After an import | `AddActivityView` and `StravaImportView` open Activity Detail | Straight to the video, then the world |

Progress also holds quests, records, badges and the link to all activities. Activities must stay reachable when it is
hidden, otherwise there is no way back to older videos.

## Implementation plan

1. Try the look:
   1. [x] Several real rides in different styles as one glowing map to pan and zoom, technique (a).
   2. [x] The user has seen pictures and settled the proposals.
2. [x] Server: style per ride and endpoint for the tracks, with tests.
3. [x] World instead of the Progress tab.
4. [x] Flow after an upload: video → world.
5. Check:
   1. [x] Simulator, from upload to world, with 300 made-up rides.
   2. [ ] Real iPhone.

## Acceptance criteria

- Upload a file, see the video, choose a colour and see the area in that colour in the world, without a detour.
- Two rides in different colours are clearly told apart on one map; the colours survive a restart.
- Next to the video, the world looks like one piece with it.
- Panning and zooming stay smooth with a few hundred rides (tested with made-up rides).
- "OpenFreeMap © OpenMapTiles Data from OpenStreetMap" is readable; Reduce Motion is respected.
- All existing tests pass, new ones are added.

## Validation

Real rides and pictures of them stay out of the repository.

Trial of the look, 2026-12-25 (three real rides, 38 to 137 km, that meet in one city; code in
`ios/Staza/Features/LitWorld/`, not reachable in the app yet):

- **Technique (a) works.** `LitWorldTiles` answers MapLibre's tile requests inside the app, `LitWorldRenderer` draws
  each tile with Metal, and MapLibre pans, zooms and loads. Checked with gestures in the iPhone 18 Pro simulator.
- **Look:** roads, water, town lights and rides as in the video's final view; from zoom 14 houses with lit fronts, in all four
  styles. The newest ride decides the colour; where two colours meet, each house takes one of them.
- **Speed on a Mac (M1 Pro):** about 10 ms per tile with three rides, about 50 ms with 300 made-up rides over one city, without
  loading map data and packing the picture. Not measured on an iPhone, and nothing about frame rate while panning.
- **Many rides:** 300 rides melted into white; a local exposure now keeps their colours. Made-up rides cross
  fields at random, so this has to be looked at again with rides that follow roads.

Check of the whole feature, 2026-12-25, iPhone 18 Pro simulator, own server and throwaway database:

- Empty account → dark world → upload a `.fit` → video in Gold → Aurora chosen → the ride glows in Aurora in the world.
- Second ride started in Aurora, changed to Ember: both told apart, unchanged after a restart of the app.
- Old ride opened through Profile → All activities, changed to Neon: the world follows.
- 300 made-up rides: while panning and zooming 16.7 ms between frames (median), 21.7 ms (95 %), two frames
  over 50 ms. Memory 187 MB, 259 MB at most. The simulator runs on a Mac, so this says little about an iPhone.
- One tile with 300 rides takes 25 to 43 ms on a Mac (M1 Pro), in the background.
- Migration on a database with 45 old rides: all Gold, all with their track (one without a snapshot stays dark).
- German texts seen. With Reduce Motion the light tiles do not fade in (set in code, not visible in a picture).

Tests: `src/litWorld.test.ts`, `activityRepository.test.ts`, `LitWorldTests.swift`. The persistence test "builds a read-only
Progress dashboard…" fails, and fails the same way on `light-ride-replay` without this feature.

Not checked: a real iPhone (frame rate, memory, heat), the way from a Strava import into the video (same code as
the upload, but no Strava account in the test), sharing a file into the app during a video.

Known gap: while a new zoom loads, the coarser tile is shown enlarged with a visible edge for a moment.
