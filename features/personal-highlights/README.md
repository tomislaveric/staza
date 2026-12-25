# personal-highlights

Every animation gets a high point that belongs to this player and this activity, at the spot where it happened.

**Status:** built for server and iOS on branch `personal-highlights`. Step 3 of [light-up-your-world](../light-up-your-world/README.md).

## Goal

"Your 100th kilometre on foot" is celebrated exactly where it happened. Everyone gets a video with a high point, whatever the
sport, the country or the place, and without a catalogue of good roads.

## Scope

- The server finds the highlights of an activity at import and stores them with it. Existing activities get theirs once.
- The light ride shows them with the gate that Flowlines had. Flowlines no longer appear in the light ride.
- The main highlight is also named in the final picture, in the app and in the shared video.

**Not now:** deleting Flowlines anywhere else, the old replay, the web app, Android, a list of highlights outside the video.

## What counts

| Kind | Rule | In the gate |
|---|---|---|
| `first_activity` | The player's first activity | – (final picture) |
| `milestone_distance` | A round total passed in this activity, separately on foot and by bike | "100 km" |
| `first_place` | First pass, peak, castle, waterfall or viewpoint ever | – (the place itself lights up) |
| `milestone_count` | 10th, 25th, 50th, 100th, then every 100th activity | – (final picture) |
| `record_distance` | Longer than any before; the spot is where the old record was passed | "137 km" |
| `record_elevation` | At least 50 m higher than ever before | "1,284 m" |
| `record_fastest_km` | Fastest kilometre so far in this type of activity | "1:32" |
| `climb`, `descent` | Longest climb, best descent: at least 80 m of height | "+312 m" |
| `nonstop` | Longest stretch without a stop: at least 5 km by bike, 1.5 km on foot | "18 km" |
| `fastest_km` | Fastest kilometre of this activity | "1:32" |

## Decisions

- **Order:** milestones, records, best of this activity; within the last by how remarkable it is. The first one is the main
  highlight. At most four are kept, so each stays special.
- **Found on the server**, because milestones and records need earlier activities and Android will need the same.
- **Decided once.** Highlights are stored at import and never change later, also when older activities follow. Totals count
  what Staza knew at that time.
- **On foot** is running, hiking and walking together. Records for the fastest kilometre stay within one type.
- **Wrong data:** points that would need an impossible speed are left out. A kilometre across a hole in the recording does
  not count.
- **Texts are written by the app** in its language; the server sends kind, value and time.
- **Privacy:** a highlight in the hidden area gets no gate, only its name in the final picture. A stretch that starts there gets
  its gate where the visible part begins, if at least half of it is visible.
- **The main gate is larger** and light shoots up behind it. Of a long stretch only the first 1,200 m are told slowly; the ribbon
  glows over all of it.
- **Older servers** send no highlights; the light ride then shows places and towns as before.

## Implementation plan

1. [x] `src/highlights.ts`: finds highlights, with tests.
2. [x] Column `highlights`, stored at import, once for existing activities, part of `GET /api/activities/:id`.
3. [x] Check the rules with real recordings and tune them.
4. [x] iOS: gate with its own words, main highlight larger, final picture, shared video, English and German.
5. [x] Check in the simulator with real activities.

## Acceptance criteria

- Every activity with a usable track of at least 3 km (1 km on foot) has a highlight.
- The gate stands where it happened, in both kinds of clip.
- The main highlight is always part of the clip, unless it has no visible place.
- No false fastest kilometre through GPS jumps.
- The same activity always shows the same highlights.
- No Flowline appears in the light ride.

## Validation

- `npx vitest run src/highlights.test.ts`, the DB-backed activity tests, `StazaTests`.
- A list of what is celebrated in each real recording at hand.

Results on 2026-12-25:

- All iOS tests pass (243). The server and web unit tests pass (558 and 346), also the DB-backed tests in `src/persistence` except
  "builds a read-only Progress dashboard", which fails on `main` as well.
- Six recordings and three imported rides get plausible highlights. Two of the rides have no heights, so no climbs.
- Simulator, 137 km ride, both clips: gates "25 km" and "100 km" with their names, final picture with the main highlight. Gold and
  Aurora were looked at; Neon and Ember with the new gate were not.
- Not checked: a run or hike in the scene, and the speed on a real iPhone.
