# neon-landing-page

A new landing page in the look of the app: light in the dark, simple, animated.

**Status:** design approved by the user on 2026-12-25, live on staza.world since 2026-12-26. Imprint and privacy policy added on 2026-12-26. Look: [neon-look](../neon-look/README.md). Concept:
[light-up-your-world](../light-up-your-world/README.md).

## Goal

The page still sold the former game (XP, quests, levels) and its buttons led to the deleted web app. Someone who is active outdoors
should understand within seconds what Staza is now and look forward to the app.

## Scope

| Part of this feature | Not part of it |
|---|---|
| Content, design and animations of `public/landing`, English and German | Privacy policy of the app: see [app-privacy-policy](../app-privacy-policy/README.md) |
| Imprint and privacy policy of the website | |
| New logo and icon for the web | App Store link, waiting list, cookies, analytics |
| Films made by the app itself | Changes to the app |

## Decisions

Decided by the user, 2026-12-25: completely new design in the neon look, with animations, but simple and very modern. The main button says
**"Coming soon to the App Store"** and has no link; the link follows later.

Approved with the design:

1. **Start:** the film of the sign-in screen runs once and stays on its last picture. "Geh raus und erleuchte deine Welt."
2. **Your video:** a phone shows a light ride with its highlight. Gold, Neon, Aurora and Ember can be switched; the section changes its colour.
3. **Your world:** more and more trails light up while scrolling, with passes, castles and peaks.
4. **Flashlight:** visitors light up a dark map with mouse or finger and find outlines. Marked as coming, because it is not built.
5. **End:** one sentence, the same notice, a short footer.

Only trails and the main notice glow. With Reduce Motion there are finished pictures.

## Approaches

- *Real films plus drawing in the browser (chosen).* Start and phone show what the app really draws; world and flashlight react to
  the visitor and are drawn on a canvas.
- *Films only:* heavy and nothing to play with. *Everything drawn in the browser:* looks less like the app.

Changed while building: the design had the phone drawn in the browser. The film tool of the app can render one ride in all four styles, so
the phone shows the real video.

## Constraints

- No dependency, no request to other hosts, no inline script or style. `scripts/export-landing.mjs` stays the way to deploy.
- The films show an invented route along public streets. "OpenFreeMap © OpenMapTiles Data from OpenStreetMap" is readable next to them.
- Nothing is promised that does not exist: no store link, the flashlight is marked, the drawn map is called an example.
- Text contrast at least 4.5:1, keyboard and screen reader can use everything, no sideways scrolling from 320 px.

## What can go wrong

1. A browser refuses to play a film: the last picture is there.
2. JavaScript is off: all text and pictures are visible.
3. Dragging the flashlight on a phone must not block scrolling.
4. Animations stop when they are off the screen or the tab is hidden.
5. The style is switched while the next film still loads: the old one stays until then, at the same moment of the ride.

## Implementation plan

- [x] Films: `ios/StazaTests/LandingFilmTests.swift` renders the ride in four styles; H.264 files and posters in `public/landing/assets`.
- [x] Logo and icon for the web from `ios/design/render-brand.py`, picture for link previews.
- [x] Texts by key (`{{t:landing.…}}`) instead of searching English sentences in the page; tests for content, links and both languages.
- [x] `index.html`, `landing.css`, `landing.js`; delete the old pictures.
- [x] Look at it on phone and desktop in both languages, with Reduce Motion and without JavaScript; run the export.

## Acceptance criteria

- No XP, quest, level or link to `play.staza.world` is left on the page.
- Every text exists in English and German.
- The start film, the four styles, the world and the flashlight work on a phone and on a desktop.
- `node scripts/export-landing.mjs` succeeds, and all tests in `src` pass.

## Validation

`npx vitest run src`, `npx tsc --noEmit`, the export, and the exported page in a browser at 375, 768 and 1440 px.

Checked on 2026-12-25: built-in browser at 320, 375, 768 and 1440 px, Safari in the iPhone simulator with and without Reduce Motion. The page without
JavaScript and Reduce Motion on a tablet were checked with adapted copies. Not checked: Firefox, a real iPhone.

## Imprint and privacy policy

Asked for by the user on 2026-12-26, who supplied name, address and email. Texts: `src/landing/legal.ts`, template: `public/landing/legal.html`. German at
`/de/impressum/` and `/de/datenschutz/`, English at `/imprint/` and `/privacy/`, linked in every footer. German is binding.

- The policy covers the website only: no cookies, no storage, no analytics, nothing from other hosts. Whoever adds one of these changes the policy too.
- Host and mailbox: ALL-INKL.COM, read from the DNS records. Authority: LfDI Baden-Württemberg at its address since December 2025.
- `noindex`, because the imprint holds a private address.
- From the user: the host keeps its log files for 45 days (setting in its KAS; whoever changes it changes the policy too), VAT ID, no second way of contact.
- The contract for processing on behalf with the host exists (user, 2026-12-26). Open for the user: legal review.

## One address

`scripts/landing.htaccess` redirects `http://staza.world`, `http://www.staza.world` and `https://www.staza.world` to `https://staza.world` (asked for on
2026-12-26). DEV gets the same file: `http://dev.staza.world` goes to `https://dev.staza.world`, so it needs a valid certificate.

## Making the films again

```bash
cd ios && TEST_RUNNER_LANDING_FILM=/tmp/film xcodebuild test -project Staza.xcodeproj -scheme Staza \
  -destination 'platform=iOS Simulator,name=<iPhone>' -only-testing:StazaTests/LandingFilmTests
for s in sodium neon aurora ember; do
  ffmpeg -framerate 30 -i /tmp/film/$s/%04d.png -t 8 -c:v libx264 -preset slower -crf 31 -pix_fmt yuv420p -g 30 \
    -movflags +faststart ../public/landing/assets/ride-$s.mp4
done
ffmpeg -i /tmp/film/sodium/0106.png -q:v 4 ../public/landing/assets/ride-sodium.jpg
```

`start.mp4` is `ios/Staza/Resources/SignIn.mp4` as H.264, `start.jpg` its last picture. Logo and icon come from
`python3 ios/design/render-brand.py`.
