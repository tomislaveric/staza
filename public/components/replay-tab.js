import { mountReplayMap, mountReplayStill } from "./activity-replay-map.js";
import { escapeHtml } from "./collected-list.js";
import { formatDistance, formatElapsed, formatSpeed } from "./world/route-format.js";
import { getAppLocale, translateAppText } from "../app-locales.js";
import { replayWallSeconds } from "../replay.js";
import { levelStateAt } from "./activity-outcome.js";
import { collectibleMoments } from "../replay-moment.js";
import { momentIconUrl } from "./replay-moment-overlay.js";
import { collectibleCategoryLabel, formatCollectibleDistance } from "./world/collectible-detail.js";
import { hudDistanceLabel, replayButtonState, routeDistanceAt, timelineMarks } from "../replay-hud.js";
import { formatGap, profilePoints, runVerdict } from "../replay-flowline.js";

const REWARD_WINDOW_MS = 1_500;
const XP_ANIMATION_MS = 420;

/**
 * Ride Detail replay: the shared Staza map with an activity route, position and collection.
 * While it plays, a small HUD on the map carries the live numbers (XP, level, distance, time of
 * day) and a timeline; when it ends, a slim result bar (`resultBar`, see `ReplayResultBar`) docks
 * at the bottom of the map, under the finished route.
 */
export const ReplayTab = ({ resultBar = "" } = {}) => `
  <section class="activity-replay activity-replay-map is-replaying" aria-label="Animated route replay">
    <div class="activity-replay-map-canvas staza-map" data-replay-map></div>
    <div class="replay-hud" aria-hidden="true">
      <div class="replay-hud-xp">
        <strong data-hud-xp>+0 XP</strong>
        <span class="replay-hud-track"><span data-hud-fill></span></span>
        <small data-hud-level></small>
      </div>
      ${FlowlineRunHud}
    </div>
    <div class="replay-dock" data-replay-dock>
      ${resultBar}
      <div class="replay-controls">
        <button class="activity-replay-play" type="button" aria-label="Play replay" data-replay-button="play" disabled>
          <img src="/assets/activity-detail-play.svg" width="16" height="16" alt="" data-replay-icon>
          <span class="activity-replay-speed" data-replay-speed hidden></span>
        </button>
        <div class="replay-timeline" data-replay-timeline role="slider" tabindex="0" aria-label="Replay position" aria-valuemin="0" aria-valuemax="100" aria-valuenow="0">
          <span class="replay-timeline-track"><span class="replay-timeline-fill" data-timeline-fill></span></span>
          <span class="replay-timeline-marks" data-timeline-marks></span>
        </div>
        <div class="replay-readout" aria-hidden="true">
          <strong data-hud-distance></strong>
          <small data-hud-time></small>
        </div>
      </div>
    </div>
  </section>
`;

/**
 * The HUD during a Flowline run, beside the compact XP HUD. The name leads, with the whole width to
 * itself. Line 2: the live numbers (speed, time, gap) and the distance, or the verdict once finished.
 * Line 3: a small Flowline tag, progress and elevation, or the result summary. Filled in by
 * `updateRunHud`.
 */
const PROFILE_WIDTH = 96;
const PROFILE_HEIGHT = 18;
const FlowlineRunHud = `
  <div class="replay-hud-run" data-run-hud>
    <div class="replay-hud-run-row">
      <strong class="replay-hud-run-name" data-run-name></strong>
      <small class="replay-hud-run-new" data-run-new hidden>New</small>
    </div>
    <div class="replay-hud-run-row">
      <div class="replay-hud-run-live" data-run-live>
        <span class="replay-hud-run-speed"><strong data-run-speed>0</strong><small>km/h</small></span>
        <strong class="replay-hud-run-time" data-run-time>0:00</strong>
        <small data-run-gap></small>
      </div>
      <strong class="replay-hud-run-verdict" data-run-result data-run-verdict hidden></strong>
      <small class="replay-hud-run-distance" data-run-distance></small>
    </div>
    <div class="replay-hud-run-row">
      <span class="replay-hud-run-kind">Flowline</span>
      <div class="replay-hud-run-progress" data-run-progress>
        <span class="replay-hud-run-track"><span data-run-fill></span></span>
      </div>
      <div class="replay-hud-run-elevation" data-run-elevation hidden>
        <svg viewBox="0 0 ${PROFILE_WIDTH} ${PROFILE_HEIGHT}" width="${PROFILE_WIDTH}" height="${PROFILE_HEIGHT}" aria-hidden="true">
          <polyline data-run-profile fill="none"></polyline>
          <line data-run-cursor y1="0" y2="${PROFILE_HEIGHT}"></line>
        </svg>
        <small><span data-run-elevation-now></span> <span data-run-gain></span></small>
      </div>
      <small class="replay-hud-run-summary" data-run-summary hidden></small>
    </div>
  </div>
`;

/** A static Staza map thumbnail showing the completed activity result (route + collected). */
export const ReplayStill = ({ canvasLabel = "Activity route", className = "" } = {}) => `
  <div class="activity-replay-still ${className}" data-replay-still role="img" aria-label="${canvasLabel}"></div>
`;

