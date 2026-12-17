# #78 findings: Skill Atlas and Replay design review

Reviewed `ios/Staza/Features/SkillAtlas`, `ios/Staza/Features/Activities` (Rides list, ride detail, `ReplayView`) and `Activities/Replay` against `ios/Staza/DesignSystem`. Rendered at default size and accessibility5, EN and DE, with stub JSON. The MapLibre map can't render offline, so the HUD, timeline and result bar were rendered over a `StazaColor.map` block.

Fixed directly in 7a741b6 (no issue needed): the sport picker and cross-sport prerequisite chips showed English sport ids in de (they now use `addActivity.sport.*`); lane titles were ALL CAPS and clipped at AX5 ("FLOW" cut off, "EXPLO…"); they're sentence case now and capped at xLarge like the nodes. Also the de loading string's ellipsis spacing.

Checked and fine: en/de strings exist for every atlas/replay key; Skill Atlas node state shows without colour (checkmark fill, "N SP" pill, crown, lock/check on prerequisites; connectors solid / dotted / thin); Flowline gap has a sign (−/+) as well as green/red; node and HUD VoiceOver labels exist; the HUD is capped at accessibility2 by design.

Suggested order: 1 and 2 (high), then 3, 4, 5, 6.

---

## 1. iOS: ride detail and Rides list at accessibility text sizes

**Severity:** high (unreadable at AX sizes)
**Labels:** accessibility, ios

## Context
At accessibility5 the replay's "On this ride" rows, the Flowline rows and the Rides list have the same problem as Home and Progress before #72: a fixed HStack squeezes the title column until words break per syllable ("Mo/un-/tain pas/s", "43/2/m", "Hor-/nisg…"), the trailing XP truncates to "+100…" / "+1,…", and the Flowline verdict to "New b…". The result bar docked on the map is not capped (the HUD is capped at accessibility2): its level column shrinks to "L…", the chips to "+1 Skill…", and the facts line and "See what you collected" link truncate. The play button keeps a 44-pt frame, but its `.title3` glyph scales past the circle and clips.

