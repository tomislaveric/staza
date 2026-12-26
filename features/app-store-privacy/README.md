# app-store-privacy

What the Staza iOS app needs on privacy before it goes to the App Store.

**Status:** built on 2026-12-26, not committed. The policy pages have to be online before the app is submitted.

## Goal

Apple requires a link to the privacy policy in the app, a privacy manifest and answers for the privacy labels. All three say the same as the
[privacy policy of the app](../app-privacy-policy/README.md).

## Scope

| Part of this feature | Not part of it |
|---|---|
| Link to the policy on the sign-in screen and in the profile | The texts of the policy |
| `PrivacyInfo.xcprivacy` | Entering the answers in App Store Connect |
| The text for asking for the location | Closing the gaps of the policy on the server |
| Answers for the App Store privacy labels | Android |

## Decisions

- The German page opens when the app runs in German, the English one otherwise. The region does not matter. The links open in Safari.
- `NSLocationWhenInUseUsageDescription` stays, with a true sentence. The app never uses the location, but the MapLibre binary (6.31.0) refers
  to `CLLocationManager` and `requestWhenInUseAuthorization`, and
  [Apple](https://developer.apple.com/documentation/uikit/requesting-access-to-protected-resources) wants the text for APIs that only a
  library refers to. The app never shows it, because it never turns on the position on the map.
- Required-reason APIs in the app's own code: only the modification date of files in `TrailPictureCache.swift`, reason `C617.1` (files in the
  app's container). `CACurrentMediaTime` is not on Apple's list. MapLibre brings its own manifest.
- Health is not declared: heart rate in an uploaded file is read and thrown away at once, which Apple does not count as collecting.
- Product interaction is declared to be on the safe side: the server stores whether a player has looked at an activity.
- Whoever changes what the app or the server stores changes policy, manifest and labels together.

## Answers for App Store Connect

Privacy policy URL: `https://staza.world/app-privacy/` (English), `https://staza.world/de/app-datenschutz/` (German).
"Do you collect data from this app?" Yes. For each type: purpose **App Functionality** only, linked to the user **yes**, tracking **no**.

| Category | Type | What it is in Staza |
|---|---|---|
| Contact Info | Email Address | Account and sign-in codes |
| Identifiers | User ID | Account, display name |
| Identifiers | Device ID | Apple's identifier for notifications |
| Location | Precise Location | Tracks and visited places. Also counts when it comes from a file and not from the phone |
| Health & Fitness | Fitness | Sport, distance, elevation gain, times |
| User Content | Other User Content | Title and description of activities, light style |
| Usage Data | Product Interaction | Whether an activity was looked at |

Everything else: no. Garmin for everyone would not add a type as long as no heart rate or other health data is stored.

## Implementation plan

1. [x] `PrivacyPolicy.swift`, links in `AuthView.swift` and `ProfileView.swift`, string `privacy.policy`.
2. [x] `ios/Staza/Resources/PrivacyInfo.xcprivacy`.
3. [x] New text for the location in all three build configurations.
4. [ ] Put the policy online ("Deploy landing").
5. [ ] The user enters the answers in App Store Connect.

## Acceptance criteria

- Both links open the page in the language of the app.
- The manifest is in the app bundle and names no tracking.
- Policy, manifest and labels do not contradict each other.

## Validation

Done on 2026-12-26: iOS tests including `PrivacyTests`; in the simulator the sign-in screen opened the German page and the profile the
English one (both still 404 until the policy is online). Only an upload to App Store Connect shows whether Apple's
checks accept manifest and texts.
