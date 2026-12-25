# new-activity-flow

One simple way from a new activity to its video, to sharing it, and to the lit world.

**Status:** flow approved by the user on 2026-12-25. Stage 1 is built for iOS, checked in the
simulator and, for sharing, on a real iPhone. Stage 2 (automatic import, notifications) is put off by the user: Strava stays for
testing only, the goal is Garmin. Concept:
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
- If a video is already open, the tapped one replaces it. While a file is not imported yet or a video is being made for sharing, it
  waits and opens when the player closes the overlay, so no file is lost and the video of the upload is not skipped. A file that
  waits for its sport or has failed counts too: it stays until it is imported or closed with ✕.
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
- A failed upload keeps the file and offers "Try again". A file that cannot be read says so at once, without asking for a sport.
- ✕ during the upload cancels it. If the server had already received the file, the activity appears as a card.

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

Added by this plan and approved with it, 2026-12-25:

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

Two stages. The first is useful alone. Stage 1 is planned in detail here; stage 2 gets its detail when stage 1 is done.

> **For agentic workers:** REQUIRED SUB-SKILL: use superpowers:subagent-driven-development or superpowers:executing-plans to
> implement this plan task by task. Steps use checkboxes for tracking.

**Architecture:** the server remembers per activity whether it was noticed (card) and opened (dot). In the app, one
`ActivityOverlay` in `AppContainer` holds what the full-screen overlay shows; every way in calls `open`. The upload turns into the video
inside the same overlay. The video player stops at its end and can seek.

### Global constraints

- Branch `new-activity-flow` from `main`, no worktree. Commits split per platform: `Server: …`, `iOS new activity: …`, `Docs: …`.
- iOS 17, `@MainActor @Observable`, no Combine. Design tokens instead of literal values.
- Every string in English and German in `Localizable.xcstrings`; keep the file's formatting, so that the diff holds only changed keys.
- Migrations are appended, never edited.
- The map credits are visible whenever the video or the world is.
- Test commands, called **server tests** and **iOS tests** below:

```bash
npx tsc --noEmit && npx vitest run src
TEST_DATABASE_URL=<disposable database> npm run test:persistence
cd ios && xcodebuild test -project Staza.xcodeproj -scheme Staza -destination 'platform=iOS Simulator,name=iPhone 18 Pro'
```

### Review focus

Easy to miss, each covered by a test in the task named:

1. Activities from before the update must not all appear as new (task 1).
2. The card is settled while a newer activity arrives: the newer one stays new (tasks 1 and 4).
3. Going back to the start after the end: the city there was dropped from memory, so the picture waits instead of showing holes (task 2).
4. A second file is shared while the first one uploads: both are imported, none is lost (task 3).
5. The overlay is closed during an upload that the server still finishes: the activity appears as a card (task 3, by hand in task 7).

### Files

| File in `ios/Staza` | Responsibility |
|---|---|
| `Features/NewActivity/ActivityOverlay.swift` (new) | What the overlay shows and what waits |
| `Features/NewActivity/ActivityOverlayView.swift` (new) | Upload phase, then the video, in one place |
| `Features/NewActivity/ActivityImportModel.swift` (was `AddActivityModel.swift`) | Inspect and upload one file |
| `Features/NewActivity/NewActivitiesStore.swift` (new) | Which activities are new, unopened, settled |
| `Features/NewActivity/NewActivityCard.swift` (new) | The card in My World |
| `Features/Activities/LightRide/LightRidePlayer.swift` (new) | `LightRideClock` and the Metal view, moved out of `LightRideView.swift` |
| `Features/Activities/LightRide/LightRideChrome.swift` (new) | Which controls are visible when |

### Task 1: the server remembers what is new

**Files:** `src/persistence/migrations.ts`, `src/persistence/activityRepository.ts`, `src/domain.ts`, `src/server.ts`, `src/auth.ts`;
tests `src/persistence/activityRepository.test.ts`, `src/activitySummary.test.ts` (its sample needs the new fields).

**Produces:**
- `ActivityHistoryItem` gets `isNoticed: boolean` and `isOpened: boolean`, also in the JSON of `GET /api/activities` and `/:id`.
- `ActivityRepository.markOpened(playerId: string, id: string): Promise<boolean>`: sets both times, keeps earlier ones; false when the
  player has no such activity.
- `ActivityRepository.markNoticed(playerId: string, ids: string[]): Promise<void>`: only the player's own, ignores the rest.
- `POST /api/activities/:id/opened` → `{ "opened": true }` or 404.
- `POST /api/activities/noticed` with `{ "ids": string[] }`, 1 to 100 entries → `{ "noticed": true }`, otherwise 400.

