# light-up-your-world

The new concept for Staza: ride, light up your world, discover what is still dark. A free, mobile-only app.

**Status:** concept agreed with the user on 2026-12-25. Nothing of the collection, the flashlight or the clean-up is
built. The video and the world have their own plans and are being built there:
[light-ride-replay](../light-ride-replay/README.md) and [lit-world](../lit-world/README.md).

## Goal

Everyone who is active outdoors gets something worth showing, for free: an animation of the activity and a world that
glows where they have been. What is still dark makes them want to go there. Shared videos advertise the app.

This replaces the game of skill tree, XP, levels and quests, which has to be explained before it is fun, and makes the
server and the clients much simpler.

## The app

| Area | What it shows |
|---|---|
| **World** | Everything the player has lit, visited places as glowing shapes, and the flashlight |
| **Activities** | All activities; each opens its light ride, where the style is chosen and the video is shared |
| **Collection** | Passes, castles, peaks and other places: visited ones glow, detected ones are outlines |

Account, connections (Strava, later Garmin and others) and settings stay reachable, but are not an area of their own.

**The loop:** an activity arrives → watch the video and choose a style → the area glows in the world → point the
flashlight at a dark area → go there.

## Places

A place (collectible) is always in one of three states:

| State | How it gets there | What the player sees |
|---|---|---|
| **Undiscovered** | – | Nothing |
| **Detected** | Flashlight | A faint outline: shape, rough distance, height for passes. No name |
| **Visited** | An activity passes it | Full light in the style of that activity, with name, date and the activity |

- "Visited" still comes only from persisted collection events, never from being near on the map.
- In the light ride a visited place ignites as today. One that was detected before may ignite in a bigger way.

## Flashlight

- Hold a finger on a dark part of the world and move the beam. For a few seconds roads and outlines of places appear.
- When it goes out, detected places keep a faint glimmer as an outline. Everything else is dark again.
- It is charged by distance travelled.
- "Open in Maps" on a detected place leads there. Staza plans no route.

## Decisions

Decided by the user, 2026-12-25:

- **Mobile only.** iOS first, Android later. The web app is removed.
- **Free for everyone.** Videos, world and discovering cost nothing.
- **Collectibles, passes and Flowlines stay.** What the player has visited can be looked up.
- **A flashlight** that shows dark places for a short time, so the player can see whether a visit is worth it.
- **After the flashlight goes out, detected places keep glimmering as outlines**; the rest turns dark again.

## Proposals, not confirmed one by one

Part of the concept the user asked to write down. Numbers are starting values, to be tuned by trying them out.

- **Charging by distance only, not by XP**, so no second points system remains: one charge per 40 km by bike or 10 km on
  foot, at most three stored. New players start with one.
- **One use** lasts about 10 seconds. If the beam finds nothing, the charge is not used up.
- **Charges are never sold.** Money buys looks, never progress.
- **Detected places do not expire.** They also appear in the collection, which makes it a wish list.
- **Styles** are the only thing to earn or buy. Gold is free and must look great, because it is what shared videos
  show. Some styles are earned by riding, for example Ember with the first pass. Prices and the list are open.
- **Colour is taste, brightness is meaning:** the newest activity decides the colour of an area, more activities make it
  brighter. The first half is also a proposal in `lit-world`.
- **The style of an old activity can be changed later.**

## Architecture

The server no longer renders anything. It has five jobs:

1. Account: sign-in, export, deletion.
2. Import: file upload, Strava, later Garmin and others.
3. Processing: from a file to track, collected places and Flowlines. It stays on the server, because the catalogue is there,
   it is written once for iOS and Android, and it runs while the app is closed.
4. Storage: activities, styles, visited and detected places, charges, purchased styles.
5. Notifications: "Your activity is ready".

The device draws the light ride, the world and the exported video.

- **Automatic import does not exist yet.** Strava imports are started by hand today, and there is no endpoint for push.
  Needed: receiving notices from the provider, a job that imports, device tokens and push.
- **Undiscovered places never reach the app as a list.** The server answers a use of the flashlight with the places in the beam,
  without names. Otherwise the app would hold all secrets. Today `GET /api/world` returns the full catalogue.
- **Charges are counted on the server**, so that they are the same on every device.

## What goes

Hide first, delete only after the new flow has been tested with real players and the user has agreed.

| Goes | Stays |
|---|---|
| Skill Atlas, XP, levels, quests, badges | Activities, collection events, Flowline runs |
| Route planning, Explorations, the routing service | Import and maintenance of the place catalogue and Flowlines |
| GoPro video, HUD rendering, FFmpeg | The light ride and its export on the device |
| Web app | Landing page, legal pages, account deletion on the web, sign-in and app links |
| Explore map with the full catalogue | The World with flashlight and collection |

Roughly 8,000 of 23,000 lines of server code belong to the left column, plus about 10,000 lines of web app. This is counted by
folder and file, not by dependency; before each deletion, check what the remaining parts still use.

`lit-world` keeps the Explore map in its tab for now. It disappears only when the flashlight and the collection are there;
until then the map gives away what the flashlight is meant to reveal.

## Implementation plan

Steps 3 to 7 each become their own feature with their own plan.

1. [ ] Light ride: finish `light-ride-replay`, including the measurement on a real iPhone.
2. [ ] World: finish `lit-world`.
3. [ ] Collection: visited places as shapes in the world and as an overview.
4. [ ] Flashlight: detected places, charges, beam, glimmer.
5. [ ] New structure of the app with World, Activities and Collection; old areas hidden.
6. [ ] Automatic import and push. Apply for access to Garmin's interface early, because it needs approval.
7. [ ] Earned and purchased styles.
8. [ ] Test with real players, also with some who do not ride.
9. [ ] Delete area by area: web app, GoPro rendering, route planning, quests, Skill Atlas and XP.
10. [ ] Android.

## Acceptance criteria

- A new player understands without explanation: ride, light up, discover.
- From an arriving activity to the lit world there is no detour.
- All visited passes can be found in at most two taps.
- The flashlight shows enough to decide on a visit, but no name.
- A detected place is still there after a restart and on another device.
- Everything except additional styles can be used for free.
- After the clean-up the server renders no video and needs no FFmpeg.

## Risks

- **Nothing new on the usual round.** Repainting, getting brighter and the flashlight are the answer; whether that is enough only the
  test shows.
- **A world of many activities.** It has to stay beautiful with hundreds of real ones, not only with three.
- **Empty regions.** The flashlight is only as good as the catalogue in the place where the player lives.
- **Income.** Whether enough people pay for styles is open.
- **Home address.** The world shows every activity completely. Before it can be shared, home has to be hidden.

## Validation

- Unit tests for charges (activity types, limit, use without a find) and for the three states of a place.
- A test that the server never returns the name or position of an undiscovered place.
- The flow in the simulator and on a real iPhone, with an empty account and with hundreds of activities.
- Before each deletion: all tests, and the whole flow once by hand.