export const mountReplayStillCard = (host, replay, basemap) => {
  const container = host.querySelector("[data-replay-still]");
  if (!container) return () => {};
  const mounted = mountReplayStill({
    container,
    activity: replay.activity,
    activityResult: replay.activityResult,
    basemap
  }).catch(() => {});
  return () => mounted.then((instance) => instance?.destroy?.()).catch(() => {});
};

const plural = (count, word, formatNumber) => `${formatNumber(count)} ${word}${count === 1 ? "" : "s"}`;

/** "2 collectibles · 1 revisited · 11 Flowlines · 137 km": the one quiet facts line of the result bar. */
export const resultFactsLine = ({ collected = 0, revisits = 0, flowlines = 0, distanceMeters }, locale = "en") => {
  const formatNumber = (value) => new Intl.NumberFormat(locale, { maximumFractionDigits: 0 }).format(value);
  return [
    collected > 0 ? plural(collected, "collectible", formatNumber) : "",
    revisits > 0 ? `${formatNumber(revisits)} revisited` : "",
    flowlines > 0 ? plural(flowlines, "Flowline", formatNumber) : "",
    Number.isFinite(distanceMeters) && distanceMeters > 0 ? formatCollectibleDistance(distanceMeters, locale) : ""
  ].filter(Boolean).join(" \u00b7 ");
};

/**
 * The replay's result, docked at the bottom of the map once the replay ends: "+1,075 XP", the
 * level line with a thin bar, the Skill Point / quest chips, one facts line, and the actions.
 * Older activities without a frozen outcome fall back to the current progress for the level.
 */
export const ReplayResultBar = (activity, progress, { hasCollection = false } = {}) => {
  const locale = getAppLocale();
  const formatNumber = (value) => new Intl.NumberFormat(locale, { maximumFractionDigits: 0 }).format(value);
  const outcome = activity.replay?.outcome;
  const state = outcome ? levelStateAt(outcome, outcome.xp.total) : progress;
  const earnedXp = outcome ? outcome.xp.total : (activity.xpEarned ?? 0);
  const levelUp = outcome && outcome.progression.levelsGained > 0;
  const levelText = levelUp
    ? `Level ${formatNumber(outcome.progression.previousLevel)} \u2192 <b class="level-up-to">${formatNumber(state.level)}</b>`
    : `Level ${formatNumber(state?.level ?? 1)}`;
  const percent = Math.max(0, Math.min(100, (state?.progressToNextLevel ?? 0) * 100));
  const skillPoints = outcome?.progression.skillPointsEarned ?? 0;
  const questsCompleted = (outcome?.quests ?? []).filter((quest) => quest.result === "completed").length;
  const facts = resultFactsLine({
    collected: outcome ? outcome.collectibles.newCount : (activity.collectedCount ?? 0),
    revisits: outcome ? outcome.collectibles.revisitCount : (activity.revisitCount ?? 0),
    flowlines: outcome ? outcome.flowlines.completedCount : (activity.replay?.activityResult?.fartlekCompletions ?? []).length,
    distanceMeters: activity.distanceMeters
  }, locale);
  return `
    <div class="replay-result" data-replay-end role="group" aria-label="Ride result">
      <div class="replay-result-main">
        <strong class="replay-result-xp" data-result-xp data-activity-xp="${earnedXp}">+${formatNumber(earnedXp)} XP</strong>
        <div class="replay-result-level">
          <span data-level-label>${levelText}</span>
          <span class="replay-result-track" aria-hidden="true"><span data-level-fill style="width: ${percent}%"></span></span>
        </div>
        ${skillPoints > 0 ? `<button type="button" class="replay-result-chip" data-outcome-open-atlas data-skill-point-earned><span>+${plural(skillPoints, "Skill Point", formatNumber)}</span></button>` : ""}
        ${questsCompleted > 0 ? `<button type="button" class="replay-result-chip is-quest" data-outcome-open-progress data-quest-completed><span>${questsCompleted === 1 ? "Quest completed" : `${formatNumber(questsCompleted)} quests completed`}</span></button>` : ""}
      </div>
      <div class="replay-result-foot">
        ${facts ? `<p class="replay-result-facts">${facts}</p>` : ""}
        ${hasCollection ? '<button type="button" class="replay-result-link" data-replay-see-collection>See what you collected \u2193</button>' : ""}
      </div>
      <button class="replay-result-close" type="button" data-replay-end-close aria-label="Close result">\u00d7</button>
    </div>
  `;
};

/**
 * The collectible rows of "On this ride", in collection order: name, category, elevation, the
 * Wikidata description, XP (revisits earn none), and when the replay reaches them.
 */
export const rideCollectibleRows = (activityResult, { locale = "en" } = {}) =>
  collectibleMoments(activityResult, { locale }).map((moment) => ({
    id: moment.id,
    reachMs: moment.timestampMs,
    name: moment.name,
    category: moment.category,
    categoryLabel: collectibleCategoryLabel({ primaryCategory: moment.category }),
    elevationMeters: moment.elevationMeters,
    description: moment.description,
    xp: moment.repeat ? 0 : moment.xp,
    repeat: moment.repeat
  }));

/** A row is "ahead" until the replay reaches it, then "collected" (or "revisited"). */
export const rowStateAt = (row, timestampMs) => {
  if (row.reachMs === undefined || timestampMs < row.reachMs) return "ahead";
  return row.repeat ? "revisited" : "collected";
};