- [x] Write the failing repository tests:
  - `"a new activity is neither noticed nor opened"`: `toMatchObject({ isNoticed: false, isOpened: false })`
  - `"opening also counts as noticed, and a second time changes nothing"`: `opened_at` in the database is the same after both calls
  - `"notices only the given activities"`: of two, only the given one has `isNoticed: true`, and both have `isOpened: false`
  - `"another player can neither open nor notice an activity"`: `markOpened` is `false`, both times stay null
  - `"activities from before the update are not new"`: run the migration's `up` on a row without times, both are true afterwards
- [x] Run the persistence tests; the new ones fail because the methods are missing.
- [x] Append migration `101_new_activities`: `noticed_at` and `opened_at`, both `TIMESTAMPTZ` and nullable; existing rows get
  `created_at` in both. Implement the two methods and routes, following `setLightStyle` and its route. Add both columns to the account
  export in `auth.ts`.
- [x] Server tests and persistence tests pass.
- [x] Commit `Server: remember which activities were noticed and opened`.

### Task 2: the video plays once and can be sought

**Files:** create `LightRidePlayer.swift`; modify `LightRideView.swift`, `LightRideStream.swift`, `LightRideModel.swift`;
test `ios/StazaTests/LightRideTests.swift`.

**Produces:** `LightRideClock` with
- `private(set) var isFinished: Bool`, `private(set) var showsTitle: Bool`
- `func reset()`: time 0 at once, for a new view
- `func replay()` and `func skipToEnd()`: the picture stays until the target is loaded, then jumps. `replay()` clears `isFinished` at
  once, so that drawing resumes.
- `func advance(now:timeline:isReady:) -> Double`, signature as today

- [x] Move clock and Metal view to the new file without a change; iOS tests pass.
- [x] Write the failing tests:
  - `testClockStopsAtTheEnd`: advancing 1 s past the duration in 0.1 s steps returns exactly `timeline.duration`, `isFinished` is true,
    and further steps keep both
  - `testReplayWaitsUntilTheBeginningIsLoaded`: after the end, `replay()` with `isReady` false still returns the duration; with true
    it returns 0; `isFinished` is false from the call on
  - `testSkipToEndWaitsAndThenFinishes`: the same towards the end, `showsTitle` and `isFinished` true afterwards
  - `testTheEndPictureHasItsCity`: `plan.ids(at: timeline.duration)` is not empty for the 3 km ride of the existing stream test
- [x] Run them; they fail.
- [x] Implement with one optional target time in the clock. In `LightRideStream.update`, delete the rule that asks for the
  beginning again near the end.
- [x] `LightRideModel.show`: wait for `waitUntilReady(time: 0)` also when the clip is already in `clips`, because its beginning was dropped.
- [x] Metal view: `isPaused` also when `clock.isFinished`. While paused at the end, draw exactly one frame when the style or the
  drawable size changes.
- [x] iOS tests pass. Commit `iOS light ride: play once and stop on the last picture`.

### Task 3: one overlay from file to video

**Files:** create `ActivityOverlay.swift`, `ActivityOverlayView.swift`; move and change `AddActivityModel.swift` →
`ActivityImportModel.swift`; modify `AppContainer.swift`, `AppShellView.swift`, `AddActivityView.swift`, `StravaImportModel.swift`,
`StravaImportView.swift`, `ActivityRideView.swift`, `ActivitiesView.swift`; tests `AddActivityModelTests.swift` →
`ActivityImportModelTests.swift`, `StravaImportModelTests.swift`, new `ActivityOverlayTests.swift`.

**Produces:**

```swift
@MainActor @Observable final class ActivityOverlay {
    enum Route: Hashable { case file(PendingFitImport), activity(String) }   // PendingFitImport becomes Hashable
    private(set) var current: Route?
    private(set) var waiting: [Route]
    var isBusy: Bool                       // an upload runs, or a video is being made or handed over
    func open(_ route: Route)
    func finishImport(activityId: String)  // the upload becomes the video, in place
    func close()                           // shows the next waiting route, if any
}

@MainActor @Observable final class ActivityImportModel {
    enum State: Equatable { case inspecting, needsSport, uploading(Double), processing, failed(String), imported(String) }
    init(api: APIClient, file: PendingFitImport)
    func start() async                     // inspect, then upload when the sport is known
    func choose(_ sport: ImportSport) async
    func retry() async                     // same idempotency key; goes on where it failed
}
```

`AppContainer.overlay: ActivityOverlay` replaces `pendingImport` and `importedRide`. `ActivityRideView` takes `activityId: String`.
`StravaImportModel.imported` becomes the id as `String?`.

Rules: `open` replaces what is shown unless `isBusy`; then the route waits until the overlay is closed. Waiting routes are shown in
order, without duplicates. A file that leaves the overlay without being imported is discarded from staging.

