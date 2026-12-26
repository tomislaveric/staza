# sign-in-data-retention

What is left of a sign-in disappears by itself, and a deleted account leaves its email address nowhere. Strava is gone from app and server.

**Status:** approved by the user on 2026-12-26, built and tested the same day, not deployed.

## Goal

Close the first two [gaps](../app-privacy-policy/README.md#gaps) found while writing the privacy policy of the app, so that the policy
can name fixed periods before the App Store release.

## Scope

| Part of this feature | Not part of it |
|---|---|
| Automatic cleanup of the tables behind the sign-in | Deleting single activities, a fuller data export |
| Rate limits when an account is deleted | Backups and log files of the server |
| Removing Strava from app, server and settings | Garmin for everyone |
| Both languages of the app policy | |

## Decisions

Periods, from the user, 2026-12-26:

| Data | Deleted |
|---|---|
| `email_codes`, `auth_challenges`, `deletion_intents` | once used or expired |
| `auth_rate_limits` | once the 10-minute window is over |
| `sessions` | once revoked or past `absolute_expires_at` (30 days) |
| `security_events` | after 90 days |

- The server cleans up when it starts and then every hour. The policy promises 24 hours, which leaves room for an outage. A cron job would be
  one more part to deploy; cleaning up at the next sign-in would give no fixed period.
- A session is never deleted because of `expires_at`: that is only the 15-minute access token. The row, with the hash of the previous
  refresh token, stays as long as the session lasts, so a replayed refresh token still revokes it.
- Deleting a session also deletes its push devices (`ON DELETE CASCADE`). Such devices got no notifications anyway.

### Strava

From the user, 2026-12-26: the connection goes completely, and with it everything that belongs to it. The first version of this feature revoked
the access when an account was deleted; that is no longer needed.

- Migration `103_remove_strava` drops the connections with their tokens. It does not revoke them at Strava: whoever had connected an account
  removes Staza in Strava's settings, or the user deletes the API application there.
- Activities already imported stay, with the source `strava`. It tells them from an upload of the same ride, so that no duplicate arises.
- With Strava goes its exception that the first three activities may be older than the account. New players cannot add older rides on
  production; whether they should is open.

## Implementation plan

1. [x] `AuthService.deleteExpired()` and an hourly run in `server.ts`, with tests.
2. [x] `confirmDeletion` removes the rate limits of the address.
3. [x] Strava removed: `src/strava/`, its routes, settings and tables, `Features/StravaImport` and its strings in the app.
4. [x] App policy in German and English, gaps in `features/app-privacy-policy/README.md`.

## Acceptance criteria

- After a cleanup only usable codes, challenges, intents, sessions and running rate limits are left, and no security event older than 90 days.
- A replayed refresh token still revokes its session after a cleanup.
- After deleting an account, its email address is in no table.
- Neither app, server nor policy offers or mentions Strava; activities imported from it are still there.
- The policy says what the code does.

## Validation

`npx vitest run src`, `npx tsc --noEmit`, and against a disposable database `TEST_DATABASE_URL=… npm run test:persistence`. iOS: the unit tests of the scheme `Staza`.
