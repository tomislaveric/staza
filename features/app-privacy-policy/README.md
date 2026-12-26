# app-privacy-policy

The privacy policy of the Staza app and its server, as public pages of the landing page.

**Status:** written on 2026-12-26, not published yet. The user starts the "Deploy landing" workflow.

## Goal

The app needs its own policy before the App Store release, and Garmin's developer application asks for a public privacy page. It says
what the code really does; what is missing is listed under [Gaps](#gaps) and not claimed in the text.

## Scope

| Part of this feature | Not part of it |
|---|---|
| Policy in German (binding) and English, linked in every footer | Closing the gaps in server and app |
| The sentence in the website policy that announced it | Terms of use, App Store privacy labels |

## Decisions

- Pages: `/de/app-datenschutz/` and `/app-privacy/`, page `appPrivacy` in `src/landing/legal.ts`, same template as the other legal pages.
- From the user, 2026-12-26: contracts for processing on behalf exist with Contabo (app server) and ALL-INKL (email). The one with
  ALL-INKL was read: it covers email routing, IP addresses and log files, with data centres in Germany only.
- From the contract with Contabo: Contabo France SAS in Lauterbourg is the subcontractor for running the data centre.
- Calls made while writing, open to correction: Garmin gets a section that says it is planned and not
  available yet.
- There are no backups of the production database yet (user, 2026-12-26), so the policy does not mention any. Once they exist, it has to name
  how long deleted data stays in them.
- Whoever changes what the app stores, sends or loads changes the policy too.

## Where the statements come from

| Statement | Source |
|---|---|
| Account, codes, sessions, passkeys, security events | `src/auth.ts`, `src/persistence/migrations.ts` |
| The uploaded file is deleted after reading; heart rate and the like are not stored | `src/server.ts`, `src/fit.ts`, `src/trackFile.ts`, `src/domain.ts` |
| Notifications | `src/push/`, `ios/Staza/Core/Push` |
| Map: loaded by the phone from OpenFreeMap | `src/config.ts`, `LightRideModel.swift`, `LitWorldTiles.swift` |
| OpenFreeMap: operator, log files, Cloudflare | https://openfreemap.org/privacy/ as of 2026-12-17 |
| Email through ALL-INKL, server at Contabo | DNS and IP address records, 2026-12-26 |

## Implementation plan

1. [x] Tests: both languages, links in every footer, recipients, planned Garmin import.
2. [x] Texts and paths in `legal.ts`, footers in `index.html` and `legal.html`, label in `locales.ts`.
3. [x] Website policy links to the policy of the app.
4. [ ] The user checks the texts, a lawyer if wanted, then deployment.

## Gaps

Found in the code. Gaps 1 and 2 were closed on 2026-12-26 with [sign-in-data-retention](../sign-in-data-retention/README.md), and the
policy names the periods.

1. Closed: expired codes, sessions, login challenges and security events were never deleted. Codes sent to an address without an account
   stayed for good.
2. Closed: deleting an account left the email address in `auth_rate_limits` and did not revoke the
   access at Strava. Strava has since been removed from app and server altogether.
3. A single activity cannot be deleted in the app.
4. The data export lacks tracks, titles, highlights, passkeys and sessions.
5. Closed with [app-store-privacy](../app-store-privacy/README.md): the app did not link to the policy and had no privacy manifest.
6. Closed there too: the text for asking for the location was wrong. It stays, reworded, because MapLibre contains code for it.

## Open for the user

- Set up backups of the production database, then add their retention to the policy.
- Log files of Caddy and Docker on the server: what do they hold, and for how long? The user is finding out. The Compose files set no limit.
- Location of the server: Germany according to the user, but the network route to `play.staza.world` runs through Contabo France in
  Lauterbourg. To be checked in the customer portal; the policy names no location, only the subcontractor.
- The contract with Contabo lacks IP addresses, authentication data and location data (tracks). Uploaded files can also hold heart rate, which
  the server receives but does not store. It names the user as their own data protection officer, which a controller cannot be; the policy names none.
- Legal review: transfers to the USA (Apple, Cloudflare), legal bases, minimum age, whether sports data counts as health data.

## Acceptance criteria

- Both versions exist, link to each other and are linked from every page of the website.
- Every recipient the code talks to in production is named, with purpose, legal basis and retention.
- Nothing is promised that the code does not do.

## Validation

`npx vitest run src/landing src/landingPage.test.ts`, `npx tsc --noEmit`, `node scripts/export-landing.mjs`, the exported pages in a browser.
