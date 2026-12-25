# lit-world

Your own world: every ride lights up the map in the colour the player chose for it (iOS first).

**Status:** vision agreed 2026-12-25. Step 1 (trying out the look) is in progress on branch `lit-world`, which
starts from `light-ride-replay`.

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

## Proposals, not confirmed by the user yet

- **Technique:** the light comes from the same Metal look as the video, so both match. The world stands still, so it
  need not be redrawn all the time. (a) Draw light tiles once with Metal, store them and lay them on a dark
  MapLibre map, which already pans, zooms and loads; (b) everything in an own scene with own gestures.
  Try (a) first: less work and easier on the battery.
- **Overlaps:** the newest ride decides the colour, with a soft transition. That way players repaint their world.
- **Old rides** glow in Gold from the start, so the world is not empty when it opens for the first time.
- **New rides** start with the style chosen last. The colour can be changed in the video at any time.
- **First view:** the map opens where the player rode last. After a video the new area is simply lit already.
- **Dark means dark:** unexplored land is only hinted at, enough to find one's way.
- **No ride yet:** a dark world with a clear call to upload the first file.
- **Name of the tab:** "My World" / "Meine Welt". The Explore map stays on the existing World tab.

## Starting point in the code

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

1. [ ] Try the look: several real rides in different styles as one glowing map to pan and zoom. Show pictures
   to the user and settle the proposals before anything else is built.
2. [ ] Server: style per ride and endpoint for the tracks, with tests.
3. [ ] World instead of the Progress tab.
4. [ ] Flow after an upload: video → world.
5. [ ] Check: simulator, many rides, real iPhone.

## Acceptance criteria

- Upload a file, see the video, choose a colour and see the area in that colour in the world, without a detour.
- Two rides in different colours are clearly told apart on one map; the colours survive a restart.
- Next to the video, the world looks like one piece with it.
- Panning and zooming stay smooth with a few hundred rides (tested with made-up rides).
- "OpenFreeMap © OpenMapTiles Data from OpenStreetMap" is readable; Reduce Motion is respected.
- All existing tests pass, new ones are added.

## Validation

Nothing measured yet. Real rides and pictures of them stay out of the repository.
