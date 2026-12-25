# new-activity-flow

One simple way from a new activity to its video, to sharing it, and to the lit world.

**Status:** draft of 2026-12-25, waiting for the user's approval. Nothing is built. Concept:
[light-up-your-world](../light-up-your-world/README.md).

## Goal

A new activity arrives by itself, the player watches its video and shares it. Shared videos are how others find Staza, so
sharing is the main action at the end of every video.

## Scope

| Part of this feature | Not part of it |
|---|---|
| The tabs and their names | The content of the Collection (own feature) |
| One overlay for every new activity | The flashlight |
| The end of the video: sharing, style, world | Direct posting through the interfaces of Instagram and others |
| The card for new activities in My World | Garmin, Polar, Coros |
| Shorter manual upload | Android |
| Automatic Strava import and push notification | Importing the whole Strava history |

## The flow

```
Notification ───────────┐
Card in My World ───────┼─► Overlay: (import) → video → end picture ─┬─► Share video
"+" or a shared file ───┘                                            └─► See it in my world
```

### Tabs

| German | English | Content |
|---|---|---|
| Meine Welt | My World | The lit map, "+", the card for new activities. The app starts here |
| Spuren | Trails | All activities; each opens its video |
| Sammlung | Collection | Passes, castles, peaks |
| Profil | Profile | Account, Strava, notifications, settings |

The Collection tab appears together with the collection feature. Until then there are three tabs, not an empty fourth one.

### Notification

- The server imports first and sends the notification only when the activity is ready.
- Text: distance and main highlight, for example "Deine Runde leuchtet: 42 km, dein längster Anstieg". Without a highlight only the
  distance. No place names, because the text is visible on the lock screen.
- A tap opens the video of that activity directly, without the card. This also works when the app was closed. If the player is signed
  out, the video opens after signing in.
- If a video is already open, the tapped one replaces it. While a file is uploading or a video is being made for sharing, it waits
  until that is done.
- While the app is open in the foreground, no banner appears; the card does.

### Starting the app without the notification

- My World opens as always. At the bottom lies a card: "Neue Aktivität · 42 km · Ansehen". The video never starts by itself.
- With several new activities: "3 neue Aktivitäten". A tap opens the newest video and settles the card; the others are in
  Spuren, marked with a dot until they are opened.
- Swiping the card away settles it too. The dots in Spuren stay.
- The new activity already glows on the map behind the card.

### Manual upload

- "+" offers a file or Strava, as today.
- After a file is chosen, or shared to Staza from another app, the upload starts at once in the overlay. The video follows by itself.
- The sport is asked only when the file does not state it.
- A failed upload keeps the file and offers "Try again".

### The video

- It plays once and stops on its last picture: the whole route glowing, with title, highlight and distance. It no longer loops.
- While it plays, only ✕ is visible. A tap on the picture shows the style dots and "Zum Ende", which disappear again after a few
  seconds. A change of style is visible at once and the video keeps playing.
- The end picture shows, from top to bottom: ↻ and ✕, the title block, full or highlights, the style dots, **Video teilen** as the main
  button, "In meiner Welt ansehen" as the second one, and the map credits.
- Choosing a style there recolours the still picture. Choosing full or highlights plays that version from the start.
- "Video teilen" makes the video and opens the iOS share sheet. Afterwards the player is back at the end picture.
- "In meiner Welt ansehen" closes the overlay and shows My World at the new route.
- ✕ goes back to where the player came from.
- The map credits stay visible the whole time, because the map data requires it.
- With "Reduce Motion" the same rules apply to the calmer version that exists today.
- With VoiceOver on, the controls stay visible all the time.

### First start

- The dark, empty world offers "Strava verbinden" and "Datei hochladen".
- Permission for notifications is asked only after Strava is connected, with one sentence on why.
- After connecting, the player picks from the recent activities as today. Everything recorded from then on arrives by itself.

## Decisions

By the user, 2026-12-25:

- The app starts in My World. Collection and Profile are pages of their own.
- The fourth tab lists the activities and is called **Spuren**.
- The server imports before the notification is sent.
- A tap on the notification skips the card.
- The video ends with a button for sharing and one for the world. It does not go to the world by itself and does not loop.
- The style can be changed while the video plays, unless players tend to keep their style.

