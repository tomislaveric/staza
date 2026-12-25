# neon-look

Brand and screens get the look of the video: light in the dark.

**Status:** design approved by the user on 2026-12-25, built on the branch `neon-look`. Open: the run on a real iPhone.
Concept: [light-up-your-world](../light-up-your-world/README.md).

## Goal

The video and My World look like neon at night. Trails, Profile and signing in still look like an ordinary dark app with a
lemon-yellow accent. Afterwards Staza looks like one piece, from the icon on the home screen to the shared video.

**The idea: light is the brand.** Gold is Staza. The colour of a trail belongs to the activity.

## Scope

| Part of this feature | Not part of it |
|---|---|
| Colours, buttons, cards and states of the iOS app | The video and My World themselves |
| App icon and logo, also the logo inside the shared video | Landing page (still describes the former game, needs new content first) |
| Signing in and registering | Android |
| Trails, Profile | The Collection and the flashlight |
| Add activity, Strava, upload, card for new activities, passkey and confirmation sheets | New functions, new texts beyond a few labels, a light mode |

## Decisions

Decided by the user, 2026-12-25:

- Trails, Profile, signing in and registering get the look of the video and the world.
- The app icon keeps its shape and becomes glowing gold as in the videos.
- Buttons and icon stay gold. Every trail glows in the style of its video.
- A card in Trails shows the real city around the trail: first the glowing line at once, then the real picture.
- Strava stays for testing only, automatic import is put off, because Garmin is the goal. So the Strava screen gets the new
  colours and shapes and nothing more.

Confirmed by the user with this document, 2026-12-25:

- **Restraint:** only a trail glows, and the one main button of a screen. Text, lists, settings and destructive actions never do.
- Signing in and registering share one background: a dark city through which a trail of light runs once.
- That city is drawn with our own technique, but not from rides of the user or of any player.
- Profile: the player's trails glow at the top with the total distance, below is a calm list. New with this document: as a wall of
  small trails, see below.
- Small screens get colours and shapes, no effects of their own.

## The look

### Gold

- Today the accent is a flat lemon yellow (`#F5C823`). In the video, gold is light: nearly white inside, amber around it.
- Three tokens replace the one yellow: **core** (nearly white, `#FFF6E0`), **gold** (`#FFBE4D`, the accent for buttons, links and
  selection) and **glow** (amber, `#FF9A1F`, only as a soft shine). They are starting values, tuned next to a real video in the Gold style.
- Text on gold stays dark. Every text keeps a contrast of at least 4.5:1.
- Background and surfaces become a little darker and more neutral, so that light stands out. Red for danger and green for success stay.

### Glow

One shared way to draw a glowing line (halo, colour, bright core) for logo, trail lines and Profile, with the colours of a
`LightStyle`. It is drawn once and does not pulse. The main button gets a soft amber shine around it, not inside.

### Icon and logo

- Same S with its two ends. The line becomes a neon tube: bright core, gold, amber halo on near-black. The upper end, the head of
  the trail, is the brighter one.
- At small sizes (Settings, notifications) the S must still be sharp, so the halo stays narrow. Checked at 180, 120, 87, 60 and 40 pixels.
- iOS also gets the dark and the tinted variant of the icon.
- The same mark appears on the sign-in screen and as the logo inside the shared video. There the distance on the closing picture
  also changes from yellow to the new gold. The video changes in nothing else.

## Screens

### Signing in and registering

```
┌──────────────────────┐
│   dark city, seen    │
│   from above, a      │
│   trail runs through │
│                      │
│ S Staza              │
│ Geh raus und         │
│ erleuchte deine Welt.│
│ (  Mit Passkey …   ) │ ← glows; later the button of the current step
│ E-Mail  [Code senden]│
│ Neu bei Staza? …     │
└──────────────────────┘
```

- The trail runs once, about three seconds, and lights the houses along it. Then the picture stands still. It does not start again when switching
  between signing in and registering or while typing.
- With Reduce Motion the finished picture is there at once.
- The background ships with the app: no network, no waiting. It uses a neutral route through a public part of a city.
- Only the button of the current step glows: the passkey first, "verify" once a code was sent.
- Texts and steps stay. Text and fields lie on a dark gradient and stay readable, also with the keyboard open and the largest text size;
  then the picture makes room.
