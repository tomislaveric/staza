# iOS design backlog

Started 2026-12-16, after the iOS design review. Each item is small enough for its own plan in this
folder (same format as `load-app-fonts.md`) once it is picked up. GitHub tracking: epic #80 (iOS design).

## Now

- [ ] **Build and check the 2026-12-16 design pass** (#71)
  - What changed: tokens (surfaces, `textSubtle`, legendary colour), sentence-case section headers and
    labels, `TrailProgress`, Home order (Recent activity moved up, Summary removed), the + button only
    on Home and Progress, copy fixes (en, de), and the app icon from `public/assets/favicon.svg`.
  - Done when: the app builds, the Home and Progress previews look right in EN and DE, and
    `ios/.design-backup/` is deleted.

- [ ] **Make level progress at large text sizes fit** (#72)
  - Where: `LevelHeroCard` in `ios/Staza/Features/Home/HomeComponents.swift`.
  - Change: wrap the number and the XP column in `ViewThatFits`, falling back to a vertical stack.
  - Done when: no clipping or overlap at the largest accessibility text size.

- [ ] **Show loading placeholders instead of spinners** (#73)
  - Where: Home and Progress (`StazaLoadingView`).
  - Change: render the loaded layout with sample content and `.redacted(reason: .placeholder)`.
  - Done when: nothing jumps when data arrives.

- [ ] **Sign-in screen in the Staza look** (#74)
  - Where: `ios/Staza/Features/Auth/AuthView.swift` (`AuthLogoMark`, header copy, mode picker).
  - Change: use the S-trail mark from `favicon.svg` instead of the mountain symbol. Replace "Sign in
    or create an account to continue" with what Staza does. Drop the Sign in / Register switch if
    `AuthFlowModel` treats both modes the same (check first).
  - Done when: sign-in matches the web mark, and a new user can still register.

## Next

- [ ] **Rarity without relying on colour** (#75)
  - Where: `StazaChip`, collectible map icons (`CollectibleMapIcons.swift`), `ActivityStyle.tint`.
  - Change: add a second signal (for example 1 to 4 pips or an icon per rarity). Chips keep either
    the tinted fill or the tinted border, not both.
  - Done when: rarities can be told apart in greyscale.

- [ ] **One type voice for numbers, matched to the web** (#76)
  - Context: the web defines `--font-display: "Barlow Condensed"`, `--font-mono: "DM Mono"` and
    `--font-body: Inter` (`public/styles/design-tokens.css`). iOS uses SF Pro throughout.
  - Decide: bundle Barlow Condensed for display numbers and titles on iOS (it's OFL-licensed), or
    keep SF Pro Condensed. Either way, every metric style (`metric`, `metricSmall`, XP values)
    uses the same condensed face.
  - Depends on: `load-app-fonts.md` (the web doesn't load its fonts yet either).
  - Decided (#76): SF Pro Condensed (`.width(.condensed)` on text styles, tabular digits); the repo only has Barlow Condensed as split-subset WOFF2, which iOS can't load.

- [ ] **XP payoff moment after an import** (#77)
  - Where: the end of the Add Activity / import flow (look at the flow first).
  - Change: one orchestrated sequence. The trail marker moves forward by the XP earned, the level
    count goes up, and a haptic plays if you level up. Respects Reduce Motion.

- [ ] **Review Skill Atlas and Replay screens** (#78)
  - Not covered by the 2026-12-16 review.

## Later

- [ ] Android launcher icon from `favicon.svg` (Android implementation hasn't started).
- [ ] Outdoor readability: consider a light summary or replay screen if players report glare.