export const flowlineStateAt = (completion, timestampMs) =>
  completion.completedAtTimestampMs === undefined || timestampMs >= completion.completedAtTimestampMs
    ? "completed"
    : "unvisited";

/** Wall-clock playback seconds a row tap lands before its moment, so the approach is seen. */
export const MOMENT_LEAD_SECONDS = 3.5;

/** Playback progress for a row tap: a few seconds of playback before the moment, never before 0. */
export const momentSeekProgress = (momentProgress, playbackSeconds, leadSeconds = MOMENT_LEAD_SECONDS) => {
  if (!Number.isFinite(momentProgress)) return 0;
  const lead = Number.isFinite(playbackSeconds) && playbackSeconds > 0 ? leadSeconds / playbackSeconds : 0;
  return Math.max(0, Math.min(1, momentProgress - lead));
};

export const FLOWLINES_SHOWN = 3;

const CollectibleRow = (row, index, formatNumber) => {
  const elevation = Number.isFinite(row.elevationMeters) ? ` \u00b7 ${formatNumber(Math.round(row.elevationMeters))} m` : "";
  return `
    <li>
      <button type="button" class="ride-collectible${row.repeat ? " is-revisit" : ""}" data-ride-collectible="${index}" data-reach-ms="${row.reachMs}">
        <img class="ride-collectible-icon" src="${escapeHtml(momentIconUrl(row.category, !row.repeat))}" width="36" height="36" alt="">
        <span class="ride-collectible-copy">
          <strong class="ride-collectible-name" data-user-content>${escapeHtml(row.name)}</strong>
          <small class="ride-collectible-meta"><span>${escapeHtml(row.categoryLabel)}</span>${elevation}</small>
          ${row.description ? `<small class="ride-collectible-description" data-user-content>${escapeHtml(row.description)}</small>` : ""}
        </span>
        <span class="ride-collectible-reward">
          ${row.repeat ? "<small>Revisited</small>" : `<strong>+${formatNumber(row.xp)} XP</strong><small data-ride-state>Collected</small>`}
        </span>
      </button>
    </li>
  `;
};

/** "New best −0:08" / "+0:05 vs best" next to a Flowline row; nothing on a first run. */
const flowlineBestLabel = (completion) => {
  if (!Number.isFinite(completion.previousBestElapsedTimeS)) return "";
  const verdict = runVerdict({ elapsedS: completion.elapsedTimeS, previousBestS: completion.previousBestElapsedTimeS });
  return `<small class="ride-flowline-best is-${verdict.kind}" data-flowline-best>${escapeHtml(verdict.label)}</small>`;
};

const FlowlineRow = (completion, index) => `
  <li class="ride-flowline" data-flowline-row="${escapeHtml(completion.fartlekId)}"${index >= FLOWLINES_SHOWN ? " data-flowline-extra hidden" : ""}>
    <b class="fartlek-swatch is-unvisited" aria-hidden="true"></b>
    <span class="ride-flowline-name" data-user-content>${escapeHtml(completion.fartlekName || completion.fartlekId)}</span>
    ${completion.hiddenFound ? '<small class="ride-flowline-found" data-flowline-hidden-found>New</small>' : ""}
    <small class="ride-flowline-stats">${[
      formatDistance(completion.fartlekLengthMSnapshot),
      formatElapsed(completion.elapsedTimeS),
      formatSpeed(completion.averageSpeedMps)
    ].map((value) => escapeHtml(value)).join(" \u00b7 ")}</small>
    ${flowlineBestLabel(completion)}
  </li>
`;

/**
 * "On this ride", under the replay map: the collectibles first (tap to jump the replay to that
 * moment), then the completed Flowlines, compact, the first few with "Show all". One muted line
 * when the ride has neither.
 */
export const RideCollectionSection = (replay) => {
  const locale = getAppLocale();
  const formatNumber = (value) => new Intl.NumberFormat(locale, { maximumFractionDigits: 0 }).format(value);
  const rows = rideCollectibleRows(replay.activityResult, { locale });
  const flowlines = replay.activityResult.fartlekCompletions ?? [];
  if (rows.length === 0 && flowlines.length === 0) {
    return '<section class="ride-collection is-empty" data-ride-collection aria-label="On this ride"><p class="ride-collection-empty">No collectibles or Flowlines on this ride.</p></section>';
  }
  return `
    <section class="ride-collection" data-ride-collection aria-labelledby="ride-collection-title">
      <h2 class="ride-collection-title" id="ride-collection-title">On this ride</h2>
      ${rows.length > 0 ? `<ul class="ride-collectibles" aria-label="Collectibles">${rows.map((row, index) => CollectibleRow(row, index, formatNumber)).join("")}</ul>` : ""}
      ${flowlines.length > 0 ? `
        <div class="ride-flowlines">
          <h3 class="ride-flowlines-title">Flowlines <span>${formatNumber(flowlines.length)}</span></h3>
          <ul aria-label="Completed Flowlines">${flowlines.map(FlowlineRow).join("")}</ul>
          ${flowlines.length > FLOWLINES_SHOWN ? `<button type="button" class="ride-flowlines-more" data-flowlines-more aria-expanded="false">Show all ${formatNumber(flowlines.length)}</button>` : ""}
        </div>
      ` : ""}
    </section>
  `;
};