- The sheet for a passkey after registering and the confirmation sheet get the colours, no picture.

### Trails

```
┌──────────────────────┐
│ ● So. 20. Sept.      │
│   ~~ real city,      │
│   ~~ trail in its    │
│   ~~ own style       │
│ 107,1 km  5h 20min   │
└──────────────────────┘
```

- The picture fills the card. Date, title, distance and time lie on it, over a dark gradient, never over the brightest part of the trail.
- It is the **closing picture of the video** in the format of the card: the whole trail, only this activity, without the texts and buttons.
  The video already draws long rides with main roads and the lights of the towns, and its light grows with the length of the ride. Like the video on the
  screen it leaves out the hidden stretch around start and finish.
- **First the line, then the picture:** the glowing line needs no map data and is there with the list. The picture fades in behind it when
  ready. Without a network the line stays. Nothing jumps, because both are seen from the same place.
- Pictures are kept on the device, so the second time they are there at once. A new style gives a new picture.
- Whoever watches a video has the picture afterwards without extra work. Other pictures are made one at a time, for the cards on the screen.
- The list itself needs a network when the app starts, as today. If it fails then, the usual error with "try again" appears.
- An activity without a usable track shows a card without a picture.
- The dot for unopened trails, the totals above the list, the order and what a tap does stay as they are.

### Profile

- At the top a **wall of trails**: the newest ones, up to 24, each small and equally large, as a glowing line in its own style. Below it the total
  distance as the big number, and in small the number of activities and visited places. Lines only, no city.
- Not on one common map: a holiday far away would shrink every trail to a dot, and the map is one tab away in My World.
- Name and email are small below. The round initials go.
- Then a calm list: passkeys, data, signing out, development. Icons are grey instead of tinted; only danger is red.
- Without an activity: a dark area with one line that invites to add the first activity.

### Everything else

- **Empty and error states:** same layout, new colours. The icon stands without its tinted circle.
- **Loading:** the ring in gold stays the system's.
- **Card for new activities:** the glowing line of the newest one in its style on the left, text and button as now.
- **Upload, add activity, Strava:** new tokens only. Strava's own name and marks are not recoloured.
- **"+" in My World:** its sign no longer grows over its circle at the largest text size.

## Constraints

- The pictures show the area around home. They are only for the player: they stay in the app's cache, are not backed up, and are
  deleted on sign-out and on account deletion. They are never uploaded or shared.
- Wherever map data is visible, "OpenFreeMap © OpenMapTiles Data from OpenStreetMap" is readable: once on the sign-in screen and once
  in Trails, not on every card.
- Everything is drawn on the device. The server renders nothing. It already returns simplified tracks with styles
  (`GET /api/world/lit`) for the lines, and the activity itself for the picture, so no change to the server is expected.
- Drawing pictures never blocks scrolling and stops for cards that have left the screen. Video and My World have priority.
- Reduce Motion, VoiceOver, Dynamic Type up to the largest size, English and German as before. Pictures are decoration for VoiceOver.
- iOS 17 and later. No new dependency.

## Approaches

**How a card gets its picture:**

1. *Real city, line first (chosen by the user).* Drawn by the video (`LightRideOverview`, `LightRideRenderer`) as its closing picture. Every card is
   a picture of its own and looks like the video. Costs the full track and map data for each activity, a cache and care with many cards.
   The renderer of My World was the first idea and is lighter. But it draws houses only close up, and its light is 820 m wide at every
   distance, so a ride of 100 km would be a line on black. It remains the way out for short rides if the first one is too slow.
2. *Only the glowing line.* At once and simple, but more like a symbol, and short rounds look alike.
3. *Pictures from the server.* Against the decision that the device draws, and the server would keep pictures of home areas.

**How the colours change:** in the shared tokens and components, not screen by screen. All screens already use them, so the
app never shows two styles for long, and Trails, Profile and signing in are then the only screens with work of their own.

## Order and risk

