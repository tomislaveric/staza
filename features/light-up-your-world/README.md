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
| **My World** ("Meine Welt") | Everything the player has lit, visited places as glowing shapes, new activities, and the flashlight |
| **Trails** ("Spuren") | All activities; each opens its light ride, where the style is chosen and the video is shared |
| **Collection** ("Sammlung") | Passes, castles, peaks and other places: visited ones glow, detected ones are outlines |
| **Profile** ("Profil") | Account, connections (Strava, later Garmin and others) and settings |

The app starts in My World. The tab of the Collection appears together with its feature.

**The loop:** an activity arrives → watch the video and choose a style → **share the video** → the area glows in the
world → point the flashlight at a dark area → go there. The way from arriving to sharing:
[new-activity-flow](../new-activity-flow/README.md).

## Places

A place (collectible) is always in one of three states:

| State | How it gets there | What the player sees |
|---|---|---|
| **Undiscovered** | – | Nothing |
| **Detected** | Flashlight | A faint outline: shape, rough distance, height for passes. No name |
| **Visited** | An activity passes it | Full light in the style of that activity, with name, date and the activity |

- "Visited" still comes only from persisted collection events, never from being near on the map.
- In the light ride a visited place ignites as today. One that was detected before may ignite in a bigger way.

## Personal highlights

Every animation has a highlight that belongs to this player and this activity. It gets the gate of light that Flowlines have
today, at the exact spot where it happened. It works for cycling, running and hiking, in every country and without a
catalogue.

| Kind | Examples |
|---|---|
| **Milestone** | "Your 100th kilometre on foot", the first pass, the 50th activity |
| **Personal record** | Longest activity, highest point, fastest kilometre so far |
| **Best of this activity** | Longest stretch without a stop, fastest kilometre, longest climb, best descent |

- One highlight is the main one and is celebrated in a big way. Order: milestone, record, best of this activity.
- Visited places keep their own moments next to it.
- Nothing is invented. A "best of this activity" exists almost always, so hardly any video is without a highlight.

## Flashlight

- Hold a finger on a dark part of the world and move the beam. For a few seconds roads and outlines of places appear.
- When it goes out, detected places keep a faint glimmer as an outline. Everything else is dark again.
- It is charged by distance travelled.
- "Open in Maps" on a detected place leads there. Staza plans no route.

## Decisions

Decided by the user, 2026-12-25:

- **Mobile only.** iOS first, Android later. The web app is removed.
- **Free for everyone.** Videos, world and discovering cost nothing.
- **Collectibles and passes stay.** What the player has visited can be looked up.
- **Personal highlights** from the activity itself are the high points of every animation: longest stretch without a stop,
  fastest kilometre, longest climb or best descent, and milestones such as the 100th kilometre on foot.
- **Flowlines go completely**, including map, catalogue and import. Personal highlights take over the gate, so there is only one
  kind of high point to explain and to build. Until those exist, Flowlines stay in the video.
- **A flashlight** that shows dark places for a short time, so the player can see whether a visit is worth it.
- **After the flashlight goes out, detected places keep glimmering as outlines**; the rest turns dark again.

## Proposals, not confirmed one by one

Part of the concept the user asked to write down. Numbers are starting values, to be tuned by trying them out.

- **Good running routes** are left open. They could later come from where many players like to run; that needs enough players and
  an answer for privacy.
- **Milestones count per activity type and are celebrated once.** If older activities are imported later, a milestone that was
  already shown does not move.
- **A highlight in the hidden area** around start and finish gets no gate. It is named in the final picture instead.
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
3. Processing: from a file to track, collected places and personal highlights. It stays on the server, because the catalogue is there,
   it is written once for iOS and Android, and it runs while the app is closed.
4. Storage: activities, styles, visited and detected places, charges, purchased styles.
5. Notifications: "Your activity is ready".

The device draws the light ride, the world and the exported video.

- **Automatic import exists only for one's own Garmin account, on DEV and locally.** The job that imports, device tokens
  and push are built. Needed for everyone: receiving notices from Garmin. Strava imports are still started by hand.