const formatDistanceKm = (meters) => Number((meters / 1_000).toFixed(2));

/** Historical reward callouts ordered independently of playback direction or frame history. */
export const replayRewardItems = (replay, persistedXp) => {
  const activityResult = replay.activityResult;
  const events = (replay.activityResult.events ?? [])
    .filter((event) => Number.isFinite(event.activityTimestamp))
    .map((event, index) => ({
      id: `collectible:${event.sourceId}:${index}`,
      kind: "collectible",
      timestampMs: event.activityTimestamp,
      name: event.collectible?.name || event.sourceId,
      typeLabel: event.collectible?.type === "landmark"
        ? "LANDMARK"
        : event.collectible?.type === "coin" ? "COIN" : "COLLECTIBLE",
      xpGain: Number.isFinite(event.value) ? event.value : 0,
      eventLabel: event.repeat ? "REVISITED · NO XP" : "COLLECTIBLE FOUND",
      order: index
    }));
  const collectibleXp = events.reduce((total, event) => total + event.xpGain, 0);
  const distanceXp = Number.isFinite(activityResult.distanceXp) ? activityResult.distanceXp : 0;
  const distanceItems = (activityResult.distanceXpRewards ?? [])
    .filter((reward) => Number.isFinite(reward.activityTimestampMs) && Number.isFinite(reward.xpEarned))
    .map((reward, index) => ({
      id: `distance:${reward.distanceMeters}:${index}`,
      kind: "distance",
      timestampMs: reward.activityTimestampMs,
      name: `${formatDistanceKm(reward.distanceMeters)} km reached`,
      typeLabel: "DISTANCE",
      xpGain: reward.xpEarned,
      eventLabel: "DISTANCE REWARD",
      order: index
    }));
  const baseXp = Number.isFinite(activityResult.baseXp) ? activityResult.baseXp : 0;
  const questXp = Number.isFinite(replay.outcome?.xp?.quests) ? replay.outcome.xp.quests : 0;
  const startedAt = Number.isFinite(replay.activity?.startedAt) ? replay.activity.startedAt : 0;
  const endedAt = Number.isFinite(replay.activity?.endedAt) ? replay.activity.endedAt : Number.MAX_SAFE_INTEGER;
  const baseItems = baseXp > 0 ? [{
    id: "base:0",
    kind: "base",
    timestampMs: startedAt,
    name: "Activity completed",
    typeLabel: "BASE",
    xpGain: baseXp,
    eventLabel: "ACTIVITY BONUS",
    order: 0
  }] : [];
  const questItems = questXp > 0 ? [{
    id: "quest:0",
    kind: "quest",
    timestampMs: endedAt,
    name: "Quest bonus",
    typeLabel: "QUEST",
    xpGain: questXp,
    eventLabel: "QUEST COMPLETED",
    order: 0
  }] : [];
  const flowlines = (activityResult.fartlekCompletions ?? [])
    .filter((completion) => Number.isFinite(completion.completedAtTimestampMs));
  const totalXp = Number.isFinite(persistedXp) ? persistedXp : activityResult.totalPoints;
  // Replay snapshots persist Flowline timestamps, not per-completion XP values.
  const flowlineXp = flowlines.length > 0 && Number.isFinite(totalXp)
    ? Math.max(0, (replay.outcome?.xp.flowlines ?? (totalXp - baseXp - collectibleXp - distanceXp - questXp))) / flowlines.length
    : 0;
  const flowlineItems = flowlines.map((completion, index) => ({
    id: `flowline:${completion.fartlekId}:${index}`,
    kind: "flowline",
    timestampMs: completion.completedAtTimestampMs,
    name: completion.fartlekName || completion.fartlekId,
    typeLabel: "FLOWLINE",
    xpGain: flowlineXp,
    eventLabel: "FLOWLINE COMPLETED",
    order: events.length + index
  }));

  return [...baseItems, ...events, ...distanceItems, ...flowlineItems, ...questItems].sort((left, right) =>
    left.timestampMs - right.timestampMs
    || (left.kind < right.kind ? -1 : left.kind > right.kind ? 1 : 0)
    || left.order - right.order
  );
};

/** Translate a real-time callout duration into the replay's compressed activity timeline. */
export const replayRewardWindowMs = (replay) => {
  const activityDurationMs = replay.activity.endedAt - replay.activity.startedAt;
  if (!Number.isFinite(activityDurationMs) || activityDurationMs <= 0) return REWARD_WINDOW_MS;
  const playbackSeconds = replayWallSeconds(replay.activityResult.duration ?? activityDurationMs / 1000);
  return REWARD_WINDOW_MS * activityDurationMs / (playbackSeconds * 1000);
};

/** Reward visibility and cumulative XP at an absolute activity timestamp. */
export const replayRewardStateAt = (items, timestampMs, windowMs = REWARD_WINDOW_MS) => {
  const reached = items.filter((item) => item.timestampMs <= timestampMs);
  const lastIndex = reached.length - 1;
  const last = reached[lastIndex];
  const next = items[lastIndex + 1];
  const visibleUntil = last
    ? Math.min(last.timestampMs + windowMs, next?.timestampMs ?? Infinity)
    : -Infinity;
  return {
    reward: last && timestampMs < visibleUntil ? last : undefined,
    cumulativeXp: reached.reduce((total, item) => total + item.xpGain, 0)
  };
};