1. Try the cards first with real rides: look, time per picture and scrolling with 100 activities on a real iPhone. If pictures cannot be
   made without stutter, the user decides again with real pictures in front of them.
2. Tokens, glow, button, icon and logo.
3. Trails. 4. Signing in. 5. Profile. 6. The rest.

The user sees pictures of the icon and of every changed main screen before the feature is finished.

## Implementation plan

**Architecture:** a card shows two layers seen from the same camera: a line drawn by SwiftUI from the simplified track of
`GET /api/world/lit`, and behind it a picture that `LightRideRenderer` draws offscreen from the activity itself. One store in
`AppContainer` owns tracks, queue and cache for Trails, Profile and the card for new activities. All other changes sit in tokens and
components.

**Rules for every task:** iOS 17, no new dependency, no server change, strings in English and German, tokens instead of literal
values. The picture of the video stays as it is, except logo and distance in the shared one. Tests first; the whole suite passes
before each commit. Private rides and pictures of them never get into the repository.

```bash
cd ios && xcodebuild test -project Staza.xcodeproj -scheme Staza -destination 'platform=iOS Simulator,name=iPhone 18 Pro'
```

### What can go wrong

1. The player signs out while a picture is being made: it must not be written afterwards (task 1).
2. The style changes while the picture of the old style is being made: the old one must not appear (task 1).
3. A track that is tiny, only north-south, or lies completely in the hidden area (task 1).
4. The largest text size: the text grows, the trail must not end up under it (task 4).
5. `GET /api/world/lit` fails but the list loads: cards without line, no error, next load tries again (task 1).

### Task 1: the picture of a trail

Files in `ios/Staza/Features/Activities/TrailPicture/`, tests in `ios/StazaTests/TrailPictureTests.swift`.

- [x] `TrailCamera.swift`: `TrailFraming` (aspect of the picture and the box the trail has to fit into, one for the card and one for small tiles) and `TrailCamera`, the
  camera of the final view for a route and a framing, which maps places to the picture. Tests: a long, a tiny and a north-south track lie
  inside the box and touch it on one axis; north is up.
- [x] `LightRideRenderer.encode(... framing:)`: draws the end of a clip through that camera. Without a framing nothing changes. The compiled
  shaders are shared by all renderers, because compiling them for each picture is the largest cost. `LightRideTilePlan` for the end only.
- [x] `TrailTrack.swift`: id, style, fingerprint and line of one activity from `LitWorldResponse.Activity`, with the hidden stretch cut off by
  `LightRideRoute`. Tests: nothing within 500 m of start and finish; nil for a missing or too short track; key changes with style and track.
- [x] `TrailPictureMaker.swift`: activity and style to a picture, off the main thread, stops when cancelled.
- [x] `TrailPictureCache.swift`: files in the caches folder, named by a hash of the key, not backed up, limited by size, oldest use first out.
  Tests: kept, found, limited, cleared; a write that started before clearing leaves nothing.
- [x] `TrailPictures.swift` (`@MainActor @Observable`, in `AppContainer`): `load()` for the tracks, `picture(for:)` one at a time, waits while a
  video is open, `forget()` from `AuthState.onSignedOut`. Tests: one at a time, cancelled ones are skipped, forget.
- [x] A finished video hands its closing picture over, so its card needs no work of its own.
- [x] Measure time per picture, memory and size of the files with the sample rides and look at the pictures. Results go below.
- [ ] Scrolling with 100 activities on a real iPhone. **If it stutters, stop and let the user decide.**

### Task 2: tokens, glow and button

- [x] `Tokens.swift`: `core`, `accent` (gold), `glow`; darker, more neutral canvas and surfaces. `AccentColor`. Test: every text colour has 4.5:1 on
  every surface, dark text on gold as well.
- [x] `DesignSystem/GlowLine.swift`: `GlowLine(path, style, width)` draws halo, colour and core once in a `Canvas`. Used by cards and Profile; icon and
  logo are pictures.
- [x] Main button: amber shine around it, none when disabled or `glows: false`.

### Task 3: icon and logo

