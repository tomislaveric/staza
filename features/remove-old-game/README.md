# remove-old-game

Everything that does not belong to the new Staza is deleted.

**Status:** built on branch `remove-old-game`; the Android app has not been compiled. The state before is kept as the git tag `before-old-game-removal`.

## Goal

The repository only holds what the new app needs: import an activity, find visited places and personal highlights, show
the light ride and the lit world, and manage the account. Concept: [light-up-your-world](../light-up-your-world/README.md).

## Decisions

Decided by the user, 2026-12-25:

- Everything old goes now. This replaces "hide first, delete after a test with real players" in the concept.
- The app is not in use. A hard reset of the database is allowed, and no migration of existing data is needed.

Consequences, chosen while building:

- The Explore map goes too, before the collection and the flashlight exist. The place catalogue and its imports stay.
- The old map replay goes. An activity opens its light ride directly.
- The app has three tabs: World, Activities, Profile. Collection follows as its own feature.
- The database starts with one migration that creates only what is needed. A database from before has to be reset with
  `npm run reset:database`. The migration refuses such a database instead of changing it. The reset keeps the imported places.
- Without the web app there are no cookies, no CSRF token and no separate web session: every session uses a bearer token and a
  refresh token.
- The server no longer serves its own map colours; the app only needs the address of the map style.
- Plans of deleted features are deleted too. The tag still has them.

## Scope

| Goes | Stays |
|---|---|
| XP, levels, quests, Skill Atlas, capabilities, rewards | Activities, collection events, personal highlights |
| Flowlines: detection, catalogue, import, reveals | Place catalogue, OSM/Wikidata and quaeldich import |
| Route planning, Explorations, routing client | Light ride, lit world, map style |
| GoPro video, HUD rendering, sync validation, jobs, FFmpeg | FIT, GPX and Strava import |
| Web app | Landing page, passkey and app link files |
| iOS: Home, Explore, Skill Atlas, Progress, Quests, map replay | iOS: sign-in, import, profile, export and deletion |
| Android Skill Atlas | Android shell |

## Implementation plan

1. [x] iOS
2. [x] Server
3. [x] Database
4. [x] Web app, Android, scripts, workflows, container
5. [x] Documents

## Acceptance criteria

- No code of the areas in the left column is left, and nothing refers to it.
- Sign-in, import, light ride, lit world, export and account deletion work in the simulator with an empty database.
- The server needs no FFmpeg.

## Validation

- All iOS and server tests, database tests with a disposable database, type check, container build if Docker is available.
