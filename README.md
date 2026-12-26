# Staza

- Geh raus und erleuchte deine Welt.
- Jede Aktivität wird ein Video mit deinem persönlichen Höhepunkt.
- Pässe, Burgen und Gipfel sammelst du unterwegs.
- Mit der Taschenlampe spürst du auf, was noch im Dunkeln liegt.
- Erhalte ein personalisiertes Highlight-Video.

Staza is a free, mobile-only app: iOS first, Android later. The plan, the decisions and what is still missing are in
[Light up your world](features/light-up-your-world/README.md).

## Features

- [App privacy policy](features/app-privacy-policy/README.md) — what the app and its server process, as public pages in German and
  English, and the gaps found on the way.
- [App Store privacy](features/app-store-privacy/README.md) — links to the policy in the iOS app, the privacy manifest and the answers for
  the App Store privacy labels.
- [Garmin import](features/garmin-import/README.md) — new activities arrive from Garmin by themselves and a notification opens their
  video. Built for one's own account on DEV; a real iPhone and Garmin for everyone are open.
- [Light ride replay](features/light-ride-replay/README.md) — the video: the real city lights up behind the player, in a
  selectable light style, and can be shared.
- [Light up your world](features/light-up-your-world/README.md) — the overall concept, including the collection and the
  flashlight, which are not built yet.
- [Lit world](features/lit-world/README.md) — a dark map on which every activity glows in its light style.
- [Neon landing page](features/neon-landing-page/README.md) — the public page in the look of the app, with films made by the app.
- [Neon look](features/neon-look/README.md) — one look for the whole app, from the icon to the shared video: light in the dark.
- [New activity flow](features/new-activity-flow/README.md) — from a new activity to its video, to sharing it and to the
  world. Automatic import and notifications: see Garmin import.
- [Personal highlights](features/personal-highlights/README.md) — every activity gets its own high point (milestone,
  record or best stretch), celebrated in the video where it happened.
- [Remove the old game](features/remove-old-game/README.md) — what was deleted, and why the database starts over.
- [Sign-in data retention](features/sign-in-data-retention/README.md) — what is left of a sign-in is deleted by itself, and a
  deleted account leaves its email address nowhere. Strava is gone from app and server.

[`features/`](features/) also holds the plans of the parts underneath: accounts, imports, deployment and the landing page.

## Run locally

Requirements: Node.js 22+ and Docker for PostgreSQL 16 (or your own PostgreSQL 16+).

```bash
npm install
docker compose up -d postgres
export DATABASE_URL=postgresql://staza-user:staza-pw@localhost:5432/staza-db   # or set it in .env
npm run migrate
npm run dev
```

The server listens on `http://localhost:3000`. It reads an optional `.env` in the project root; `.env.example` lists the
settings, including those for the notifications and the own Garmin account.

A database from the former game has to be reset once: `npm run reset:database -- --delete-everything`. This deletes every
account and activity in it; the imported places stay.

The iOS app is in [`ios/`](ios/README.md): open `ios/Staza.xcodeproj` and run the scheme `Staza` in the simulator to use
the local server. The Android app is in [`android/`](android/README.md).

## Places to collect

Passes, castles, peaks and other places are in the PostgreSQL table `collectibles`. They come from two imports. Both are
started by hand, can be repeated safely and never delete a place.

| Source | Command | Content | License |
|---|---|---|---|
| [quäldich.de](https://www.quaeldich.de) | `npm run import:quaeldich` | Mountain passes | ODbL 1.0 |
| OpenStreetMap and Wikidata | `npm run import:osm-wikidata` | Peaks, castles, viewpoints, waterfalls and other places in Germany | ODbL 1.0, © OpenStreetMap contributors |

- `-- --dry-run` shows what would change without writing; `-- --snapshot <file>` reads a local file.
- The OpenStreetMap import needs a snapshot. Create it with `npm run extract:osm-germany [path/to.pbf]`; this needs
  `osmium-tool` and the [Geofabrik extract](https://download.geofabrik.de/europe/germany-latest.osm.pbf).
- Attribution to quäldich.de, with a link to the pass, must stay visible in the app. Only name, position, height and ID are
  imported. Do not replace the import by scraping the website without a new license review.
- For the servers, see the deployment guide: [OpenStreetMap](ops/app/README.md#manual-osmwikidata-collectible-import),
  [quäldich](ops/app/README.md#manual-quäldich-import).

## API

The endpoints behind the video, the world, the import and the notifications. All need a signed-in player.

- `POST /api/activities/import` — multipart field `fit` (a FIT or GPX file) and header `Idempotency-Key`; stores the activity with its collected
  places and personal highlights.
- `GET /api/activities` — completed activities, newest first.
- `GET /api/activities/:id` — one activity with collected places and `highlights`.
- `POST /api/activities/:id/light-style` — sets `lightStyle` (`sodium`, `neon`, `aurora` or `ember`). New activities start
  in the style chosen last.
- `GET /api/world/lit` — everything the player has lit: simplified tracks, light style and collected places, oldest first.
  Tracks include the area around home, so never show them to others.
- `GET /api/player/profile` — name, distance, number of activities and of different places.
- `PUT /api/push/device` — body `{ token, bundleId, locale }`; registers the iPhone for notifications.

On DEV and locally the server can also fetch new activities from one's own Garmin account, without a request: it asks every
5 minutes, imports them and sends a notification when a video is ready. Settings and keys:
[deployment guide](ops/app/README.md#notifications-and-garmin).

## Deployment

A push to `main` deploys to DEV and migrates its database. PROD is deployed separately. See
[`ops/app/README.md`](ops/app/README.md).
