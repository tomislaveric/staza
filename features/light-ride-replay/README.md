# light-ride-replay

Light ride: a full-screen ride through the real city that lights up behind the rider (iOS first).

**Status:** full ride, highlights and sharing as a video work on branch `light-ride-replay`. Not merged, not
measured on an iPhone yet.

> Since 2026-12-25 the gates belong to [personal highlights](../personal-highlights/README.md) instead of Flowlines.

## Goal

A replay people want to share. The first picture has to stop someone who does not ride a bike,
without sound and without knowing what XP is. It is the first of three parts of the cinematic
replay; the other two build on the same scene:

1. **Light** (this feature): the city wakes up behind the rider.
2. **Fold**: the map bends into the sky and closes to a small planet at the end.
3. **Earlier selves**: past rides on the same Flowline start next to today's rider.

## Scope

- iOS, opened from Activity Detail → Replay with "Light up the ride". Today's replay stays as it is.
- **Full ride**: the whole ride in at most 60 seconds, ending with the whole ride in view.
- **Highlights**: a short ride (about 15 to 30 seconds) made only of the best Flowlines and collectibles.
- Flowlines and collectibles are staged as light inside the scene, in every style.
- Four light styles to choose from: Gold, Neon, Aurora, Ember.
- Share it as a video, with the Staza brand in it.

Not in scope yet: unlocking styles, a permanently lit region, own video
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

- **Length and pacing** (agreed 2026-12-25): the full ride lasts 60 seconds at most. The camera flies high
  and fast between moments and dives down for each one. A camera that stays low would show 107 km in
  about 9 minutes, or as a blur in one. Rejected: 3 to 4 minutes, mostly low over the streets.
- **Highlights replace the old 14-second stretch.** Up to four moments, each its own shot, joined by a
  short dip into the dark instead of a flight. New Flowlines and new finds take turns, so both show.

### How the moments look

- **Flowline** (about 5 s): dive to a gate of light with "GO" ("LOS" in German) and the Flowline's name,
  a very short standstill, then a wave of light runs through the whole quarter and the rider shoots
  through. The Flowline stays brighter than the rest of the route.
- **Collectible** (about 3 s): its shape (peak, pass, castle, viewpoint, waterfall, or a star for other
  places) stands ahead as dim points of light. It ignites as the rider passes, part of its light flows
  into the rider, and its name glows briefly. Text is part of the scene, not a card.
- **Many moments:** new Flowlines first, then new finds, then repeats. What does not fit into the minute
  still lights up in passing, without slowing down.
- **Few or no moments:** the ride dives into the most built-up places it passes. Nothing is invented.
- **Ending:** every moment shines on the whole ride. North is up and the camera looks almost straight down, so
  people recognise the shape from maps. The turn takes the short way round.
- Moments inside the private zones are left out. Reduce Motion keeps the calm view from above.

### How it works

- `LightRideRoute` holds every stretch outside the private zones on one distance axis, with the time
  of each point, so a moment is found by its time and not by its place (a ride can pass twice).
- `LightField` covers the whole ride as `rgba16Unorm`, scaled to the ride's length. Half floats
  were too coarse (64 m at 100 km). It stores the first and the closest pass of each place.
- Vertices are drawn relative to the camera, so Float metres stay exact far from the origin.
- `LightRideStream` loads the z14 tiles the camera is about to see and drops the ones behind. The
  clock waits when a tile is late, so a frame depends on its clip time only.
- `LightRideOverview` is the coarse level for the final view: main roads, water and towns.

### Sharing (agreed 2026-12-25)

- **Flow:** a share button in the light ride makes a video of the selected clip (full ride or highlights) in the
  selected style, shows progress with Cancel, and opens the iPhone share sheet.
- **Format:** upright 1080 × 1920, 60 frames per second, no sound. HEVC, what the iPhone camera records by
  default, at about 8 Mbit/s: a third of the size of the first test clips.
- **Brand, only in the shared video:** a small logo top left during the ride, and a closing picture with the ride's
  name, distance, large logo and "staza.world". Rejected: closing picture only (whoever stops early never sees
  Staza), and a logo in the app itself.
- **Map credits** stay in the picture from the first to the last frame, on a dark strip.
- **Home address, only in the shared video:** with 500 m hidden around home, both visible ends lie on a circle with
  the home in its middle. In a shared video the hidden circle is therefore centred on a fixed 500 m grid square instead
  and has a radius of about 850 m, so at least 500 m stay hidden and the middle only tells the square. Every
  ride from the same home gets the same circle; a random one could be averaged out over several videos. Decided by
  the user: the app itself keeps today's 500 m, so a screen recording still shows them.
- **For all rides, Strava imports included** (decided by the user, 2026-12-25; replaces "FIT/GPX files only"). No check of
  where a ride came from.