Proposals that this plan adds, to be corrected by the user:

- **Both for the style:** a new activity gets the style that was chosen last, which the server already does. So most
  players have nothing to choose. Whoever wants to can still change it during the video with one tap, and at the end before sharing.
- The English name "Trails", in the sense of trails of light.
- The card for several activities, the dots in Spuren, and everything under "First start".

## Approaches

**Is an activity new?**

1. *The server remembers when an activity was first opened (chosen).* Card and dots are right after a reinstall and on a second device.
2. *The app remembers it.* Less to build, but after a reinstall everything would be new again.

**How does an activity reach the server?**

1. *Strava reports it (chosen).* Fast and few requests. Needs a publicly reachable address, so it cannot be tried on localhost without
   a stand-in.
2. *The server asks regularly.* Works everywhere, but arrives late and uses up Strava's request limits.
3. *The app asks when it starts.* No server work, but no notification either, so the goal is missed.

**How is the overlay built?**

1. *One overlay with the phases import, video and end (chosen).* All ways in lead to it, so they cannot drift apart.
2. *Keep today's sheet for the upload followed by a separate video screen.* Less change, but two transitions and two places to maintain.

## Implementation plan

Two stages. The first is useful alone.

### Stage 1: the flow in the app

1. [ ] Server: `activities.opened_at`; the activity list returns whether an activity was opened; `POST /api/activities/:id/opened`,
   idempotent and only for the player's own activities. New migration, appended.
2. [ ] iOS video: `LightRideClock` stops at the end instead of starting over, with a restart for ↻ and for a new mode.
   `LightRideStream` no longer loads the beginning again near the end. Drawing pauses on the end picture and
   continues for a change of style.
3. [ ] iOS video: controls hidden while playing, tap to show them, end picture with the two buttons.
4. [ ] iOS overlay: one route in `AppContainer` (a file or an activity id) replaces `pendingImport`, `importedRide` and the hand-over
   between sheet and full screen in `AppShellView`. It opens an activity by id, without needing a list item.
5. [ ] iOS upload: starts at once; asks for the sport only when `inspect` returns none. Today a missing sport is silently taken as
   cycling.
6. [ ] iOS: "Spuren" with dots, the card in My World, strings in English and German.

### Stage 2: arriving by itself

7. [ ] Server: receive Strava's reports of new activities. Answer at once, store the report, import afterwards with retries. The
   athlete id finds the player; several players with the same athlete each get the activity. Check every report by fetching the
   activity with the player's own token, never trust its content. Read Strava's current documentation before building.
8. [ ] Server: import one activity by its id instead of only from the recent list. Skip activities without a route. Repeated reports
   create no second activity.
9. [ ] Server: store device tokens per session, remove them on sign-out, account deletion and when Apple rejects them; send through
   APNs once per activity, only for activities that arrived by themselves.
10. [ ] iOS: push capability, permission after connecting Strava, tap opens the overlay route, setting in Profile.
11. [ ] Update tabs and import in `light-up-your-world`.

Needed from the user for stage 2: a push key from the Apple developer account, and one Strava registration each for DEV and PROD.

## Acceptance criteria

- From a tap on the notification to the running video there is no further tap, also when the app was closed.
- Choosing a file is the last step before the video, when the file states its sport.
- The video stops at the end; sharing is the most prominent button there.
- A new activity appears in the last chosen style. During the video the style can be changed with two taps.
- An activity that was opened or swiped away does not come back as a card, also after a reinstall.
- Without permission for notifications nothing is lost: the card shows what is new.
- The same Strava activity is never imported or announced twice.

## Validation

- Server tests: opened state only for the own player, reports that repeat, are forged, belong to unknown athletes or have no route,
  tokens after sign-out and deletion.
- iOS tests: the clock stops and restarts; the overlay's phases for each way in; several shares in a row; a notification while a
  video or an upload is open; the card with none, one and several activities.
- By hand in the simulator: empty account, upload with and without sport, failed upload, several new activities.
- On a real iPhone: notification with the app closed, sharing to at least Instagram and WhatsApp.
