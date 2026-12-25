# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## What this is

**The product in five sentences** (the user's own words, 2026-12-25; also at the top of `README.md`).
This is what the app is meant to be; not all of it is built yet (status: `features/light-up-your-world/README.md`).
Change the wording only when the user asks:

- Geh raus und erleuchte deine Welt.
- Jede Aktivität wird ein Video mit deinem persönlichen Höhepunkt.
- Pässe, Burgen und Gipfel sammelst du unterwegs.
- Mit der Taschenlampe spürst du auf, was noch im Dunkeln liegt.
- Erhalte ein personalisiertes Highlight-Video.

How the code works today, including older game features that are only hidden:

Staza: a game layer on top of recorded sport activities. A FIT file (upload or Strava import) is turned into
XP, collected World collectibles (peaks, passes, castles, viewpoints…), Flowline runs, quest progress and an
animated replay; an optional GoPro video gets an overlay highlight render. One Node/TypeScript server serves
the API **and** the web app; native clients live in `ios/` (SwiftUI, the main second platform) and
`android/` (Kotlin/Compose, early: only shell + Skill Atlas are real).

## Commands

Server + web (Node 22+, PostgreSQL 16+, FFmpeg with libx264):

```bash
docker compose up -d postgres          # local DB; DATABASE_URL comes from .env (see .env.example)
npm run migrate                        # ledger-backed, idempotent
npm run dev                            # tsx watch src/server.ts → http://localhost:3000
npm run build                          # tsc → dist/ (also needed by the web app, see below)
npx tsc --noEmit                       # typecheck
npx vitest run src public              # unit tests (server + web components)
npx vitest run public/replay-hud.test.js        # single file
npx vitest run src/quest.test.ts -t "best attempt"  # single test by name
TEST_DATABASE_URL=postgresql://…/post_ride_ar_test npm run test:persistence  # DB-backed tests
npm run test:e2e                       # Playwright; starts the server itself, 4 viewport projects
```

- Always pass `src public` (or a path) to vitest: there is no vitest config, so a bare `vitest run` / `npm test`
  also picks up copies of the suite inside `.claude/worktrees/*`.
- DB-backed tests skip themselves unless `TEST_DATABASE_URL` is set; use a disposable database.
- No CI workflow runs tests; `.github/workflows` only build/deploy images and run data imports.

iOS (Xcode 16+, iOS 17 min):

```bash
cd ios && xcodebuild test -project Staza.xcodeproj -scheme Staza \
  -destination 'platform=iOS Simulator,name=<available iPhone>'
# single test: add -only-testing:StazaTests/HomeModelTests/testName
```

The Xcode project uses synchronized folder groups: new Swift files under `ios/Staza` or `ios/StazaTests` are
picked up without editing `project.pbxproj`. Scheme `Staza` talks to localhost in the simulator;
`Staza Dev` targets `https://dev.play.staza.world`. `STAZA_API_BASE_URL` overrides the server when launched
from Xcode.

Android: `cd android && ./gradlew testDebugUnitTest` (see `android/README.md`).

Data imports (`import:osm-wikidata`, `import:quaeldich`, `import:fartleks`, `extract:osm-germany`) are manual,
idempotent and documented in `README.md` and `ops/app/README.md`. Locally they run via `tsx`; on servers the
`:dist` variants run because the image only contains compiled JS.

## Architecture

### Server (`src/`)

- `src/server.ts` is the whole HTTP layer: one Express app with every route (~80), auth middleware
  (`requireUser`, `requirePlayer`, `requireCsrf`, rate limiters) and wiring of repositories/services. Domain
  logic lives in pure modules beside it (`activity.ts`, `progression.ts`, `quest.ts`, `world.ts`,
  `fartlek.ts`, `flowline*.ts`, `routePlanning/`, `exploration/`, `skillTree/`, `authoredQuests/`, `osm/`,
  `strava/`, `hud/`) with colocated `*.test.ts`.
- `src/persistence/` holds the repositories (raw `pg`, no ORM) and `migrations.ts`: an ordered array of
  `{ id: "NNN_name", up }`. Append new migrations; never edit or rename applied ones.
- Processing pipeline: FIT → track → route-relevant collectible subset (`worldQuery`, padded bounds) → precise
  passage detection → `collectible_collected` `GameEvent`s → persisted activity + XP/quest/skill outcome →
  replay snapshot. Video is optional and processed after the activity is committed (GPS5 clock sync via
  `gpmf.ts`/`synchronization.ts`, render via FFmpeg in `video.ts`/`hud/`).
- `GET /api/world` is a browse read model (full catalog + the player's discoveries). "Found" comes only from
  persisted collection events, never from proximity. Don't reuse route-query padding or collection radius there.
- Terminology (milestone 14): **Activity** is the generic term; Ride/Run/Hike/Walk only as labels when the sport
  is known. **Player** = gameplay identity, **User** = auth/account identity. Applied migrations and persisted
  identifiers keep old names.

### Web app (`public/`)

- No bundler and no framework. `public/index.html` loads `app.js` as an ES module; components in
  `public/components/*.js` export pure render functions returning HTML strings (escape with the local
  `escapeHtml`) plus `mount…Page` functions that bind events. Tests (`*.test.js`) run in vitest without a DOM and
  assert on the strings / pure helpers.
- Third-party browser code is served straight from `node_modules` (`/shared/maplibre`, `/shared/webauthn`), and
  `/shared/progression.js` is served from `dist/` — run `npm run build` after changing `src/progression.ts`.
- Routing: locale-neutral paths (`/home`, `/world`, `/activities/:id`…) defined in `public/app-locales.js` and
  mirrored in the server's SPA route list in `server.ts`. Add a screen in both places.
- Localization: write UI copy in English. A `MutationObserver` translates rendered text nodes to German through
  the `germanCopy` dictionary and `dynamicTranslations` regexes in `public/app-locales.js`; every new English
  string needs a German entry there. Landing page copy is separate (`src/landing/locales.ts`).
- Mutating `/api/*` calls get `X-CSRF-Token` from the wrapped `fetch` in `app.js`.
- Styling: CSS custom properties in `public/styles/design-tokens.css`; the app is dark-only.

### iOS (`ios/Staza`)

- `App/AppContainer` is the composition root (`APIClient`, `SessionManager`, `AuthService`). Feature models are
  `@MainActor @Observable final class XModel` with a `State` enum (`loading/loaded/failed`), created with an
  `APIClient` and tested in `StazaTests` with XCTest and a stub `HTTPTransport` (`TestSupport.swift`). No
  `ObservableObject`/Combine.
- Data refresh: after a mutation call `container.playerDataChanged()`; screens reload with
  `.task(id: container.dataRevision)`.
- Auth: native clients send `X-Staza-Client: native` + bearer token; a 401 refreshes once via
  `/api/auth/native/refresh` and retries.
- Design tokens: `DesignSystem/Tokens.swift` (`StazaColor`, `StazaSpacing`, `StazaRadius`, text styles mapped to
  Dynamic Type). Strings: `Resources/Localizable.xcstrings` (en, de); use `Text(verbatim:)` for data, not copy.
- Map overlay colors come from the server (`src/mapPalette.ts`, served with `/api/world/basemap`);
  `MapPalette.swift` holds fallback defaults. Web keeps an identical copy in
  `public/components/shared/map/staza-map-palette.js`, guarded by a test.

### Cross-platform parity

Most product work ships on Web and iOS together. Logic that must behave identically is ported by hand, not
shared: replay (`public/replay*.js` ↔ `ios/Staza/Features/Activities/Replay/*`), Skill Atlas lane layout
(`public/components/skill-atlas-layout.js` ↔ `SkillAtlasLaneLayout.swift` ↔ Android `SkillAtlasLaneLayout.kt`),
formatting, rarity. When you change one side, check the port. Commits are split per platform with a prefix:
`Web replay: …`, `iOS replay: …`, and `Design: …` / `Plan: …` for docs.

## Process rules

- **Feature lifecycle** (`.github/copilot-instructions.md`, `.github/skills/feature-lifecycle/SKILL.md`): after the
  user accepts an implementation plan, create `features/<kebab-name>/README.md` holding the full plan (Goal, Scope,
  Decisions, Implementation plan, Acceptance criteria, Validation), add a link to the root `README.md`
  `## Features` list sorted by directory name, and create a branch with exactly that name (no `feature/` prefix).
  Never overwrite an existing feature directory or branch; plan changes update the same README.
- **This is the only home for plans** (decided 2026-12-18). Skills that default elsewhere (e.g. superpowers
  brainstorming/writing-plans saving to `docs/superpowers/specs|plans/`) must write into
  `features/<name>/README.md` instead, and the work happens on the `<name>` branch, not on `main`.
  The one-file plans in `design-plans/` are historical; `design-plans/ios-design-backlog.md`
  stays as a backlog, but an item picked up from it becomes a feature.
- `NODE_ENV !== production` enables dev-only endpoints (`/api/dev/reset-data`, local dev sign-in on localhost);
  they must never be registered in production.

## Known inconsistencies (found 2026-12-18)

Rules in this repo contradict each other or are not followed. Ask the user which one wins instead of guessing:

1. **Where plans go — resolved: `features/<name>/` + same-named branch** (see Process rules). The three plans that
   were in `docs/superpowers/` now live in `features/`; they were built directly on `main`, so they have no
   branch.
2. **Feature index drift.** `features/` has entries missing from the root README (`skilltree` — a near-duplicate
   of `skill-tree` — and `milestone-15-5-activity-detail-update`, which has `plan.md` instead of `README.md`);
   `features/staza-landing-page-deployment/` is an empty directory. The README list is not fully sorted
   (`default-quests`, `hud`, `milestone-15-4-quaeldich-pass-import` are out of place).
3. **Branch names.** The skill forbids prefixes, yet `feature/poc`, `feature/osm-import-fix`,
   `features/milestone-15-5-activity-detail-update`, `claude/…`, `backup/…` exist.
4. **Feature lifecycle lives under `.github/`** (Copilot), so Claude Code does not load it as a skill; it only
   applies through this file.
5. **Design tokens differ between Web and iOS.** Accent: web `--accent-yellow` is `#e8b80a` (bright `#f5c823`);
   iOS `accent` is `#F5C823` and `#E8B80A` is only `accentPressed`. Text: web muted/subtle `#737880`/`#3c3f48`,
   iOS `#9AA0AA`/`#888D96` (raised for contrast). Surfaces `#111318`/`#171a20` vs `#15171C`/`#1C1F26`. Radii: web
   card/panel 12/16 px, iOS 16/24 pt. iOS's `Tokens.swift` claims to mirror Figma; the web file does not.
6. **Hard-coded values next to tokens.** iOS has ~28 literal paddings/corner radii (e.g. `.padding(.horizontal, 10)`)
   and `CollectibleMapIcons.foundColor` hard-codes `#E8B80A` instead of using the palette.
7. **Branding/terminology leftovers.** Milestone 14 made Staza/Activity canonical, but the root README title is
   still "Post-ride AR POC", `package.json` is `post-ride-ar`, the DB/user is `post_ride_ar`, and README API docs
   say "Ride summaries" / "Ride Detail". German Skill Atlas copy says "Fahrer" (rider) for all sports.
8. **iOS README layout is stale.** It lists `Quests` and `Profile` feature folders; both live in `Features/More`.
   Trailing-underscore names dodge clashes: `ProgressView_` is a view, but `SkillAtlasView_` is a decoded API
   model (the `/api/skill-tree` response), not a view. `escapeHtml` is copy-pasted into 17 web components.