- **How:** `LightRideExporter` runs the same renderer frame by frame, waits for the map tiles of each frame, and
  draws logo, texts and credits (`LightRideBranding`) over it. It builds its own scene, because route, light and
  moments depend on the hidden area. The app has to stay open; when it goes to the background, the export stops and
  can be started again. Finished videos are kept until the light ride closes (`LightRideShare`), so sending one to a
  second app takes no second wait.

## Sources of rides

Decision by the user, 2026-12-25: Strava's terms no longer limit this feature. Everything, including the video
export, works with rides from any source. Strava is used for now because it is simple; the plan is to move to Garmin,
Polar, Coros and others, each as its own feature.

## Implementation plan

1. [x] Scene, wave, four styles, entry in Activity Detail.
2. [x] Full ride and highlights:
   1. [x] `LightRideRoute` (all stretches, times), `LightField` (whole ride). Tests: private zones on a ride
      with a pass near home, second pass, 100 km precision.
   2. [x] `LightRideMoment` and `LightRideTimeline` (shots, speeds, camera). Tests: never over 60 s, never
      backwards, slow at staged moments, highlights only contain moments, no moments still works.
   3. [x] `LightRideStream` and `LightRideOverview`. Tests: every tile near the camera is planned, few tiles at
      a time on 100 km, a failed tile does not stop the ride.
   4. [x] Gate, wave, light shapes and names (`LightRideShapes`, `LightRideLabels`, shaders).
   5. [x] Choice "Full ride" / "Highlights" in `LightRideView`, English and German.
   6. [x] Clips of real rides in all styles; check in the simulator.
3. [ ] Measure on a real iPhone; tune. Show it to people who do not ride.
4. [x] Sharing as a video:
   1. [x] Final view with north up. Tests: rides ending in every direction, smooth turn, whole ride in the picture.
   2. [x] Hidden area for shared videos in `LightRideRoute`. Tests: never less than 500 m, same circle for every ride
      from a place, middle not on the home.
   3. [x] `LightRideBranding` and `LightRideExporter`. Tests: size, length and frame rate of the file, brand and credits
      in the picture, cancelling leaves no file.
   4. [x] Share button, progress, share sheet, English and German.
   5. [x] Check in the simulator; measure export time and file size.
5. [ ] Unlock and remember styles.
6. [ ] Trees for woods.
7. [ ] Fold and planet. All geometry already goes through `toClip` in the shaders.
8. [ ] Earlier selves (needs an endpoint for past tracks per Flowline).

## Acceptance criteria

- The first frame already shows light.
- 60 fps on the oldest supported iPhone in normal use; scene ready within 3 s on Wi-Fi.
- Works in a city, a village and open country.
- A 107 km ride plays completely in 60 seconds or less; memory does not grow with its length.
- Flowlines and collectibles are recognisable without sound, in all four styles.
- No route within 500 m of start or finish; in a shared video the hidden circle is not centred on them.
- The final view has north up in both modes.
- A shared video shows brand and map credits.
- "OpenFreeMap © OpenMapTiles Data from OpenStreetMap" is readable whenever the scene is shown.
- No fast full-screen flashes.

## Validation

- Sharing, measured on a Mac with the exporter of the app and a hardware encoder, tiles already downloaded: 67 km
  full ride (60 s) in 20 s and 60 MB; highlights (23 s) in 8 s and 22 MB. In the simulator the same takes minutes,
  because it only has a software encoder; that says nothing about an iPhone.
- Sharing, checked in the iPhone 18 Pro simulator with a real 107 km FIT import: share button, progress, Cancel (leaves
  no file), 60 s video at 1080 × 1920 and 60 fps (63 MB), share sheet, permission request of "Save Video". WhatsApp,
  Instagram and YouTube are not installed there, so handing the video to them is not checked.
- **Not measured on a real iPhone:** export time, memory and heat while exporting (the simulator app used about 1 GB).
- `LightRideTests`: private zones, moments found by time, light still precise after 100 km, never over 60 seconds
  (2 to 300 km), never backwards, no camera jolts, slow at moments, highlights with and without moments,
  few tiles at a time, a missing tile, triangulation, damaged tiles, every style with gate and find, same
  time gives the same picture, no fast flashes.
- Clips of two real rides (67 and 107 km) with the Flowlines and collectibles of the local catalogue,
  rendered offscreen on a Mac; both modes also played in the iPhone 18 Pro simulator with a real import.
- Measured on a Mac only: 107 km uses 127 city tiles, up to 26 at a time and 133 MB of geometry at most.
  The simulator recording ran at about 55 frames per second. **Not measured: any real iPhone** (frame
  rate, heat, memory, loading time over a mobile network).
