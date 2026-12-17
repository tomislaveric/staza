import { mountReplayMap, mountReplayStill } from "./activity-replay-map.js";
import { CollectionPanel, collectionStateLabel } from "./shared/collection-panel.js";
import { escapeHtml } from "./collected-list.js";
import { formatDistance, formatElapsed, formatSpeed } from "./world/route-format.js";
import { getAppLocale } from "../app-locales.js";
import { replayWallSeconds } from "../replay.js";
import { levelStateAt } from "./activity-outcome.js";
import { activityDistanceLabel, activityDurationLabel } from "./activity-summary.js";
import { hudDistanceLabel, routeDistanceAt, timelineMarks } from "../replay-hud.js";

const REWARD_WINDOW_MS = 1_500;
const REWARD_EXIT_MS = 160;
const XP_ANIMATION_MS = 420;

/**
 * Ride Detail replay: the shared Staza map with an activity route, position and collection.
 * While it plays, a small HUD on the map carries the live numbers (XP, level, distance, time of
 * day) and a timeline; when it ends, the activity's result card (`endCard`) appears over the map.
 */
export const ReplayTab = ({ endCard = "" } = {}) => `
  <section class="activity-replay activity-replay-map is-replaying" aria-label="Animated route replay">
    <div class="activity-replay-map-canvas staza-map" data-replay-map></div>
    <div class="replay-hud" aria-hidden="true">
      <div class="replay-hud-xp">
        <strong data-hud-xp>+0 XP</strong>
        <span class="replay-hud-track"><span data-hud-fill></span></span>
        <small data-hud-level></small>
      </div>
      <div class="replay-hud-clock">
        <strong data-hud-distance></strong>
        <small data-hud-time></small>
      </div>
    </div>
    <div class="replay-timeline" data-replay-timeline role="slider" tabindex="0" aria-label="Replay position" aria-valuemin="0" aria-valuemax="100" aria-valuenow="0">
      <span class="replay-timeline-track"><span class="replay-timeline-fill" data-timeline-fill></span></span>
      <span class="replay-timeline-marks" data-timeline-marks></span>
    </div>
    ${endCard ? `<div class="replay-end" data-replay-end>
      <div class="replay-end-card">
        <button class="replay-end-close" type="button" data-replay-end-close aria-label="Close result">\u00d7</button>
        ${endCard}
      </div>
    </div>` : ""}
    <div class="activity-replay-panel" data-replay-panel hidden></div>
    <button class="activity-replay-panel-reopen" type="button" data-replay-panel-reopen hidden aria-label="Show collectibles">COLLECTIBLES</button>
    <button class="activity-replay-play" type="button" aria-label="Play replay" aria-pressed="false" disabled>
      <img src="/assets/activity-detail-play.svg" width="16" height="16" alt="">
    </button>
  </section>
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

const metersBetween = (left, right) => {
  const radians = Math.PI / 180;
  const latitudeDelta = (right.latitude - left.latitude) * radians;
  const longitudeDelta = (right.longitude - left.longitude) * radians;
  const a = Math.sin(latitudeDelta / 2) ** 2
    + Math.cos(left.latitude * radians) * Math.cos(right.latitude * radians) * Math.sin(longitudeDelta / 2) ** 2;
  return 6_371_000 * 2 * Math.atan2(Math.sqrt(a), Math.sqrt(1 - a));
};

/** The activity timestamp of the route point that passes closest to a collectible. */
export const closestApproachTimestamp = (route, collectible) => {
  let best;
  let bestDistance = Infinity;
  for (const point of route ?? []) {
    const distance = metersBetween(point, collectible);
    if (distance < bestDistance) {
      bestDistance = distance;
      best = point;
    }
  }
  return best?.timestampMs;
};

/**
 * The overlay rows for a replay: collected collectibles first (flipping to `completed` when the
 * replay reaches their collection time), then near misses (flipping to `nearby-miss` at their
 * closest-approach time, derived client-side from the route geometry and collectible position).
 */
export const replayPanelRows = (replay) => {
  const { activity, activityResult } = replay;
  const collectiblesById = new Map((activityResult.collectibles ?? []).map((collectible) => [collectible.id, collectible]));
  const collected = (activityResult.events ?? []).map((event) => ({
    id: event.sourceId,
    name: event.collectible?.name || event.sourceId,
    kind: "collectible",
    reachMs: event.activityTimestamp
  }));
  const nearMisses = (activityResult.nearMisses ?? []).map((nearMiss) => {
    const collectible = collectiblesById.get(nearMiss.collectibleId);
    return {
      id: nearMiss.collectibleId,
      name: nearMiss.name,
      kind: "near-miss",
      reachMs: collectible ? closestApproachTimestamp(activity.route, collectible) : undefined
    };
  });
  return [...collected, ...nearMisses];
};

export const rowStateAt = (row, timestampMs) => {
  if (row.reachMs === undefined || timestampMs < row.reachMs) return "unvisited";
  return row.kind === "collectible" ? "completed" : "nearby-miss";
};

export const flowlineStateAt = (completion, timestampMs) =>
  completion.completedAtTimestampMs === undefined || timestampMs >= completion.completedAtTimestampMs
    ? "completed"
    : "unvisited";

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

/**
 * Completed Fartleks for this activity: name, length, elapsed time, average speed/pace, and
 * optional max speed. Rendered inside the existing REPLAY panel (no new tab, no map overlay),
 * per the Fartlek milestone's Activity Detail integration.
 */
export const FartlekCompletionsSection = (fartlekCompletions = []) => {
  if (fartlekCompletions.length === 0) return "";
  return `
    <div class="activity-replay-fartleks" aria-label="Completed Flowlines">
      <h3>Flowlines completed</h3>
      <ul>
        ${fartlekCompletions.map((completion) => `
          <li class="activity-replay-fartlek" data-flowline-row="${escapeHtml(completion.fartlekId)}" data-user-content>
            <span class="activity-replay-fartlek-main">
              <b class="fartlek-swatch is-unvisited" aria-hidden="true"></b>
              <span class="activity-replay-fartlek-name">${escapeHtml(completion.fartlekName)}</span>
              ${completion.hiddenFound ? '<small class="activity-replay-fartlek-found" data-flowline-hidden-found>New Flowline discovered</small>' : ""}
            </span>
            <span class="activity-replay-fartlek-stats">
              <small>${escapeHtml(formatDistance(completion.fartlekLengthMSnapshot))}</small>
              <small>${escapeHtml(formatElapsed(completion.elapsedTimeS))}</small>
              <small>${escapeHtml(formatSpeed(completion.averageSpeedMps))}</small>
              ${completion.maxSpeedMps !== undefined ? `<small>max ${escapeHtml(formatSpeed(completion.maxSpeedMps))}</small>` : ""}
            </span>
          </li>
        `).join("")}
      </ul>
    </div>
  `;
};

const mountReplayPanel = (host, replay, activity) => {
  const rows = replayPanelRows(replay);
  host.hidden = false;
  host.innerHTML = CollectionPanel({
    metaLeading: activity ? `<small class="replay-panel-stats"><strong>${escapeHtml(activityDistanceLabel(activity.distanceMeters))}</strong> \u00b7 ${escapeHtml(activityDurationLabel(activity.durationSeconds))}</small>` : "",
    closable: true,
    ariaLabel: "Replay collection",
    emptyMessage: "No collectibles on this activity.",
    rows: rows.map((row) => ({ id: row.id, name: row.name, state: "unvisited" })),
    footer: FartlekCompletionsSection(replay.activityResult.fartlekCompletions)
  });

  const rowElements = [...host.querySelectorAll("[data-collection-row]")];
  const flowlineCompletions = replay.activityResult.fartlekCompletions ?? [];
  const flowlineCompletionsById = new Map(flowlineCompletions.map((completion) => [completion.fartlekId, completion]));
  const flowlineRows = [...host.querySelectorAll("[data-flowline-row]")];

  return (timestampMs) => {
    rowElements.forEach((element, index) => {
      const row = rows[index];
      const state = rowStateAt(row, timestampMs);
      element.classList.toggle("is-found", state === "completed");
      const swatch = element.querySelector(".collectible-swatch");
      if (swatch) {
        swatch.classList.toggle("is-visited", state === "completed");
        swatch.classList.toggle("is-unvisited", state !== "completed");
      }
      const stateElement = element.querySelector(".quest-collectible-state");
      if (stateElement) stateElement.textContent = collectionStateLabel(state);
    });
    flowlineRows.forEach((element) => {
      const completion = flowlineCompletionsById.get(element.dataset.flowlineRow);
      if (!completion) return;
      const state = flowlineStateAt(completion, timestampMs);
      const swatch = element.querySelector(".fartlek-swatch");
      if (swatch) {
        swatch.classList.toggle("is-completed", state === "completed");
        swatch.classList.toggle("is-unvisited", state !== "completed");
      }
    });
  };
};

const BASE_FIT_PADDING = 48;
const PANEL_GAP = 16;
const MIN_VISIBLE_ROUTE = 140;

/**
 * Camera padding that reserves the strip occluded by the floating panel, so `fitBounds` keeps
 * the whole route inside the unobstructed area beside the panel instead of beneath it. Measured
 * from the live DOM rather than shifting any route coordinates.
 */
export const panelFitPadding = (container, panelHost) => {
  if (!panelHost || panelHost.hidden) return BASE_FIT_PADDING;
  const mapRect = container.getBoundingClientRect();
  const panelRect = panelHost.getBoundingClientRect();
  if (!mapRect.width || !panelRect.width) return BASE_FIT_PADDING;
  if (panelRect.top >= mapRect.bottom || panelRect.bottom <= mapRect.top) return BASE_FIT_PADDING;
  const occluded = mapRect.right - panelRect.left + PANEL_GAP;
  const maxRight = Math.max(BASE_FIT_PADDING, mapRect.width - BASE_FIT_PADDING - MIN_VISIBLE_ROUTE);
  return {
    top: BASE_FIT_PADDING,
    bottom: BASE_FIT_PADDING,
    left: BASE_FIT_PADDING,
    right: Math.min(Math.max(occluded, BASE_FIT_PADDING), maxRight)
  };
};

export const mountReplayTab = (mountPoint, replay, basemap, activity) => {
  const button = mountPoint.querySelector(".activity-replay-play");
  const container = mountPoint.querySelector("[data-replay-map]");
  const hasPanelContent = replayPanelRows(replay).length > 0 || (replay.activityResult.fartlekCompletions ?? []).length > 0;
  if (!hasPanelContent) {
    mountPoint.querySelector("[data-replay-panel]")?.remove();
    mountPoint.querySelector("[data-replay-panel-reopen]")?.remove();
  }
  const panelHost = mountPoint.querySelector("[data-replay-panel]") ?? undefined;
  const reopenButton = mountPoint.querySelector("[data-replay-panel-reopen]") ?? undefined;
  const xpElement = mountPoint.querySelector(".activity-progress-earned");
  const rewardHosts = [...mountPoint.querySelectorAll("[data-replay-reward]")];
  const persistedXp = Number(xpElement?.dataset.activityXp ?? replay.activityResult.totalPoints ?? 0);
  const rewards = replayRewardItems(replay, persistedXp);
  const rewardWindowMs = replayRewardWindowMs(replay);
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
  const timeline = mountPoint.querySelector("[data-replay-timeline]");
  const timelineFill = mountPoint.querySelector("[data-timeline-fill]");
  const endOverlay = mountPoint.querySelector("[data-replay-end]");
  const distanceAt = routeDistanceAt(replay.activity.route, activity?.distanceMeters);
  const decimalFormatter = (value, digits) => new Intl.NumberFormat(getAppLocale(), { minimumFractionDigits: digits, maximumFractionDigits: digits }).format(value);
  const timeFormatter = new Intl.DateTimeFormat(getAppLocale(), { hour: "2-digit", minute: "2-digit" });
  const activitySpan = Math.max(1, replay.activity.endedAt - replay.activity.startedAt);
  // While replaying the HUD carries the live numbers; at the end the result card shows over the map.
  const setReplaying = (replaying) => {
    if (!section || section.classList.contains("is-replaying") === replaying) return;
    section.classList.toggle("is-replaying", replaying);
    if (!replaying) endOverlay?.classList.remove("is-dismissed");
  };
  endOverlay?.querySelector("[data-replay-end-close]")?.addEventListener("click", () => endOverlay.classList.add("is-dismissed"));
  const setPlayingUi = (isPlaying) => {
    button.classList.toggle("is-playing", isPlaying);
    button.setAttribute("aria-label", isPlaying ? "Pause replay" : "Play replay");
    button.setAttribute("aria-pressed", String(isPlaying));
  };

  const updatePanel = panelHost ? mountReplayPanel(panelHost, replay, activity) : () => {};
  let visibleXp = persistedXp;
  let xpTarget = persistedXp;
  let xpFrame;
  let rewardEnterFrame;
  let rewardTimer;
  let displayedRewardId;
  let pendingReward;
  let rewardIsExiting = false;
  let previousProgress;
  const levelElements = {
    label: mountPoint.querySelector("[data-level-label]"),
    xp: mountPoint.querySelector("[data-level-xp]"),
    next: mountPoint.querySelector("[data-level-next]"),
    fill: mountPoint.querySelector("[data-level-fill]"),
    caption: mountPoint.querySelector("[data-level-caption]"),
    distance: mountPoint.querySelector("[data-replay-distance]"),
    feed: mountPoint.querySelector("[data-progress-feed]"),
    skillPoint: mountPoint.querySelector("[data-skill-point-earned]"),
    quest: mountPoint.querySelector("[data-quest-completed]")
  };
  const pulseOnce = (element) => {
    if (reduceMotion) return;
    element.classList.remove("is-pulsing");
    void element.offsetWidth;
    element.classList.add("is-pulsing");
  };
  const finalDistanceText = levelElements.distance?.textContent ?? "";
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
    levelElements.xp.textContent = xpFormatter.format(state.currentLevelXp);
    levelElements.next.textContent = `/ ${xpFormatter.format(state.nextLevelXp)}`;
    levelElements.fill.style.width = `${state.progressToNextLevel * 100}%`;
    if (hud.fill) hud.fill.style.width = `${state.progressToNextLevel * 100}%`;
    if (hud.level) hud.level.textContent = `Level ${xpFormatter.format(state.level)}`;
    if (leveledUp && hud.level && Number(hud.level.dataset.level ?? state.level) < state.level) pulseOnce(hud.level);
    if (hud.level) hud.level.dataset.level = String(state.level);
    levelElements.caption.textContent = `${xpFormatter.format(Math.max(0, state.nextLevelXp - state.currentLevelXp))} XP to Level ${xpFormatter.format(state.level + 1)}`;
  };
  const setXpText = (value) => {
    visibleXp = value;
    if (xpElement) xpElement.textContent = value === 0 && persistedXp > 0 ? "\u2013" : `+${xpFormatter.format(value)}`;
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
  const commitReward = (reward) => {
    displayedRewardId = reward?.id;
    rewardIsExiting = false;
    const markup = reward ? `
      <span class="activity-replay-reward-icon activity-replay-reward-icon--${reward.kind}" aria-hidden="true"></span>
      <span class="activity-replay-reward-copy">
        <small class="activity-replay-reward-type">${escapeHtml(reward.typeLabel)}</small>
        <strong class="activity-replay-reward-name">${escapeHtml(reward.name)}</strong>
        <small class="activity-replay-reward-label">${escapeHtml(reward.eventLabel)}</small>
      </span>
      <strong class="activity-replay-reward-xp">+${xpFormatter.format(reward.xpGain)} XP</strong>
    ` : "";
    for (const host of rewardHosts) {
      host.classList.remove("is-visible", "is-exiting");
      host.hidden = !reward;
      host.innerHTML = markup;
    }
    if (!reward || reduceMotion) {
      if (reward) rewardHosts.forEach((host) => host.classList.add("is-visible"));
      return;
    }
    if (rewardEnterFrame !== undefined) cancelAnimationFrame(rewardEnterFrame);
    rewardEnterFrame = requestAnimationFrame(() => {
      rewardEnterFrame = undefined;
      if (displayedRewardId === reward.id) rewardHosts.forEach((host) => host.classList.add("is-visible"));
    });
  };
  const setReward = (reward, immediate = false) => {
    pendingReward = reward;
    if (reward?.id === displayedRewardId && !rewardIsExiting) return;
    if (immediate) {
      clearTimeout(rewardTimer);
      rewardTimer = undefined;
      commitReward(reward);
      return;
    }
    if (rewardIsExiting) return;
    if (displayedRewardId === undefined) {
      commitReward(reward);
      return;
    }
    rewardIsExiting = true;
    rewardHosts.forEach((host) => {
      host.classList.remove("is-visible");
      host.classList.add("is-exiting");
    });
    rewardTimer = setTimeout(() => {
      rewardTimer = undefined;
      commitReward(pendingReward);
    }, reduceMotion ? 0 : REWARD_EXIT_MS);
  };
  const updateHud = (timestampMs) => {
    if (hud.distance) hud.distance.textContent = hudDistanceLabel(distanceAt(timestampMs), decimalFormatter);
    if (hud.time) hud.time.textContent = timeFormatter.format(timestampMs);
    const fraction = Math.max(0, Math.min(1, (timestampMs - replay.activity.startedAt) / activitySpan));
    if (timelineFill) timelineFill.style.width = `${fraction * 100}%`;
    timeline?.setAttribute("aria-valuenow", String(Math.round(fraction * 100)));
  };
  // The settled result, however the end is reached (played through, or jumped to on the timeline).
  const showResult = () => {
    setReplaying(false);
    levelElements.feed?.classList.remove("is-replaying");
    setReward(undefined, true);
    if (levelElements.distance) levelElements.distance.textContent = finalDistanceText;
    setXpTarget(persistedXp, true);
  };
  const updateReplayPresentation = (timestampMs, progress) => {
    updatePanel(timestampMs);
    updateHud(timestampMs);
    if (progress >= 1) {
      showResult();
      previousProgress = progress;
      return;
    }
    if (Number.isFinite(progress)) {
      setReplaying(true);
      levelElements.feed?.classList.add("is-replaying");
    }
    const state = replayRewardStateAt(rewards, timestampMs, rewardWindowMs);
    const lastReached = (kinds) => rewards.findLast((item) => kinds.includes(item.kind) && item.timestampMs <= timestampMs);
    // The chip holds the latest collectible/Flowline until the next one; distance only feeds the caption.
    const chipReward = lastReached(["collectible", "flowline"]);
    const distanceReward = lastReached(["distance"]);
    if (levelElements.distance) {
      levelElements.distance.textContent = distanceReward
        ? `${distanceReward.name} \u00b7 +${xpFormatter.format(distanceReward.xpGain)} XP`
        : "";
    }
    const hasProgress = Number.isFinite(progress);
    const seeked = hasProgress && previousProgress !== undefined
      && (progress < previousProgress || progress - previousProgress > 0.05);
    setReward(chipReward, seeked || (progress === 0 && previousProgress === undefined));
    setXpTarget(state.cumulativeXp, seeked || (progress === 0 && previousProgress === undefined));
    if (hasProgress) previousProgress = progress;
  };

  // Timeline: markers by activity time; click, drag or arrow keys to jump.
  const mountTimeline = (instance) => {
    if (!timeline) return;
    const marks = timeline.querySelector("[data-timeline-marks]");
    marks.innerHTML = timelineMarks(replay, instance.stops ?? []).map((mark) => `
      <span class="replay-timeline-mark is-${mark.kind}" style="left: ${(mark.at * 100).toFixed(3)}%" title="${escapeHtml(mark.label)}"></span>
    `).join("");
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

  let player;
  const refitRoute = (duration) => player?.fitRoute(panelFitPadding(container, panelHost), { duration });

  const setPanelOpen = (open) => {
    if (panelHost) panelHost.hidden = !open;
    if (reopenButton) reopenButton.hidden = open;
    refitRoute(360);
  };

  panelHost?.querySelector("[data-world-close]")?.addEventListener("click", () => setPanelOpen(false));
  reopenButton?.addEventListener("click", () => setPanelOpen(true));

  const mounted = mountReplayMap({
    container,
    activity: replay.activity,
    activityResult: replay.activityResult,
    basemap,
    onPlaybackStateChange: setPlayingUi,
    onProgress: updateReplayPresentation,
    onReplayStart: () => {
      previousProgress = undefined;
      levelElements.feed?.classList.add("is-replaying");
      setPanelOpen(false);
      setReward(undefined, true);
      if (levelElements.distance) levelElements.distance.textContent = "";
      setXpTarget(0, true);
    },
    onReplayComplete: () => {
      showResult();
      refitRoute(360);
    },
    onReady: () => button.removeAttribute("disabled")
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
    if (button.getAttribute("aria-pressed") === "true") player.pause();
    else player.play();
  });

  return () => {
    clearTimeout(rewardTimer);
    if (xpFrame !== undefined) cancelAnimationFrame(xpFrame);
    if (rewardEnterFrame !== undefined) cancelAnimationFrame(rewardEnterFrame);
    return mounted.then((instance) => instance.destroy()).catch(() => {});
  };
};