## Scope
- `RideCollectionSection` (`ReplayHUDViews.swift`): at `dynamicTypeSize.isAccessibilitySize`, stack the trailing XP/state under the title (as #72 did for Progress recent activity), let names wrap (lineLimit 3), and put the category and elevation on one line that can wrap.
- Flowline rows: name lineLimit 2+, stats and verdict under the name at AX sizes.
- `ReplayResultBar`: cap it like the HUD (`...accessibility2`), or let it reflow vertically (XP, then level, then chips); the map panel's fixed 480-pt height has to fit it.
- Play button: size the glyph with `@ScaledMetric` capped to the circle, or cap the control row.
- Rides list `rowCard` and `summaryRow` (`ActivitiesView.swift`): same treatment (title wraps, XP under it; the stat tiles stack at AX sizes).

## Acceptance criteria
- At accessibility5 in EN and DE: no mid-word breaks, and no number or label is truncated in the ride detail, the result bar or the Rides list.
- Default-size renders unchanged.

---

## 2. iOS: Skill Atlas node sheet at accessibility text sizes

**Severity:** high (the sheet is the accessible way into the tree, since the tree is capped at xLarge)
**Labels:** accessibility, ios

## Context
`SkillAtlasNodeDetail` puts the glyph, the name/reward column and the state chip in one HStack. At accessibility5 the name breaks mid-word ("Rush/er II"), the reward label wraps one word per line, and the state chip truncates ("Rea…"). The prerequisite chips sit in a horizontal ScrollView and are cut off at the screen edge ("Requires: Rusher…"). The tree caps nodes at xLarge on purpose, so this sheet is where large-text users read a node, and it needs to hold up there.

## Scope
- Header: `ViewThatFits` or an AX-size branch that stacks glyph, then name + reward, then state chip.
- Prerequisites: wrap (flow layout or VStack) at AX sizes instead of scrolling sideways.
- Requirement rows: at AX sizes, the "10 / 10" value goes under the label.

## Acceptance criteria
- At accessibility5 in EN and DE: name, reward, state and every prerequisite are fully readable without horizontal scrolling.

---

## 3. iOS: loading placeholders on Skill Atlas, ride detail and Rides

**Severity:** medium (consistency with #73)
**Labels:** ios

## Context
#73 replaced the spinner on Home and Progress with a redacted sample layout. Skill Atlas (`SkillAtlasView`, "atlas.loading"), the Rides list (`ActivitiesView`), the ride detail (`ActivityDetailView`) and the replay map (`ReplayView`, three `StazaLoadingView`s, two of them inside the map block) still show the spinner. The whole layout then appears at once.

## Scope
- Skill Atlas: placeholder `SkillAtlasView_` (header, a few "next up" chips, a small lane tree) rendered with `.stazaLoadingPlaceholder("atlas.loading")`. `SkillAtlasModel` only shows the spinner when `atlas == nil`, so it needs a `showsPlaceholder` like `ProgressDashboardModel`.
- Rides: placeholder summary and three rows.
- Ride detail: the 480-pt `StazaColor.map` block with a redacted dock and a redacted "On this ride" section. Inside the map, show a quiet map-tinted block (no spinner) while the basemap loads.
- Sample content goes next to the existing ones in `LoadingPlaceholders.swift`.

## Acceptance criteria
- No `StazaLoadingView` left on these screens; nothing jumps when data arrives; VoiceOver reads one loading label per screen.

---

## 4. iOS: Replay contrast, touch targets and marks that rely on colour

**Severity:** medium
**Labels:** accessibility, ios

## Context
- Moments and Flowlines the replay hasn't reached yet are drawn at `opacity(0.55)` (`RideCollectionSection` rows and Flowline rows, before playback and after a seek). `textMuted` at 55 % on `surface` is about 2.8:1, and `textSubtle` descriptions are lower. The Skill Atlas's "distant" nodes use the same 0.55 on `textMuted` labels. Both are below the 4.5:1 that `textSubtle` is meant to guarantee.
- Small targets: the result bar's close button is 32×32, "See what you collected" is a caption-sized text button, and the timeline scrubber's drag area is 18 pt tall.
- Timeline marks are told apart mainly by colour: collectible = accent 12 pt, revisit = gold `#C9B46A` 10 pt (close to the accent), stop = grey 9 pt.
- `HUDStyle` hard-codes its colours (panel, track, teal, behind, revisit, stop), and `HUDPanel.panelBackground` duplicates `HUDStyle.panel`. That's fine as a web match, but they belong in `StazaColor` (`replay*`) so they're tracked with the tokens.

## Scope
- Show "not reached yet" without dropping text below 4.5:1: dim only the icon/marker, or use `textSubtle` for the title, and keep the 0.55 off the text. Same for distant atlas nodes.
- Close button and "See what you collected" at least 44×44 hit area (`contentShape` + frame); timeline hit area 44 pt tall (visual bar unchanged).
- Timeline marks get a shape difference as well (e.g. revisit = ring, stop = small square), matching the map icons from #75.
- Move the HUD colours into `StazaColor` and remove the duplicate.

## Acceptance criteria
- All replay text is at least 4.5:1 in every playback state.
- Every tappable replay control has a hit area of at least 44 pt.
- The timeline marks can be told apart in greyscale.

---

## 5. iOS: Replay units, labels and copy

**Severity:** medium (mixed units are visibly wrong for US-English players)
**Labels:** ios

## Context
- Mixed units: Flowline rows format length with `StazaFormat.distance` (miles in en-US: "1.3 mi") but speed is hard-coded "km/h" in the same line ("1.3 mi · 4:00 · 30.2 km/h"). The HUD distance (`ReplayHUD.distanceLabel`), "1.0 / 2.0 km" (`replay.run.of`), `replay.run.kmh`/`replay.run.avg` and the elevation "m" are always metric, while the result bar facts say "23.2 mi". Pick one rule (follow the locale's measurement system everywhere, or metric everywhere like the web) and apply it to the HUD, the rows and the result bar.
- Skill Point casing: "+1 Skill Point" (`replay.result.skillPoints`) and onboarding/quest copy use the web's "Skill Point(s)", while the atlas says "3 skill points available" and "Cost: 2 skill points". Decide whether it's a proper game term (like "Skill Atlas") and make both platforms consistent.
- de uses both "Replay" ("Replay-Position", "für den Replay") and "Wiedergabe" ("Spielt die Wiedergabe ab…"); pick one (gender: "das Replay").
- The map labels (`ReplayOverlayViews.swift`: title 16 pt, detail 12 pt, XP 22/15 pt, gate 20/16 pt) use fixed `systemFont` sizes. Only `meta` goes through `UIFontMetrics`. Scale them with `UIFontMetrics` up to a cap, like `meta`.

## Scope
- The four points above.

## Acceptance criteria
- In en-US one ride shows a single unit system across HUD, timeline rows and result bar; de shows metric.
- Skill Point casing is the same on the atlas, the replay result and onboarding.
- de uses one word for replay.
- Map label text scales with Dynamic Type up to a cap.

---

## 6. iOS: Skill Atlas polish (header, VoiceOver, untranslated content, error text)

**Severity:** low
**Labels:** ios

## Context
- The header card reads the balance twice: the hero "3" next to "3 skill points available". With `.combine`, VoiceOver says "3, Skill Atlas, 3 skill points available, Earned, 5, …". Either drop the number from the headline ("Skill points available") or give the card one accessibility label.
- Lane titles sit on the hub → lane connectors (the dotted line runs through "Erkunden" and "Ausdauer"). The label's canvas background (as on node names) would fix it.
- The "Next up" chip glyph is a fixed 28 pt while its text scales (tiny icon beside huge text at AX5).
- Node names, descriptions, grant labels and requirement labels come from `src/skillTree/catalog.ts` in English only, on the web too. In de the atlas is half English ("Rusher II", "Places", "Unlocks Flow Quest"). This needs localized catalog strings server-side (or keys the clients translate). Cross-platform, so maybe a separate backend issue.
- Error messages: `APIError.errorDescription` is English only and `.decoding` includes the raw decoder dump ("The response could not be read: DecodingError.dataCorrupted … NSCocoaErrorDomain Code=3840 …"), shown verbatim by `StazaErrorView` on Rides, the ride detail and Home. `SkillAtlasModel.unlockError` also shows server/transport text as is. Map errors to localized, user-facing copy; keep the detail for logs.

## Scope
- The points above (the catalog localization can be split off).

## Acceptance criteria
- VoiceOver reads the header balance once; lane titles stay clear of connectors; error states show localized, non-technical copy in en and de.

---

## 7. iOS: Home and Progress layout at accessibility text sizes

**Severity:** high (carried over from #72, #73 and #76; not fixed by them)
**Labels:** accessibility, ios

## Context
Seen at accessibility5 by earlier agents (notes for #72/#76), and still there:
- Home "Up next": the "12/30 km" progress chip is overlapped by "+200 XP".
- Home recent-activity card header: title and date squeezed to per-syllable lines, XP truncated to "+1,0…".
- Home Skill Atlas tile and Achievements tile: labels hyphenate mid-word.
- Progress Milestones tiles ("Plac/es") and Lifetime labels ("Col-/lectible/s") break mid-word.

## Scope
- Same approach as #72 and issue 1 above: at `dynamicTypeSize.isAccessibilitySize`, move trailing values under the title, allow multi-line titles, and stack tile grids into one column (or use `ViewThatFits`) so labels never break inside a word.

## Acceptance criteria
- Home and Progress at accessibility5 in EN and DE: no overlap, no mid-word breaks, no truncated numbers.
- Default-size renders unchanged.
