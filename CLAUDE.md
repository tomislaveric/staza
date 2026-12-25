# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## What Staza is

The user's own words (2026-12-25; also at the top of `README.md`). Change the wording only when the user asks:

- Geh raus und erleuchte deine Welt.
- Jede Aktivität wird ein Video mit deinem persönlichen Höhepunkt.
- Pässe, Burgen und Gipfel sammelst du unterwegs.
- Mit der Taschenlampe spürst du auf, was noch im Dunkeln liegt.
- Erhalte ein personalisiertes Highlight-Video.

Staza is free and mobile-only: iOS first, Android later. Concept, decisions and what is not built yet (for example the
flashlight and the collection): `features/light-up-your-world/README.md`.

The former game (XP, quests, Skill Atlas, Flowlines, route planning), the GoPro video rendering and the web app are deleted;
the git tag `before-old-game-removal` still has them. `public/` only holds the landing page.

## Commands

Server (Node 22+, PostgreSQL 16+):

```bash
docker compose up -d postgres          # local DB; DATABASE_URL comes from .env
npm run migrate                        # ledger-backed, idempotent
npm run dev                            # tsx watch src/server.ts → http://localhost:3000
npx tsc --noEmit                       # typecheck
npx vitest run src                     # unit tests
npx vitest run src/highlights.test.ts  # single file; add -t "name" for a single test
TEST_DATABASE_URL=postgresql://… npm run test:persistence  # DB-backed tests
```

- Always pass `src` (or a path) to vitest: there is no vitest config, so a bare `vitest run` also picks
  up copies of the suite in other folders, such as `.claude/worktrees/*`.
- DB-backed tests skip themselves unless `TEST_DATABASE_URL` is set; use a disposable database.
- No CI workflow runs tests. A push to `main` deploys to DEV and migrates its database.

iOS (Xcode 16+, iOS 17 min):

```bash
cd ios && xcodebuild test -project Staza.xcodeproj -scheme Staza \
  -destination 'platform=iOS Simulator,name=<available iPhone>'
# single test: add -only-testing:StazaTests/LitWorldTests/testName
```

The Xcode project uses synchronized folder groups: new Swift files under `ios/Staza` or `ios/StazaTests` are picked up
without editing `project.pbxproj`. Scheme `Staza` talks to localhost in the simulator; `Staza Dev` targets
`https://dev.play.staza.world`. `STAZA_API_BASE_URL` overrides the server when launched from Xcode.

Android: `cd android && ./gradlew testDebugUnitTest` (see `android/README.md`).

Imports of places (`import:osm-wikidata`, `import:quaeldich`) are manual, idempotent and documented in `README.md` and
`ops/app/README.md`. Locally they run via `tsx`; servers only have compiled JS.

## Architecture

### Server (`src/`)

- `src/server.ts` is the whole HTTP layer: one Express app with every route, auth middleware (`requireUser`, rate
  limiters) and the wiring. Domain logic lives in pure modules beside it with colocated `*.test.ts`: `activity.ts`, `highlights.ts` (personal highlights), `litWorld.ts` (light styles, simplified
  tracks), `worldQuery.ts`, `strava/`, `garmin/`, `push/`, `osm/`, `quaeldich/`.
- `src/persistence/` holds the repositories (raw `pg`, no ORM) and `migrations.ts`: an ordered array of
  `{ id: "NNN_name", up }`. Append new migrations; never edit or rename applied ones. A database of the former game has to be
  reset once (`npm run reset:database`); only the imported places survive that.
- From file to light: FIT or GPX file, or Strava import → track → places near the route (`worldQuery`) → precise passage detection →
  `collectible_collected` events → stored activity with personal highlights, light style and simplified track.
- Garmin (own account, never in production): `garmin/` notes new activities in an inbox, `incomingActivities.ts` imports
  them the same way, and `push/` sends one notification (APNs) per activity.
- A place counts as visited only through a stored collection event, never through being near on the map.
- The light ride, the world and the shared video are drawn on the device, not on the server.
- `GET /api/world/lit` contains the area around home. Never show it to other players.
- Terminology: **Activity** is the generic term; Ride/Run/Hike/Walk only when the sport is known. **Player** = who plays,
  **User** = the account.
- `NODE_ENV !== production` enables dev-only endpoints (`/api/dev/reset-data`, local dev sign-in on localhost); they must
  never be registered in production.

### iOS (`ios/Staza`)

- `Features/Activities/LightRide` is the video: Metal scene, light styles, highlight gates, export and sharing.
  `Features/LitWorld` is the world: light tiles drawn with Metal on a dark MapLibre map.
- `App/AppContainer` is the composition root (`APIClient`, `SessionManager`, `AuthService`). Feature models are
  `@MainActor @Observable final class XModel` with a `State` enum (`loading/loaded/failed`), created with an `APIClient`
  and tested in `StazaTests` with XCTest and a stub `HTTPTransport` (`TestSupport.swift`). No `ObservableObject`/Combine.
- Data refresh: after a mutation call `container.playerDataChanged()`; screens reload with
  `.task(id: container.dataRevision)`.
- Auth: every request sends a bearer token, there are no cookies; a 401 refreshes once via `/api/auth/native/refresh`
  and retries.
- Design tokens: `DesignSystem/Tokens.swift` (`StazaColor`, `StazaSpacing`, `StazaRadius`, text styles mapped to Dynamic
  Type). Use them instead of literal values.
- Strings: `Resources/Localizable.xcstrings`, always English and German; use `Text(verbatim:)` for data, not copy.

## Process rules

- **Feature lifecycle** (`.github/skills/feature-lifecycle/SKILL.md`; Claude Code does not load it by itself): after the user
  accepts an implementation plan, create `features/<kebab-name>/README.md` holding the full plan (Goal, Scope, Decisions,
  Implementation plan, Acceptance criteria, Validation), add a link to the root `README.md` `## Features` list sorted by
  directory name, and create a branch with exactly that name (no `feature/` prefix). Never overwrite an existing feature
  directory or branch; plan changes update the same README.
- **This is the only home for plans.** Skills that default elsewhere (e.g. superpowers saving to
  `docs/superpowers/specs|plans/`) must write into `features/<name>/README.md` instead, and the work happens on the
  `<name>` branch, not on `main`.
- Commits are split per platform with a prefix: `Server: …`, `iOS light ride: …`, and `Plan: …` / `Docs: …` for documents.