const BASE_FIT_PADDING = 48;
const DOCK_GAP = 16;

/** Camera padding that keeps the route above the dock (controls and, at the end, the result bar). */
export const dockFitPadding = (dockHeight) => ({
  top: BASE_FIT_PADDING,
  left: BASE_FIT_PADDING,
  right: BASE_FIT_PADDING,
  bottom: Math.max(BASE_FIT_PADDING, (Number.isFinite(dockHeight) ? dockHeight : 0) + DOCK_GAP)
});

/**
 * Live updater for "On this ride": rows not yet reached are dimmed and light up when the replay
 * collects them; Flowline dots turn gold when completed.
 */
const mountRideCollection = (host, replay) => {
  if (!host) return () => {};
  const rows = rideCollectibleRows(replay.activityResult);
  const rowElements = [...host.querySelectorAll("[data-ride-collectible]")];
  const completions = new Map((replay.activityResult.fartlekCompletions ?? []).map((completion) => [completion.fartlekId, completion]));
  const flowlineRows = [...host.querySelectorAll("[data-flowline-row]")];
  const more = host.querySelector("[data-flowlines-more]");
  more?.addEventListener("click", () => {
    const expanded = more.getAttribute("aria-expanded") === "true";
    host.querySelectorAll("[data-flowline-extra]").forEach((element) => { element.hidden = expanded; });
    more.setAttribute("aria-expanded", String(!expanded));
    more.textContent = expanded ? `Show all ${completions.size}` : "Show fewer";
  });
  return (timestampMs) => {
    rowElements.forEach((element) => {
      const row = rows[Number(element.dataset.rideCollectible)];
      if (!row) return;
      const state = rowStateAt(row, timestampMs);
      element.classList.toggle("is-ahead", state === "ahead");
      element.classList.toggle("is-collected", state !== "ahead");
    });
    flowlineRows.forEach((element) => {
      const completion = completions.get(element.dataset.flowlineRow);
      const swatch = element.querySelector(".fartlek-swatch");
      if (!completion || !swatch) return;
      const completed = flowlineStateAt(completion, timestampMs) === "completed";
      swatch.classList.toggle("is-completed", completed);
      swatch.classList.toggle("is-unvisited", !completed);
      element.classList.toggle("is-ahead", !completed);
    });
  };
};