- [x] `ios/design/render-brand.py` draws `AppIcon` (normal, dark, tinted) and `StazaLogo` from the same S. Checked at 180, 120, 87, 60 and 40 pixels.
- [x] The S as neon tube (`StazaMark`) for the sign-in screen instead of the drawn `StazaTrailMark`; new logo and gold distance in `LightRideBranding`.

### Task 4: Trails

- [x] `TrailCard`: date with dot, room for the trail, title, distance and time. The picture belongs to the room, so larger text makes the card
  taller and never covers the trail. The picture fades in, at once with Reduce Motion.
- [x] Map credits once, under the totals: at the end of 100 activities nobody would see them. Totals, order, tap and dot stay.

### Task 5: signing in

- [x] A short film (about three seconds, HEVC, plus its last picture), made with the light ride and an invented route along public roads. The test
  target holds the tool that makes it, so it can be made again.
- [x] `AuthBackdrop`: plays once per appearance of the screen, last picture with Reduce Motion, makes room for keyboard and large text, credits.
- [x] Only the button of the current step glows.

### Task 6: Profile

- [x] `TrailWall`: up to 24 newest trails as lines, each fitted into an equal cell. Total distance large, activities and places small, then name and
  email. Grey icons, only danger is red. Empty state with one line that leads to adding an activity.

### Task 7: the rest

- [x] Empty and error states without the circle; card for new activities with the line of the newest; "+" in My World no longer grows over its
  circle; upload, add activity, Strava, passkey and confirmation sheets use the tokens only.

### Task 8: validation and finish

- [x] The list under Validation except for the iPhone; pictures of every changed screen and the icon for the user; one independent review of the branch; documents.

### Results

Measured on 2026-12-25 with a release build in the simulator on a Mac, seven rides of 6 to 168 km:

| | Result |
|---|---|
| Picture, map data not yet on the device | 0.28 to 1.41 s |
| Picture, map data already there | 0.17 to 0.59 s |
| Memory while drawing | from about 44 MB to a peak of 50 to 91 MB |
| File | 52 to 254 kB, written in 0.06 to 0.13 s |
| Scrolling through 100 activities | about 2,100 pictures of the screen, 3 late, the longest 64 ms |
| Memory while scrolling through them | from 65 MB to at most 129 MB |

A real iPhone has not been measured yet. The test for it scrolls by itself through 100 invented activities and prints late pictures and memory; the
number is how many seconds one may scroll by hand afterwards. It installs a test build over the Staza app on the iPhone:

```bash
cd ios && TEST_RUNNER_TRAIL_SCROLL=60 xcodebuild test -project Staza.xcodeproj -scheme Staza -configuration Release \
  ENABLE_TESTABILITY=YES DEVELOPMENT_TEAM=<team> -destination 'platform=iOS,name=<iPhone>' \
  -only-testing:StazaTests/TrailScrollTests
```

The film of the sign-in screen is made by `SignInFilmTests`, which also describes how. Its route is invented and draws the S on public
streets in the middle of Berlin. The boxes with accounts for developers lie below the first screen.

## Left to the builder

Exact colours within the look above, sizes and spacing, how the line and the picture are layered, the form of the cache and its limit,
whether the background of signing in is a prepared picture with a drawn trail or a short prepared film, and the tests.

## Acceptance criteria

- Put side by side, icon, sign-in, Trails, Profile and the last picture of a video look like one app.
- No lemon yellow is left in the iOS app, the icon or the shared video.
- Every trail in Trails has the colour of its video. After choosing another style, the card follows.
- The line of a card is visible together with its text; the picture needs no tap. If the network goes away while the list is open, lines and kept
  pictures stay and no error appears.
- The list scrolls without visible stutter with 100 activities on a real iPhone.
- At most one button glows on a screen.
- After signing out, no picture of the former player is left on the device.
- The icon is recognisable at 40 pixels.

## Validation

- Unit tests: view that holds a whole track (long, tiny, only north-south), key of a kept picture changes with style and track, deletion on
  sign-out, no picture for a missing track, contrast of the tokens.
- By hand in the simulator in English and German: empty account, many activities, no network, largest text, Reduce Motion.
- On a real iPhone: scrolling, icon on the home screen, a shared video with the new logo.
- All existing tests pass.
