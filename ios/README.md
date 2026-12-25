# Staza iOS

Native SwiftUI app shell. Open `Staza.xcodeproj` in Xcode 16+.

- **Minimum iOS:** 17.0 (Observation framework, `.xcstrings` catalogs)
- **Bundle identifier:** `world.staza.app` (tests: `world.staza.app.tests`)
- **Dependencies:** MapLibre Native (SPM, `maplibre-gl-native-distribution` 6.31.0) for the activity replay map

## Layout

- `Staza/App` – entry point and composition root (`AppContainer`)
- `Staza/Features` – feature screens: `Shell` (`TabView`), `Auth`, `Home`, `World` (Explore route planner), `Quests`,
  `SkillAtlas`, `LitWorld` (My World), `Progress` (hidden for now), `Activities` (detail, replay), `AddActivity` (`.fit` import), `StravaImport`,
  `Profile`, and `More`
- `Staza/Features/SkillAtlas` – the atlas is drawn as portrait branch lanes per sport.
  `SkillAtlasLaneLayout` places the nodes (Android has a matching port), the lane tree draws
  the connectors, and a node opens a detail sheet.
- `Staza/Core/Networking` – async/await `APIClient`, `TokenProvider` boundary
- `Staza/Core/Auth` – Keychain credentials, `SessionManager`, observable `AuthState`
- `Staza/Core/Formatting` – locale-aware number/date/distance formatting
- `Staza/DesignSystem` – color, type, spacing tokens and shared components
- `Staza/Resources` – `Localizable.xcstrings` (en, de) and assets

## Configuration

| Scheme | Run / Archive config | Server | Bundle ID | Name on device |
| --- | --- | --- | --- | --- |
| `Staza` | Debug / Release | localhost in the simulator, DEV on a device / production | `world.staza.app` | Staza |
| `Staza Dev` | Dev / Dev | `https://dev.play.staza.world` | `world.staza.app.dev` | Staza Dev |

- **DEV builds:** archive the `Staza Dev` scheme and upload it to internal TestFlight only.
  It uses `Staza-Dev.entitlements` (`webcredentials:dev.play.staza.world`).
- **Releases:** archive the `Staza` scheme (Release, `https://play.staza.world`), test it in
  TestFlight, then submit that same build for review.
- **Passkeys:** each server's `APPLE_APP_IDS` must list its app: `XA7W2473SC.world.staza.app.dev`
  on DEV and `XA7W2473SC.world.staza.app` on production.

The `STAZA_API_BASE_URL` environment variable overrides the server, but only when Xcode
launches the app; archived builds never see it.

## URL scheme and document types

- **Strava:** `ASWebAuthenticationSession` uses the `staza` callback scheme (`staza://strava`). The
  scheme does not need to be registered in `Info.plist`. The app finishes linking with
  `POST /api/integrations/strava/native/complete`.
- **`.fit` files:** `Staza-Info.plist` declares the imported type `world.staza.app.fit`
  (extension `fit`, MIME `application/vnd.ant.fit`) and a viewer document type. Files from
  open-with and the share sheet arrive through `onOpenURL` and are staged by `AppContainer.receive`.
  Picked and shared files are copied to `tmp/fit-imports` and uploaded as a streamed multipart file
  (`URLSession.upload(fromFile:)`), using one `Idempotency-Key` per selected file.
- **Data refresh:** mutations call `AppContainer.playerDataChanged()`, and screens reload with
  `.task(id: container.dataRevision)`.

## Auth notes

Requests send `X-Staza-Client: native` and `Authorization: Bearer`. On a 401 the
client refreshes via `POST /api/auth/native/refresh` (rotating stored credentials)
and retries once. A failed refresh, or a still-unauthorized retry, clears the Keychain and
publishes signed-out state.

## Tests

```
xcodebuild test -project Staza.xcodeproj -scheme Staza \
  -destination 'platform=iOS Simulator,name=<available iPhone simulator>'
```
