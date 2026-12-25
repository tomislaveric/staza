# light-ride-replay

Light ride: a full-screen ride through the real city that lights up behind the rider (iOS first).

**Status:** prototype on branch `light-ride-replay`. Not merged, not measured on an iPhone yet.

## Goal

A replay people want to share. The first picture has to stop someone who does not ride a bike,
without sound and without knowing what XP is. It is the first of three parts of the cinematic
replay; the other two build on the same scene:

1. **Light** (this feature): the city wakes up behind the rider.
2. **Fold**: the map bends into the sky and closes to a small planet at the end.
3. **Earlier selves**: past rides on the same Flowline start next to today's rider.

## Scope

- iOS, opened from Activity Detail → Replay with "Light up the ride". Today's replay stays as it is.
- One stretch of up to 2.8 km, 14 seconds, then a view of the whole stretch with title and distance.
- Four light styles to choose from: Gold, Neon, Aurora, Ember.

Not in scope yet: video export and sharing, unlocking styles, a permanently lit region, own video
at collection points, sound and haptics, Web and Android.

## Decisions

- **Own Metal scene, MapLibre stays for normal maps.** MapLibre Native's custom layers can only add
  geometry. They cannot light or bend the base map. RealityKit's needed parts start at iOS 18
  (the app supports 17), and a web renderer puts performance and video export at risk.
- **Same map data.** Buildings with heights, roads, water and parks come from the vector tiles named
  in the served map style (`/api/world/basemap`), so the provider stays a server setting.
- **One clock.** `LightRideRenderer` draws a clip time into any texture and `LightRideTimeline` is a
  pure function of time. Screen, tests and a later video export use the same code.
- **The wave is a field.** `LightField` stores when light arrives at each place and how far it is from
  the route. Shaders sample it, so a new effect needs no new geometry.
- **Styles are data plus one effect branch** (`LightStyle`). Later unlocks only decide which ones are
  offered; ideas: Neon at a level, Aurora for a night ride, Ember for a mountain pass.
- **Privacy:** nothing within 500 m of the start or finish is used as route, also when the ride
  passes there again later.
- **Reduce Motion:** the camera stays above; no flight.
- **Shaders are compiled at run time** from a Swift string because the Metal Toolchain is a separate
  Xcode download. Before release: move them to a `.metal` file.

## Sources of rides

Strava import stays in the app. Strava's API policy (sections 5.7, 6.2; read 2026-12-25) limits storing
its data to 7 days and restricts passing it on. Until that is cleared with Strava, everything that
stores or shares (video export, earlier selves, permanently lit region) uses rides from FIT/GPX
files only. The Garmin Connect Developer Program delivers FIT files by push and is planned as its
own feature.

## Implementation plan

1. [x] Scene, wave, four styles, entry in Activity Detail.
2. [ ] Measure on a real iPhone; tune. Show it to people who do not ride.
3. [ ] Video export: 1080 × 1920, 60 fps, with map credits in the picture.
4. [ ] Unlock and remember styles.
5. [ ] Pick a better stretch (built-up area, not only finds and Flowlines); trees for woods.
6. [ ] Fold and planet. All geometry already goes through `toClip` in the shaders.
7. [ ] Earlier selves (needs an endpoint for past tracks per Flowline).

## Acceptance criteria

- The first frame already shows light.
- 60 fps on the oldest supported iPhone in normal use; scene ready within 3 s on Wi-Fi.
- Works in a city, a village and open country.
- No route within 500 m of start or finish.
- "OpenFreeMap © OpenMapTiles Data from OpenStreetMap" is readable whenever the scene is shown.
- No fast full-screen flashes.

## Validation

- `LightRideTests`: private zones, choice of stretch, arrival of the light, triangulation, tile
  decoding with damaged input, clip timing, every style renders without GPU errors.
- Stills of three real rides (city, village, riverside) in all styles, rendered offscreen on a Mac.