- **Undiscovered places never reach the app as a list.** The server answers a use of the flashlight with the places in the beam,
  without names. Otherwise the app would hold all secrets. Today `GET /api/world` returns the full catalogue.
- **The data for personal highlights is there:** track points carry time and position, and height when the source has it. Without height
  there is no climb or descent. Milestones and records need the player's earlier activities, so the server finds them.
- **In the app they fit the existing scene:** a light ride moment already has a place, a length and a name, and a Flowline is one of
  its kinds.
- **Charges are counted on the server**, so that they are the same on every device.

## What goes

Deleted on 2026-12-25 with the agreement of the user, without waiting for a test with real players, because the app is not in
use yet. Details: [remove-old-game](../remove-old-game/README.md).

| Goes | Stays |
|---|---|
| Skill Atlas, XP, levels, quests, badges | Activities, collection events |
| Route planning, Explorations, the routing service | Import and maintenance of the place catalogue |
| Flowlines: map, catalogue, import, detection | Personal highlights |
| GoPro video, HUD rendering, FFmpeg | The light ride and its export on the device |
| Web app | Landing page, passkey and app links |
| Explore map with the full catalogue | The World; flashlight and collection follow |

Account deletion is only in the app now. Google Play also asks for a way to do it on the web, so a small page has to exist
before the Android app is published. The landing page has its own plan:
[neon-landing-page](../neon-landing-page/README.md).

## Implementation plan

Steps 3 to 8 each become their own feature with their own plan.

1. [ ] Light ride: finish `light-ride-replay`, including the measurement on a real iPhone.
2. [ ] World: finish `lit-world`.
3. [x] Personal highlights: find them on the server, stage them in the light ride ([personal-highlights](../personal-highlights/README.md)).
4. [ ] Collection: visited places as shapes in the world and as an overview.
5. [ ] Flashlight: detected places, charges, beam, glimmer.
6. [ ] New structure of the app with My World, Trails, Collection and Profile. All but the Collection exist.
7. [ ] Automatic import and push, with Garmin instead of Strava (decided by the user, 2026-12-25). Plan:
   [garmin-import](../garmin-import/README.md). Stage 1 (own Garmin account, notifications) is built and checked on a
   simulator. Open: a real iPhone, and Garmin for everyone (stage 2). Apply for access to Garmin's interface early, because
   it needs approval.
8. [ ] Earned and purchased styles.
9. [ ] Test with real players, also with some who do not ride.
10. [x] Delete area by area: web app, GoPro rendering, route planning, quests, Skill Atlas, XP and Flowlines.
11. [ ] Android.

## Acceptance criteria

- A new player understands without explanation: ride, light up, discover.
- From an arriving activity to the lit world there is no detour.
- Every activity with a usable track has a highlight, also a short walk without any place.
- All visited passes can be found in at most two taps.
- The flashlight shows enough to decide on a visit, but no name.
- A detected place is still there after a restart and on another device.
- Everything except additional styles can be used for free.
- After the clean-up the server renders no video and needs no FFmpeg.

## Risks

- **Nothing new on the usual round.** Repainting, getting brighter and the flashlight are the answer; whether that is enough only the
  test shows.
- **A world of many activities.** It has to stay beautiful with hundreds of real ones, not only with three.
- **Wrong highlights.** GPS jumps make false fastest kilometres. Such stretches have to be recognised and left out.
- **Empty regions.** The flashlight is only as good as the catalogue in the place where the player lives.
- **Income.** Whether enough people pay for styles is open.
- **Home address.** The world shows every activity completely. Before it can be shared, home has to be hidden.

## Validation

- Unit tests for highlights: GPS jumps, stops, missing height, very short activities, a milestone across several activities and
  after a later import, a highlight in the hidden area.
- Unit tests for charges (activity types, limit, use without a find) and for the three states of a place.
- A test that the server never returns the name or position of an undiscovered place.
- The flow in the simulator and on a real iPhone, with an empty account and with hundreds of activities.
- Before each deletion: all tests, and the whole flow once by hand.
