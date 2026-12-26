# garmin-import

An activity uploaded to Garmin Connect arrives in Staza by itself, and the iPhone says so when its video is ready.

**Status:** stage 1 is built, merged and running on DEV (see [Results](#results)); some checks and stage 2 are open. Replaces stage 2 of
[new-activity-flow](../new-activity-flow/README.md). Concept: [light-up-your-world](../light-up-your-world/README.md).

> **For agentic workers:** REQUIRED SUB-SKILL: use superpowers:subagent-driven-development or superpowers:executing-plans to
> work through the tasks. Steps use checkboxes (`- [ ]`).

## Goal

After a ride nothing has to be done by hand: Garmin has the activity, Staza fetches it, the notification opens the video.
Strava goes, because its terms cause trouble.

## Scope

| Stage 1, this plan | Stage 2, after Garmin's approval (outline below) | Not part of it |
|---|---|---|
| Push notifications on iOS | "Connect Garmin" for every player | Older activities from Garmin |
| The user's own Garmin account, on DEV and locally | Garmin sends new activities to the server | Polar, Coros |
| An inbox that both stages share | Strava leaves the app | Android |

## Decisions

By the user, 2026-12-25:

- Garmin replaces Strava. File upload stays.
- Start with the user's own account on DEV; everyone else follows after Garmin's approval.
- The notification is sent only after the import is finished, once per activity. A tap opens the video directly.
- Activities without a route are skipped.

Calls made while planning, open to correction:

- **The first contact brings one activity.** The newest one with a route is imported and announced, as proof that it works. Everything
  older is marked as skipped. "Reset data" on DEV also empties the inbox, so the first contact can be repeated.
- **Staza asks Garmin every 5 minutes.** Garmin publishes no number for its limit; a 429 pauses for `Retry-After` or 30 minutes.
- **Permission is asked in Profile**, in a new row "Mitteilungen", because stage 1 has no "Connect Garmin" to ask after.
- **At most one notification.** It is marked as sent before sending. If Apple cannot be reached, the card in My World still shows the
  activity.
- **The words are written on the server**, German or English as the app reports. No place names: the text is visible on the lock screen.
- **The personal key never works in production.** The server ignores it there and says so in the log.

## What Garmin offers (read on 2026-12-25)

| | Personal key | Starter | Enterprise |
|---|---|---|---|
| For | One's own data, not commercial | Organisations, limited number of users | Companies at scale |
| Access | At once | Application, then approval | Negotiated |
| New activities | Staza asks | Garmin sends | Garmin sends, or Staza asks |
| Older activities | Yes | No | One month and more |

Sources: [overview](https://developer.garmin.com/gc-developer-program/overview/),
[personal FAQ](https://developer.garmin.com/gc-developer-program/personal/personal-faq/),
[program FAQ](https://developer.garmin.com/gc-developer-program/enterprise/program-faq/),
[application](https://www.garmin.com/en-US/forms/StarterGarminConnectDeveloperAccess/). Free of charge and up to 1,000 users for
Starter is reported by [DC Rainmaker](https://www.dcrainmaker.com/2026/10/garmin-connect-api-revamps-connect-developer.html), not
stated by Garmin.

Personal API, base `https://personal.connectapi.garmin.com`:

- `POST /personalapitoken-service/personal-api/personal-api-key/token` with `Authorization: ApiKey <key>` → access token, valid 24 hours, no
  refresh token. Garmin does not document the answer; checked with the real key on 2026-12-25: `text/plain`, the body is the token itself (a JWT).
- `GET /activitylist-service/activities/search/activities?start=0&limit=20` → newest first. Fields used: `activityId`, `activityName`,
  `activityType.typeKey`, and whether `startLatitude` and `startLongitude` are there: only activities with a route have them. The position is not
  kept. The first contact asks for 100.
- `GET /download-service/files/activity/{activityId}` → the original file inside a ZIP.
- The key expires after 30 days to one year, chosen when it is created. Garmin sends a mail a week before.

## Approaches

| Approach | For | Against |
|---|---|---|
| **Own account first, then Starter (chosen)** | The whole flow can be lived with now; inbox, import and push are kept for stage 2 | The part that asks Garmin is thrown away later |
| Starter only | Nothing is thrown away | Waits for the approval; documentation is only visible after it |
| Apple Health as a detour | No approval needed | The app has to fetch on the phone, routes from Garmin are not dependable there |

## Architecture

```
stage 1: poller ──────┐
                      ├─► incoming_activities ─► import (FIT → light) ─► announce once ─► APNs ─► tap ─► video
stage 2: webhook ─────┘
```

Whoever hears of an activity only writes its id into the inbox. One worker imports from there, with retries. Import uses the
path that exists: `parseTrackFile` → `deriveActivity` → `processActivity` → `persistCompletedActivity`.

## Needed from the user

| What | For | Where it goes |
|---|---|---|
| Personal Garmin key, [created here](https://connect.garmin.com/app/settings/personalApiToken) | Task 5 | `.env` locally, `/opt/staza/dev/.env` on the server; never into the chat or the repository |
| Push key (`.p8`) of the Apple developer account, with its key id | Task 6 | The same two files |
| Application for Starter, with a public privacy page | Stage 2 | Garmin's form |

## Global constraints

- Node 22, no new npm packages: HTTP/2, JWT signing and unpacking the ZIP come from `node:http2`, `node:crypto`, `node:zlib`.
- Migrations are only appended. New id: `102_incoming_activities_and_push`.
- Never log keys, access tokens, device tokens, file contents or positions. Garmin ids and status codes are fine.
- iOS 17, `@MainActor @Observable`, no Combine; strings in English and German; design tokens instead of literal values.
- Commits per platform: `Server: …`, `iOS …: …`, `Docs: …`. Branch `garmin-import`, no worktree. Other sessions
  use the same folder: before switching the branch, make sure that none of them is working in it.

## Review focus

1. A crash or deployment between import and notification: the activity is announced once, not twice and not never → task 3.
2. The same ride was already uploaded as a file or came from Strava: no second activity, no notification → task 3.
3. Signing out, also without network, or signing in with another account on the same phone: no notification for the former account → tasks 2, 4.
4. An expired key or an answer of Garmin that is no longer understood: the server keeps running and says once what is wrong → task 5.
5. A tap while the app is closed, signed out, or in the middle of an upload: the video opens, the upload is kept → task 4.

## Files

| File | Job |
|---|---|
| `src/persistence/migrations.ts` | Inbox, devices, source `garmin` |
| `src/persistence/pushDeviceRepository.ts` | Devices of signed-in sessions |
| `src/persistence/incomingActivityRepository.ts` | The inbox |
| `src/push/message.ts` | The words of a notification |
| `src/push/apns.ts` | Sending to Apple |
| `src/push/announcer.ts` | All devices of a player; forgets dead ones |
| `src/incomingActivities.ts` | Worker: import, retry, announce |
| `src/garmin/zip.ts`, `src/garmin/personalClient.ts`, `src/garmin/personalPoller.ts` | Garmin, stage 1 |
| `src/config.ts`, `src/server.ts` | Settings, two routes, start of the loop |
| `ios/Staza/Core/Push/PushNotifications.swift`, `ios/Staza/App/AppDelegate.swift` | Permission, token, tap |
| `ios/Staza/Features/Profile/ProfileView.swift` | Row "Mitteilungen" |

## Implementation plan

### Task 1: words and sending

**Files:** create `src/push/message.ts`, `src/push/apns.ts`, tests beside them; modify `src/config.ts`.

**Produces:**

```ts
export type PushLocale = "de" | "en";
export interface PushMessage { title: string; body: string }
export const activityMessage = (activity: { distanceMeters?: number; highlight?: ActivityHighlight }, locale: PushLocale): PushMessage;

export type ApnsEnvironment = "sandbox" | "production";
export type ApnsResult = "sent" | "unknown_device" | "wrong_environment" | "failed";
export interface ApnsConfig { keyId: string; teamId: string; privateKey: string }   // PEM
export interface ApnsRequest { token: string; bundleId: string; environment: ApnsEnvironment; message: PushMessage; activityId: string }
export class ApnsClient { constructor(config: ApnsConfig, post?: ApnsPost, now?: () => number); send(request: ApnsRequest): Promise<ApnsResult> }
export type ApnsPost = (host: string, path: string, headers: Record<string, string>, body: string) => Promise<{ status: number; reason?: string }>;
```

- [x] Failing tests for `activityMessage`: title `Deine Runde leuchtet` / `Your trail is glowing`; body
  `42 km, dein längster Anstieg` / `42 km, your longest climb` for 42,195 m and `climb`; `8,4 km` / `8.4 km` below 10 km; only the distance
  without a highlight; only the highlight, starting with a capital letter, without a distance; `Dein Video ist fertig` / `Your video is ready`
  without both. One case per `HighlightKind`, so a new kind breaks the test. A `first_place` names the category ("dein erster Pass"), never the place.
- [x] Failing tests for `ApnsClient` with a stub `post` and a key pair from `generateKeyPairSync("ec", { namedCurve: "P-256" })`: host
  `api.sandbox.push.apple.com` or `api.push.apple.com`; path `/3/device/<token>`; headers `apns-topic` = bundle id, `apns-push-type: alert`,
  `apns-priority: 10`, `apns-collapse-id` = activity id, `apns-expiration` = now + 24 h; body
  `{"aps":{"alert":{"title","body"},"sound":"default"},"activityId"}`; the JWT (ES256, `iat`, `iss`, `kid`) verifies with the public key, is reused for
  50 minutes and then renewed. Answers: 200 → `sent`; 410 or `Unregistered` → `unknown_device`; 400 `BadDeviceToken` → `wrong_environment`; anything else and a
  network error → `failed`.
- [x] Implement both. Sign with `dsaEncoding: "ieee-p1363"`; the default `post` opens one `node:http2` session per call, with a timeout of 10 s.
- [x] `config.apns` from `APNS_KEY_ID`, `APNS_TEAM_ID`, `APNS_PRIVATE_KEY_BASE64` (the `.p8` file as base64): all missing → undefined; some missing →
  warning and undefined, like `stravaEnv`; not a private key → error at start.
- [x] `npx vitest run src/push src/config.test.ts` and `npx tsc --noEmit` pass. Commit `Server: words and delivery of notifications`.

### Task 2: the server knows the devices

**Files:** modify `src/persistence/migrations.ts`, `src/server.ts`; create `src/persistence/pushDeviceRepository.ts`, `src/push/announcer.ts`, tests beside them.

**Consumes:** task 1. **Produces:**

```ts
export interface PushDevice { token: string; bundleId: string; locale: PushLocale; environment?: ApnsEnvironment }
export class PushDeviceRepository {
  register(user: { playerId: string; sessionId: string }, device: Omit<PushDevice, "environment">): Promise<void>;
  listForPlayer(playerId: string): Promise<PushDevice[]>;          // only sessions that are neither revoked nor expired
  rememberEnvironment(token: string, environment: ApnsEnvironment): Promise<void>;
  remove(token: string): Promise<void>;
}
export class Announcer { constructor(devices: PushDeviceRepository, apns: Pick<ApnsClient, "send">); announce(playerId: string, activity: PersistedActivity): Promise<void> }
```

- [x] Migration `102_incoming_activities_and_push`, complete for tasks 2 and 3:

```sql
ALTER TABLE activities DROP CONSTRAINT activities_source_type_check;
ALTER TABLE activities ADD CONSTRAINT activities_source_type_check CHECK (source_type IN ('fit', 'strava', 'garmin'));
CREATE TABLE push_devices (
  token TEXT PRIMARY KEY,
  player_id UUID NOT NULL REFERENCES players(id) ON DELETE CASCADE,
  session_id UUID NOT NULL REFERENCES sessions(id) ON DELETE CASCADE,
  bundle_id TEXT NOT NULL,
  locale TEXT NOT NULL CHECK (locale IN ('de', 'en')),
  environment TEXT CHECK (environment IN ('sandbox', 'production')),
  updated_at TIMESTAMPTZ NOT NULL DEFAULT now()
);
CREATE INDEX push_devices_player_index ON push_devices (player_id);
CREATE TABLE incoming_activities (
  player_id UUID NOT NULL REFERENCES players(id) ON DELETE CASCADE,
  source_type TEXT NOT NULL CHECK (source_type IN ('garmin')),
  external_id TEXT NOT NULL,
  status TEXT NOT NULL CHECK (status IN ('waiting', 'imported', 'skipped', 'failed')),
  details JSONB NOT NULL DEFAULT '{}',
  attempts INTEGER NOT NULL DEFAULT 0,
  next_attempt_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  activity_id TEXT REFERENCES activities(id) ON DELETE SET NULL,
  announced_at TIMESTAMPTZ,
  created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  PRIMARY KEY (player_id, source_type, external_id)
);
```

  Before writing it, compare the type of `activities.id` in `100_lit_world` with `activity_id`.
- [x] Failing database tests: a device is listed for its player; not after `logout`, `logoutAll` or account deletion; still after `refreshSession`; the same token
  registered by another account belongs only to that one.
- [x] Failing tests for `Announcer` with stubs: every device in its own language with the first highlight; an unknown environment tries `sandbox`, on
  `wrong_environment` then `production`, and remembers the one that worked; wrong in both, or `unknown_device` → removed; one failing device does not stop the others.
- [x] Implement. Route `PUT /api/push/device` (`requireUser`), body `{ token, bundleId, locale }`: token `^[0-9a-f]{64,200}$`, bundle id
  `world.staza.app` or `world.staza.app.dev`, locale `de` or `en`; otherwise 400; success 204. `GET /api/auth/session` also returns
  `push: config.apns !== undefined`.
- [x] `npm run test:persistence` against a disposable database, `npx vitest run src`, `npx tsc --noEmit` pass. Commit
  `Server: devices that want notifications`.

### Task 3: the inbox

**Files:** create `src/persistence/incomingActivityRepository.ts`, `src/incomingActivities.ts`, tests beside them; modify `src/domain.ts`
(`ActivitySource` gets `"garmin"`), `src/persistence/activityRepository.ts`, `src/persistence/resetPlayerData.ts`.

**Consumes:** `Announcer`. **Produces:**

```ts
export interface IncomingDetails { title?: string; activityType?: ActivityType }
export interface IncomingActivity { playerId: string; externalId: string; details: IncomingDetails; attempts: number }
export class IncomingActivityRepository {
  hasAny(playerId: string): Promise<boolean>;
  add(playerId: string, items: { externalId: string; details: IncomingDetails; status: "waiting" | "skipped" }[]): Promise<void>; // known ids stay as they are
  due(limit: number): Promise<IncomingActivity[]>;
  imported(item: IncomingActivity, activityId: string): Promise<void>;
  skipped(item: IncomingActivity): Promise<void>;
  retryLater(item: IncomingActivity): Promise<void>;               // after 5 min, 30 min, 2 h, 12 h; the fifth failure is final
  claimAnnouncements(): Promise<{ playerId: string; activityId: string }[]>; // sets announced_at and returns only the rows it set
}
export type FetchTrackFile = (item: IncomingActivity) => Promise<Buffer>;
export const processIncoming: (dependencies: IncomingDependencies) => Promise<void>;
```

- [x] Failing database tests: a repeated id is added once and keeps its status; `due` leaves out rows whose time has not come; the fifth failure is `failed`;
  `claimAnnouncements` returns an activity once, also when called twice at the same time; "Reset data" empties the player's inbox.
- [x] Failing tests for `processIncoming` with a short invented GPX track written in the test (the repository has no FIT file for tests): the activity is stored with source `garmin` and the Garmin id as import
  key; the sport comes from the file, else from `details.activityType`; the title from `details.title`, else from the file; `ActivityImportRejectedError` and
  `UserInputError` → `skipped`, no announcement; other errors → `retryLater`; one bad item does not stop the next; stored by an earlier run that
  crashed before `imported` → no second activity, one announcement; without APNs settings everything is imported and nothing is announced.
- [x] Implement. `processIncoming` works through `due(10)` one by one and then announces what `claimAnnouncements` returns. The file is written into a temporary folder, because
  `parseTrackFile` takes a path, and is always removed.
- [x] `ActivityRepository`: the DEV switch that lets Strava activities be older than the account also covers `garmin`; rename it to `skipJourneyCutoff`.
- [x] All server tests and the typecheck pass. Commit `Server: activities that arrive by themselves`.

### Task 4: the app is told

**Files:** create `ios/Staza/Core/Push/PushNotifications.swift`, `ios/Staza/App/AppDelegate.swift`, `ios/StazaTests/PushNotificationsTests.swift`; modify
`AppContainer.swift`, `StazaApp.swift`, `AppShellView.swift`, `ProfileModel.swift`, `ProfileView.swift`, the `SessionResponse` model, `Localizable.xcstrings`, both
`.entitlements`.

**Consumes:** `PUT /api/push/device`, `push` in the session, `activityId` in the notification. **Produces:**

```swift
@MainActor protocol PushSystem {                       // boundary for tests
    func authorization() async -> UNAuthorizationStatus
    func requestAuthorization() async -> Bool
    func register()
    func unregister()
    func openSettings()
}
@MainActor @Observable final class PushNotifications {
    enum Permission { case notAsked, denied, granted }
    private(set) var permission: Permission
    init(api: APIClient, system: PushSystem, bundleId: String, language: @escaping () -> String)
    func refresh() async                               // on sign-in and whenever the app becomes active; registers when granted
    func turnOn() async                                // asks, or opens the settings when denied
    func received(token: Data) async
    func signedOut()
}
```

- [x] Failing tests: `turnOn` asks once and registers on yes; when denied it opens the settings; `received(token:)` sends the token as lower-case hex with bundle id and
  `de` or `en` (every other language → `en`); a failed request is repeated by the next `refresh`; `signedOut` unregisters on the phone, so that signing out
  without network also ends the notifications; `refresh` does not register while signed out.
- [x] Failing tests for the tap: `AppContainer.openNotification(userInfo:)` calls `overlay.open(.activity(id))`; during an upload the video waits and the file is
  kept; without a valid `activityId` nothing happens.
- [x] Implement. `AppDelegate` is the `UNUserNotificationCenterDelegate`, set in `didFinishLaunching`, so that a tap that starts the app is not lost; a tap that arrives before the
  container is connected is kept until then. In the foreground: no banner, load `newActivities` and call `playerDataChanged()` when something appeared.
- [x] Profile, only when the session says `push`: section "Mitteilungen" / "Notifications" with one row: "Einschalten" / "Turn on", "An" / "On", or
  "In den Einstellungen erlauben" / "Allow in Settings". Footer: "Sobald das Video einer neuen Aktivität fertig ist." / "As soon as the video of a new activity is ready."
- [x] `aps-environment` = `development` in both entitlements; Xcode replaces it when the app is distributed.
- [x] All iOS tests pass. In the simulator, with `xcrun simctl push` and the id of a real local activity: tap with the app closed and in the background; app in the
  foreground. Commit `iOS notifications: a tap opens the video`.
- [ ] The same tap while signed out and during an upload.

### Task 5: the user's own Garmin account

**Files:** create `src/garmin/zip.ts`, `src/garmin/personalClient.ts`, `src/garmin/personalPoller.ts`, tests beside them; modify `src/config.ts`,
`src/server.ts`, `.env.example`, `ops/app/dev.env.example`, `ops/app/docker-compose.dev.yml`.

**Consumes:** task 3. **Produces:**

```ts
export const firstTrackFile = (zip: Buffer): Buffer;               // the first .fit or .gpx; UserInputError when there is none
export interface GarminActivity { id: string; name?: string; typeKey?: string; hasRoute: boolean }
export class GarminPersonalClient {
  constructor(apiKey: string, fetchLike?: FetchLike, now?: () => number);
  newest(limit: number): Promise<GarminActivity[]>;
  download(id: string): Promise<Buffer>;                           // the unpacked file
}
export class GarminError extends Error { code: "key_rejected" | "rate_limited" | "unexpected"; retryAfterMs?: number }
export const garminActivityType = (typeKey?: string): ActivityType;
export const pollGarmin: (dependencies: PollDependencies) => Promise<number>; // milliseconds until the next poll
```

- [x] Failing tests for `firstTrackFile`: a stored and a deflated entry; a ZIP with sizes only in the central directory; no track file; a truncated file; an entry that claims or unpacks to more than
  `config.maxUploadBytes` is refused.
- [x] Failing tests for the client: the token is fetched once and reused for 23 hours; a 401 on a request fetches one new token and tries once more; 401 or 403 for the token →
  `key_rejected`; 429 → `rate_limited` with `Retry-After`; an answer that is not a JWT → `unexpected`, without repeating it; timeout 15 s; the key
  never appears in an error.
- [x] Failing tests for `garminActivityType`: `road_biking`, `cycling`, `gravel_cycling` → cycling; `trail_running` → running; `hiking` → hiking; `walking` → walking;
  anything else → unknown.
- [x] Failing tests for `pollGarmin`: first contact → the newest with a route is `waiting`, all others `skipped`; later → every new one with a route is `waiting`, without one
  `skipped`; an empty Garmin account stays a first contact; next poll after the set interval, after `Retry-After` or 30 minutes for a 429, after 1 hour for a rejected key;
  the same problem is logged once until it is solved; an email without an account → a log line, no request.
- [x] Implement. Settings `GARMIN_PERSONAL_API_KEY`, `GARMIN_PERSONAL_PLAYER_EMAIL`, `GARMIN_PERSONAL_POLL_SECONDS` (default 300, at least 60). With `NODE_ENV=production`
  they are ignored with a warning. `server.ts` runs `pollGarmin` → `processIncoming` in one loop that starts the next round only after the last has ended; the inbox is
  worked through even when Garmin does not answer.
- [x] The three settings and the three of task 1 in both example files and in the DEV Compose file, with `${NAME:-}`; not in the PROD Compose file.
- [x] With the real key in the local `.env`, set by the user: the newest activity arrives and its video plays. Correct the token answer and the fields here if they
  differ. Do not store real files or positions in the repository.
- [x] All tests pass. Commit `Server: fetch the own Garmin account on DEV`.

### Task 6: the whole way, documents

- [x] The user creates the push key and sets it locally and on DEV. A notification arrives on a real iPhone with `Staza Dev`.
- [ ] On the real iPhone: tap on a locked phone → video. Also: sign out, then a new activity → no notification; the same ride uploaded as a file before → no second one.
- [x] `ops/app/README.md`: the six settings, how to create and renew both keys. Root `README.md`: the new route and the import. `CLAUDE.md`: Garmin and push in "From file to light".
- [x] Tick off step 7 of `light-up-your-world` as far as it is done, results here. Commit `Docs: Garmin and notifications`.
- [x] Merging into `main` deploys to DEV: only after the user says so. Before that the user sets the six values in `/opt/staza/dev/.env`.

### Stage 2: Garmin for everyone (outline)

Gets its own detailed tasks once the documentation in Garmin's portal can be read.

1. [ ] Application for Starter. The texts are in [application.md](application.md), the privacy page is part of
   [app-privacy-policy](../app-privacy-policy/README.md). Open: publish the privacy page, then the user checks and submits the form.
2. [ ] Server: connect with OAuth 2.0, keep tokens encrypted (`TokenCipher` went with Strava; git history has it), disconnect.
3. [ ] Server: receive Garmin's messages, answer at once, check that they are genuine as the portal describes, write into `incoming_activities`. The worker of
   task 3 does the rest.
4. [ ] iOS: "Garmin verbinden" in Profile and in the empty world, then ask for notifications. Name Garmin as the source as its brand rules demand, and
   clarify whether that includes the shared video.
5. [x] Remove Strava from app, server and settings. Done on 2026-12-26 at the user's request, see
   [sign-in-data-retention](../sign-in-data-retention/README.md#strava). Activities already imported from it stay.
6. [ ] Remove the personal key and its poller.

## Acceptance criteria

- A new activity in Garmin Connect is announced on the locked iPhone within about 6 minutes, with distance and highlight, without a place name.
- One tap opens its video, also when the app was closed.
- Every activity arrives and is announced at most once, also across restarts and next to a file upload.
- After signing out no notification arrives any more.
- Without permission, push key or Garmin key everything else works as before.
- Production never uses the personal key.

## Validation

- Server: the unit and database tests of tasks 1, 2, 3 and 5, with stubs for Garmin and Apple.
- iOS: the unit tests of task 4, the taps in the simulator.
- By hand: real Garmin account locally (task 5), real iPhone (task 6).

## Results

2026-12-26, locally with the real Garmin key:

- 100 activities listed; the newest outdoor one was imported, the other 99 only noted. Its video plays. No second import.
- In the simulator the notification arrived through Apple's sandbox. A tap opened the video from a closed app, from the
  background and over an open sheet. In the foreground there is no banner.
- Taps while signed out and during an upload were not tried in the simulator; only unit tests cover them.

2026-12-26, on DEV: merged and deployed by the user; the notification arrived on the user's real iPhone.

Open: signing out, a tap while signed out and during an upload, and a ride uploaded as a file before.