export const mountReplayTab = (mountPoint, replay, basemap, activity) => {
  const button = mountPoint.querySelector(".activity-replay-play");
  const container = mountPoint.querySelector("[data-replay-map]");
  const dock = mountPoint.querySelector("[data-replay-dock]");
  const collectionHost = mountPoint.querySelector("[data-ride-collection]");
  const xpElement = mountPoint.querySelector("[data-result-xp]");
  const persistedXp = Number(xpElement?.dataset.activityXp ?? replay.activityResult.totalPoints ?? 0);
  const rewards = replayRewardItems(replay, persistedXp);
  const xpFormatter = new Intl.NumberFormat(getAppLocale(), { maximumFractionDigits: 0 });
  const reduceMotion = window.matchMedia?.("(prefers-reduced-motion: reduce)").matches ?? false;
  const section = mountPoint.querySelector(".activity-replay-map");
  const hud = {
    xp: mountPoint.querySelector("[data-hud-xp]"),
    fill: mountPoint.querySelector("[data-hud-fill]"),
    level: mountPoint.querySelector("[data-hud-level]"),
    distance: mountPoint.querySelector("[data-hud-distance]"),
    time: mountPoint.querySelector("[data-hud-time]")
  };
  const runHud = mountPoint.querySelector("[data-run-hud]");
  const run = runHud && {
    name: runHud.querySelector("[data-run-name]"),
    isNew: runHud.querySelector("[data-run-new]"),
    live: runHud.querySelector("[data-run-live]"),
    speed: runHud.querySelector("[data-run-speed]"),
    time: runHud.querySelector("[data-run-time]"),
    gap: runHud.querySelector("[data-run-gap]"),
    result: runHud.querySelector("[data-run-result]"),
    verdict: runHud.querySelector("[data-run-verdict]"),
    summary: runHud.querySelector("[data-run-summary]"),
    fill: runHud.querySelector("[data-run-fill]"),
    progress: runHud.querySelector("[data-run-progress]"),
    distance: runHud.querySelector("[data-run-distance]"),
    elevation: runHud.querySelector("[data-run-elevation]"),
    profile: runHud.querySelector("[data-run-profile]"),
    cursor: runHud.querySelector("[data-run-cursor]"),
    elevationNow: runHud.querySelector("[data-run-elevation-now]"),
    gain: runHud.querySelector("[data-run-gain]")
  };
  const timeline = mountPoint.querySelector("[data-replay-timeline]");
  const timelineFill = mountPoint.querySelector("[data-timeline-fill]");
  const endOverlay = mountPoint.querySelector("[data-replay-end]");
  const distanceAt = routeDistanceAt(replay.activity.route, activity?.distanceMeters);
  const decimalFormatter = (value, digits) => new Intl.NumberFormat(getAppLocale(), { minimumFractionDigits: digits, maximumFractionDigits: digits }).format(value);
  const timeFormatter = new Intl.DateTimeFormat(getAppLocale(), { hour: "2-digit", minute: "2-digit" });
  const activitySpan = Math.max(1, replay.activity.endedAt - replay.activity.startedAt);
  let player;
  // The route stays above the dock; at the end the dock also holds the result bar.
  const refitRoute = (duration) => player?.fitRoute(dockFitPadding(dock?.getBoundingClientRect().height), { duration });
  // While replaying the HUD carries the live numbers; at the end the result bar docks under the map.
  const setReplaying = (replaying) => {
    if (!section || section.classList.contains("is-replaying") === replaying) return;
    section.classList.toggle("is-replaying", replaying);
    if (replaying) return;
    endOverlay?.classList.remove("is-dismissed");
    // The result bar now takes the bottom of the map: frame the finished route above it.
    refitRoute(360);
  };
  endOverlay?.querySelector("[data-replay-end-close]")?.addEventListener("click", () => {
    endOverlay.classList.add("is-dismissed");
    refitRoute(360);
  });
  mountPoint.querySelector("[data-replay-see-collection]")?.addEventListener("click", () => {
    collectionHost?.scrollIntoView?.({ behavior: reduceMotion ? "auto" : "smooth", block: "start" });
  });
  // One round button: play, then the next speed (2×, 4×), then skip to the end; restart once
  // ended; "center on rider" while playing after the map was moved by hand.
  const buttonIcon = button.querySelector("[data-replay-icon]");
  const buttonSpeed = button.querySelector("[data-replay-speed]");
  const buttonIcons = {
    play: "/assets/activity-detail-play.svg",
    skip: "/assets/replay-skip.svg",
    restart: "/assets/replay-restart.svg",
    center: "/assets/replay-center.svg"
  };
  const playback = { ready: false, playing: false, ended: false, speed: 1, followSuspended: false };
  let buttonState = replayButtonState(playback);
  const renderButton = () => {
    buttonState = replayButtonState({ ...playback, speed: player?.speed ?? playback.speed });
    button.dataset.replayButton = buttonState.kind;
    button.setAttribute("aria-label", translateAppText(buttonState.label, getAppLocale()));
    const isSpeed = buttonState.kind === "speed";
    buttonSpeed.hidden = !isSpeed;
    buttonIcon.hidden = isSpeed;
    if (isSpeed) buttonSpeed.textContent = `${buttonState.nextSpeed}\u00d7`;
    else if (buttonIcon.getAttribute("src") !== buttonIcons[buttonState.kind]) buttonIcon.setAttribute("src", buttonIcons[buttonState.kind]);
  };
  const setPlayingUi = (isPlaying) => {
    playback.playing = isPlaying;
    renderButton();
  };

  const updateCollection = mountRideCollection(collectionHost, replay);
  let visibleXp = persistedXp;
  let xpTarget = persistedXp;
  let xpFrame;
  let previousProgress;
  const levelElements = {
    label: mountPoint.querySelector("[data-level-label]"),
    fill: mountPoint.querySelector("[data-level-fill]"),
    skillPoint: mountPoint.querySelector("[data-skill-point-earned]"),
    quest: mountPoint.querySelector("[data-quest-completed]")
  };
  const pulseOnce = (element) => {
    if (reduceMotion) return;
    element.classList.remove("is-pulsing");
    void element.offsetWidth;
    element.classList.add("is-pulsing");
  };
  // Replays the level bar from the pre-activity state so level-ups happen as XP is earned.
  const setLevelFor = (xpGained) => {
    if (!replay.outcome || !levelElements.label) return;
    const state = levelStateAt(replay.outcome, xpGained);
    const { previousLevel } = replay.outcome.progression;
    const leveledUp = state.level > previousLevel;
    const skillPoint = levelElements.skillPoint;
    if (skillPoint) {
      // Skill Points tick up level by level, pulsing each time one is added.
      const earnedSoFar = replay.outcome.progression.levels
        .filter((entry) => entry.level > previousLevel && entry.level <= state.level)
        .reduce((total, entry) => total + entry.skillPointsAwarded, 0);
      const shown = Number(skillPoint.dataset.shownSkillPoints ?? -1);
      skillPoint.classList.toggle("is-pending", earnedSoFar <= 0);
      if (earnedSoFar !== shown) {
        skillPoint.dataset.shownSkillPoints = String(earnedSoFar);
        const label = skillPoint.querySelector("span");
        if (label && earnedSoFar > 0) label.textContent = `+${xpFormatter.format(earnedSoFar)} ${earnedSoFar === 1 ? "Skill Point" : "Skill Points"}`;
        if (earnedSoFar > shown && shown >= 0 && earnedSoFar > 0) pulseOnce(skillPoint);
        else if (earnedSoFar <= 0) skillPoint.classList.remove("is-pulsing");
      }
    }
    const questChip = levelElements.quest;
    if (questChip) {
      // Quest bonus XP lands last, so the chip appears and pulses once the replay reaches it.
      const reached = xpGained >= replay.outcome.xp.total - replay.outcome.xp.quests;
      const wasPending = questChip.classList.contains("is-pending");
      questChip.classList.toggle("is-pending", !reached);
      if (reached && wasPending) pulseOnce(questChip);
      else if (!reached) questChip.classList.remove("is-pulsing");
    }
    levelElements.label.innerHTML = leveledUp
      ? `Level ${xpFormatter.format(previousLevel)} \u2192 <b class="level-up-to">${xpFormatter.format(state.level)}</b>`
      : `Level ${xpFormatter.format(state.level)}`;
    if (levelElements.fill) levelElements.fill.style.width = `${state.progressToNextLevel * 100}%`;
    if (hud.fill) hud.fill.style.width = `${state.progressToNextLevel * 100}%`;
    if (hud.level) hud.level.textContent = `Level ${xpFormatter.format(state.level)}`;
    if (leveledUp && hud.level && Number(hud.level.dataset.level ?? state.level) < state.level) pulseOnce(hud.level);
    if (hud.level) hud.level.dataset.level = String(state.level);
  };
  const setXpText = (value) => {
    visibleXp = value;
    if (xpElement) xpElement.textContent = `+${xpFormatter.format(value)} XP`;
    if (hud.xp) hud.xp.textContent = `+${xpFormatter.format(value)} XP`;
    setLevelFor(value);
  };
  const setXpTarget = (target, immediate = false) => {
    if (!Number.isFinite(target) || (target === xpTarget && !immediate)) return;
    xpTarget = target;
    if (xpFrame !== undefined) cancelAnimationFrame(xpFrame);
    xpFrame = undefined;
    if (immediate || reduceMotion) {
      setXpText(target);
      return;
    }
    const startValue = visibleXp;
    const startTime = performance.now();
    const animate = (now) => {
      const fraction = Math.min(1, (now - startTime) / XP_ANIMATION_MS);
      const eased = 1 - (1 - fraction) ** 3;
      setXpText(Math.round(startValue + (target - startValue) * eased));
      if (fraction < 1) xpFrame = requestAnimationFrame(animate);
      else {
        xpFrame = undefined;
        setXpText(target);
      }
    };
    xpFrame = requestAnimationFrame(animate);
  };
  const updateHud = (timestampMs) => {
    if (hud.distance) hud.distance.textContent = hudDistanceLabel(distanceAt(timestampMs), decimalFormatter);
    if (hud.time) hud.time.textContent = timeFormatter.format(timestampMs);
    const fraction = Math.max(0, Math.min(1, (timestampMs - replay.activity.startedAt) / activitySpan));
    if (timelineFill) timelineFill.style.width = `${fraction * 100}%`;
    timeline?.setAttribute("aria-valuenow", String(Math.round(fraction * 100)));
  };
  // While a Flowline is ridden (from the start line to the end of its result), its own HUD shows
  // beside the XP HUD.
  let shownRunId;
  const updateRunHud = (frame) => {
    const presence = frame?.presence ?? 0;
    const active = presence > 0.05 && frame.active.phase !== "approach";
    section?.classList.toggle("is-run", active);
    section?.style.setProperty("--replay-action", String(frame?.action ?? 0));
    if (!run || !active) {
      shownRunId = undefined;
      return;
    }
    const { active: { run: current, phase }, stats } = frame;
    if (shownRunId !== current.id) {
      shownRunId = current.id;
      run.name.textContent = current.name;
      run.isNew.hidden = !current.hiddenFound;
      run.profile.setAttribute("points", "");
      const { profile } = frame;
      run.elevation.hidden = !profile;
      if (profile) run.profile.setAttribute("points", profilePoints(profile, PROFILE_WIDTH, PROFILE_HEIGHT));
    }
    const finished = phase === "result";
    run.live.hidden = finished;
    run.result.hidden = !finished;
    run.summary.hidden = !finished;
    run.progress.hidden = finished;
    runHud.classList.toggle("is-finished", finished);
    run.speed.textContent = decimalFormatter(phase === "approach" ? 0 : stats.speedMps * 3.6, 0);
    run.time.textContent = formatElapsed(stats.elapsedS);
    const showGap = stats.gapS !== undefined && phase === "run" && stats.fraction > 0.05;
    run.gap.textContent = showGap ? `${formatGap(stats.gapS)} vs best` : current.previousBestS === undefined ? "" : `Best ${formatElapsed(current.previousBestS)}`;
    run.gap.classList.toggle("is-ahead", showGap && Math.round(stats.gapS) < 0);
    run.gap.classList.toggle("is-behind", showGap && Math.round(stats.gapS) > 0);
    if (finished) {
      const verdict = runVerdict(current);
      run.verdict.textContent = verdict.label;
      run.verdict.className = `replay-hud-run-verdict is-${verdict.kind}`;
      run.summary.textContent = [
        formatElapsed(current.elapsedS),
        `${decimalFormatter(current.averageSpeedMps * 3.6, 1)} km/h avg`,
        Number.isFinite(current.xp) && current.xp > 0 ? `+${xpFormatter.format(current.xp)} XP` : ""
      ].filter(Boolean).join(" \u00b7 ");
    }
    run.fill.style.width = `${stats.fraction * 100}%`;
    run.distance.textContent = `${decimalFormatter(stats.distanceMeters / 1000, 1)} / ${decimalFormatter(current.lengthMeters / 1000, 1)} km`;
    if (!run.elevation.hidden) {
      const x = (stats.fraction * PROFILE_WIDTH).toFixed(1);
      run.cursor.setAttribute("x1", x);
      run.cursor.setAttribute("x2", x);
      run.elevationNow.textContent = Number.isFinite(stats.elevationM) ? `${xpFormatter.format(Math.round(stats.elevationM))} m` : "";
      run.gain.textContent = Number.isFinite(stats.gainM) ? `+${xpFormatter.format(Math.round(stats.gainM))} m` : "";
    }
  };
  // The settled result, however the end is reached (played through, or jumped to on the timeline).
  const showResult = () => {
    setReplaying(false);
    setXpTarget(persistedXp, true);
  };
  const updateReplayPresentation = (timestampMs, progress) => {
    updateCollection(timestampMs);
    updateHud(timestampMs);
    const ended = progress >= 1;
    if (Number.isFinite(progress) && ended !== playback.ended) {
      playback.ended = ended;
      renderButton();
    }
    if (ended) {
      showResult();
      previousProgress = progress;
      return;
    }
    if (Number.isFinite(progress)) setReplaying(true);
    const state = replayRewardStateAt(rewards, timestampMs);
    const hasProgress = Number.isFinite(progress);
    const seeked = hasProgress && previousProgress !== undefined
      && (progress < previousProgress || progress - previousProgress > 0.05);
    setXpTarget(state.cumulativeXp, seeked || (progress === 0 && previousProgress === undefined));
    if (hasProgress) previousProgress = progress;
  };

  // Timeline: markers by activity time; click, drag or arrow keys to jump.
  const mountTimeline = (instance) => {
    if (!timeline) return;
    const marks = timeline.querySelector("[data-timeline-marks]");
    marks.innerHTML = timelineMarks(replay, instance.stops ?? []).map((mark) => {
      // Flowlines span their run; a minimum width keeps short ones visible.
      const width = mark.endAt === undefined ? "" : ` width: max(8px, ${((mark.endAt - mark.at) * 100).toFixed(3)}%);`;
      return `<span class="replay-timeline-mark is-${mark.kind}" style="left: ${(mark.at * 100).toFixed(3)}%;${width}" title="${escapeHtml(mark.label)}"></span>`;
    }).join("");
    const seekToFraction = (fraction) => {
      const clamped = Math.max(0, Math.min(1, fraction));
      instance.seek(clamped >= 1 ? 1 : instance.progressAt(replay.activity.startedAt + clamped * activitySpan));
    };
    const fractionAt = (event) => {
      const rect = timeline.getBoundingClientRect();
      return (event.clientX - rect.left) / (rect.width || 1);
    };
    let dragging = false;
    timeline.addEventListener("pointerdown", (event) => {
      dragging = true;
      timeline.setPointerCapture?.(event.pointerId);
      seekToFraction(fractionAt(event));
    });
    timeline.addEventListener("pointermove", (event) => { if (dragging) seekToFraction(fractionAt(event)); });
    const endDrag = () => { dragging = false; };
    timeline.addEventListener("pointerup", endDrag);
    timeline.addEventListener("pointercancel", endDrag);
    timeline.addEventListener("keydown", (event) => {
      const now = Number(timeline.getAttribute("aria-valuenow")) / 100;
      const step = { ArrowLeft: -0.02, ArrowRight: 0.02, PageDown: -0.1, PageUp: 0.1 }[event.key];
      if (step !== undefined) seekToFraction(now + step);
      else if (event.key === "Home") seekToFraction(0);
      else if (event.key === "End") seekToFraction(1);
      else return;
      event.preventDefault();
    });
  };

  // A collectible row jumps the replay to just before its moment and brings the map into view.
  collectionHost?.querySelectorAll("[data-ride-collectible]").forEach((element) => {
    element.addEventListener("click", () => {
      const reachMs = Number(element.dataset.reachMs);
      if (!player || !Number.isFinite(reachMs)) return;
      player.seek(momentSeekProgress(player.progressAt(reachMs), player.playbackSeconds));
      player.setSpeed(1);
      player.play();
      renderButton();
      section?.scrollIntoView?.({ behavior: reduceMotion ? "auto" : "smooth", block: "center" });
    });
  });

  const mounted = mountReplayMap({
    container,
    activity: replay.activity,
    activityResult: replay.activityResult,
    basemap,
    onPlaybackStateChange: setPlayingUi,
    onProgress: updateReplayPresentation,
    onReplayStart: () => {
      previousProgress = undefined;
      setXpTarget(0, true);
    },
    onReplayComplete: showResult,
    onReady: () => {
      button.removeAttribute("disabled");
      playback.ready = true;
      renderButton();
    },
    onFlowlineRun: updateRunHud,
    onFollowChange: (suspended) => {
      playback.followSuspended = suspended;
      renderButton();
    }
  });

  mounted.then((instance) => {
    player = instance;
    mountTimeline(instance);
    refitRoute(0);
    player.play();
  }).catch(() => {
    setReplaying(false);
    container.innerHTML = '<p class="activity-detail-state activity-detail-error" role="alert">Unable to load the replay map.</p>';
  });

  button.addEventListener("click", () => {
    if (!player) return;
    switch (buttonState.kind) {
      case "speed": player.setSpeed(buttonState.nextSpeed); break;
      case "skip": player.skipToEnd(); break;
      case "center": player.recenter(); break;
      default: player.play();
    }
    renderButton();
  });

  return () => {
    if (xpFrame !== undefined) cancelAnimationFrame(xpFrame);
    return mounted.then((instance) => instance.destroy()).catch(() => {});
  };
};