- [x] Write the failing overlay tests: `testOpenShowsAtOnce`, `testOpenReplacesAnIdleVideo`, `testWhileBusyRoutesWaitInOrder` (two files
  and one activity while busy; after each `close()` the next one is `current`), `testTheSameRouteWaitsOnce`,
  `testFinishImportTurnsTheUploadIntoTheVideo` (`current == .activity("a1")`, waiting routes untouched),
  `testReplacedFileIsDiscarded` (the staged file no longer exists).
- [x] Adapt and extend the import tests:
  - `testKnownSportUploadsWithoutAQuestion`: inspect returns `running` → `.imported("a1")`, the body holds `running`, exactly two requests
  - `testUnknownSportAsksBeforeUploading`: inspect returns `{}` → `.needsSport`, no import request; after `choose(.hiking)` it
    holds `hiking`
  - `testUnreadableFileFailsWithTheServersReason`: inspect returns 400 with `Bad FIT` → `.failed("Bad FIT")`, no import request
  - `testRetryKeepsKeyAndSport`: import returns 500, then 201 → both requests have the same `Idempotency-Key` and sport
- [x] Run them; they fail.
- [x] Implement both types. The extra request for the activity after the upload goes, because the overlay opens it by id.
- [x] `ActivityOverlayView(onShowWorld: (String) -> Void)`: for a file the phases on black in the look of today's upload card, with ✕ at the top
  right; `needsSport` shows three buttons, a tap starts the upload; `failed` shows the message and "Erneut versuchen". For an activity
  `ActivityRideView`, with the route as view identity. ✕ during an upload cancels it.
- [x] `AppShellView`: one `fullScreenCover` for the overlay. The "+" sheet closes first when the overlay has something to show,
  and the cover appears after the sheet is gone. "In meiner Welt ansehen" sets `litWorldFocus`, selects the World tab and closes. ✕
  closes and leaves the tab as it is. Closing calls `playerDataChanged()`.
- [x] `AddActivityView` keeps only the choice of file or Strava: a chosen file is staged and opened in the overlay; sport, progress and
  upload button go. A finished Strava import and a tap in the activity list open the overlay by id.
- [x] Remove unused strings. iOS tests pass. Commit `iOS new activity: one overlay from the file to the video`.

### Task 4: the app knows what is new

**Files:** create `NewActivitiesStore.swift`; modify `ActivityModels.swift`, `AppContainer.swift`, `AppShellView.swift`,
`ActivityRideView.swift`; test new `NewActivitiesStoreTests.swift`.

**Consumes:** the routes and fields of task 1. **Produces:**

```swift
@MainActor @Observable final class NewActivitiesStore {
    private(set) var card: [ActivityHistoryItem]        // not noticed, newest first
    func load() async -> Bool                           // true when activities appeared that the last load did not have
    func isUnopened(_ activity: ActivityHistoryItem) -> Bool
    func opened(_ id: String) async
    func settle() async                                 // everything on the card now
}
```

`ActivityHistoryItem` gets `isNoticed: Bool?` and `isOpened: Bool?`; missing means true. `AppContainer.newActivities` holds the store.

- [x] Write the failing tests: `testCardHoldsOnlyWhatWasNotNoticed`, `testOpenedLeavesCardAndDotAtOnce` (before the server
  answers), `testSettleSendsOnlyWhatTheCardShowed` (body `{"ids":["a2","a1"]}`), `testSettledKeepsItsDot`,
  `testAFailedReportIsSentAgainWithTheNextLoad` (meanwhile the card stays away), `testFirstLoadReportsNothingNew`,
  `testFailedLoadKeepsTheCard`.
- [x] Run them; they fail. Implement: what was opened or settled on this device counts at once, and is sent again until the server has it.
- [x] The shell loads the store on every `dataRevision` and whenever the app becomes active; when `load()` returns true after becoming
  active, it calls `playerDataChanged()`. `ActivityRideView` reports `opened` once the detail is loaded.
- [x] iOS tests pass. Commit `iOS new activity: know what is new and what was opened`.

### Task 5: controls and end picture

**Files:** create `LightRideChrome.swift`; modify `LightRideView.swift`, `Localizable.xcstrings`; test `LightRideTests.swift`.

**Consumes:** `LightRideClock` of task 2, `ActivityOverlay.isBusy` of task 3. **Produces:**

```swift
struct LightRideChrome: Equatable {
    let showsStyles, showsSkip, showsMode, showsReplay, showsActions: Bool
    init(isFinished: Bool, isTapped: Bool, isVoiceOver: Bool)
}
```

| | Styles | Zum Ende | Ganz / Highlights | ↻ | Share and world |
|---|---|---|---|---|---|
| Playing | – | – | – | – | – |
| Playing, tapped or VoiceOver | ✓ | ✓ | – | – | – |
| End | ✓ | – | ✓ | ✓ | ✓ |

- [x] Write `testChromeForEachMoment` with the table above; it fails.
- [x] Implement. A tap shows the controls for 4 seconds, a style choice starts the 4 seconds again, a second tap hides them. ✕ and credits are
  always visible.
- [x] End picture from top to bottom: ↻ left and ✕ right, title block, mode, styles, `.stazaPrimaryWide` "Video teilen" with the
  share symbol, `.stazaSecondary` "In meiner Welt ansehen", credits. The small share symbol at the top goes.
- [x] ↻ calls `replay()`, "Zum Ende" calls `skipToEnd()`. A new mode plays from its start.
- [x] `overlay.isBusy` is true while `share.isMaking` or `share.video != nil`.
- [x] When the video cannot be shown, for example because the activity is too short, the message keeps the button for the world and offers no sharing.
- [x] Strings: `lightRide.share` → "Video teilen" / "Share video"; new `lightRide.skip` "Zum Ende" / "Skip to end" and `lightRide.replay`
  "Noch einmal" / "Play again".
- [x] iOS tests pass. Commit `iOS light ride: share from the end picture`.

### Task 6: Spuren, card and first start

**Files:** create `NewActivityCard.swift`; modify `AppShellView.swift`, `ActivitiesView.swift`, `LitWorldView.swift`,
`AddActivityView.swift`, `Localizable.xcstrings`; test `NewActivitiesStoreTests.swift`.

**Consumes:** `NewActivitiesStore` of task 4, `ActivityOverlay.open` of task 3. **Produces:**
`AddActivityView(start: AddActivityView.Start)` with `enum Start { case choice, file, strava }`; `file` opens the file picker at once,
`strava` the Strava page.

- [x] Tab and page title: "Spuren" / "Trails", symbol `point.topleft.down.to.point.bottomright.curvepath`.
- [x] Dot in `StazaColor.accent` at rows for which `isUnopened` is true, read by VoiceOver as "Neu" / "New".
- [x] `NewActivityCard(activities: [ActivityHistoryItem], onOpen: () -> Void, onSettle: () -> Void)`, at the bottom of My World above the
  credits, whatever state the map is in:
  - one: "Neue Aktivität" / "New activity", below it the distance when known, button "Ansehen" / "Watch"
  - several: "%lld neue Aktivitäten" / "%lld new activities", same button
  - a tap settles all and opens the newest; swiping sideways by more than 80 points settles; VoiceOver action "Ausblenden" / "Dismiss"
- [x] Empty world: main button "Strava verbinden" / "Connect Strava", second button "Datei hochladen" / "Upload a file". The card is still
  shown when an activity has no visible route.
- [x] Extend the store tests: `testOpeningTheNewestOfThreeSettlesAllAndKeepsTwoDots`.
- [x] iOS tests pass. Commit `iOS world: card for new activities, activities are called Spuren`.

### Task 7: the whole flow by hand, documents

- [ ] In the simulator against the local server, each once in English and in German: empty account; file with sport; file without sport;
  unreadable file, then retry; a second file shared during an upload; ✕ during processing, then the card appears; three new
  activities, card tapped and card swiped; reinstall, nothing comes back; a file shared while a sheet in Profile is open; Reduce Motion;
  VoiceOver; the largest text size on the end picture.
  Done on 2026-12-25, mostly in German, except: VoiceOver spoken aloud, a real Strava account, and a shared file while registering
  (the passkey sheet opens at the same moment).
- [x] Sharing on a real iPhone with the user, since the simulator has no Instagram or WhatsApp.
- [x] Update `light-up-your-world` (tabs, the loop), the flow in `lit-world`, and add this feature to the list in the root `README.md`.
- [x] Commit `Docs: the flow for new activities`.

### Stage 2: arriving by itself (outline)

Replaced by [garmin-import](../garmin-import/README.md). Kept for the reasoning.

1. [ ] Server: receive Strava's reports of new activities. Answer at once, store the report, import afterwards with retries. The
   athlete id finds the player; several players with the same athlete each get the activity. Check every report by fetching the
   activity with the player's own token, never trust its content. Read Strava's current documentation before building.
2. [ ] Server: import one activity by its id instead of only from the recent list. Skip activities without a route. Repeated reports
   create no second activity.
3. [ ] Server: store device tokens per session, remove them on sign-out, account deletion and when Apple rejects them; send through
   APNs once per activity, only for activities that arrived by themselves.
4. [ ] iOS: push capability, permission after connecting Strava, a tap calls `overlay.open(.activity(id))`, setting in Profile.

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
