import { createStazaMap } from "./shared/map/staza-map.js";
import { stazaRouteLayers, stazaSubduedRouteLayers } from "./shared/map/staza-route-layers.js";
import { ensureFartlekLayers, fartleksToFeatureCollection, setFartlekData } from "./shared/map/staza-fartlek-layers.js";
import {
  ensureCollectibleLayers,
  loadCollectibleCategoryIcons,
  setCollectibleData
} from "./shared/map/staza-collectible-layers.js";
import { collectiblesToFeatureCollection } from "./shared/map/staza-collectible-features.js";
import { lineFeature, pointsToBounds } from "./shared/map/staza-map-utils.js";
import { REPLAY_PLAYBACK_RATE, interpolatePosition, markerState, replayDurationSeconds, replayMarkers } from "../replay.js";
import { STAZA_MAP_PALETTE } from "./shared/map/staza-map-palette.js";
import { followCamera, introOutroBlend, mixCamera, replayPacing } from "../replay-camera.js";
import { activeCollectibleMoment, collectibleMoments } from "../replay-moment.js";
import { createMomentOverlay } from "./replay-moment-overlay.js";
import { STOP_SECONDS, detectStops, stopAt } from "../replay-stops.js";
import { activeStopBeat, createStopOverlay } from "./replay-stop-overlay.js";
import { getAppLocale } from "../app-locales.js";
import {
  RUN_START_HOLD_SECONDS,
  actionBlend,
  runEaseOutMs,
  runStartWindow,
  activeFlowlineRun,
  bearingAlongLine,
  createRunStats,
  flowlineRuns,
  lineUpTo,
  runPresence
} from "../replay-flowline.js";
import { createFlowlineOverlay } from "./replay-flowline-overlay.js";
import { routeDistanceAt } from "../replay-hud.js";
import { createTrail, smoothedRiderPosition } from "../replay-trail.js";

const ROUTE_BACKGROUND_SOURCE = "staza-activity-route-background";
const ROUTE_PROGRESS_SOURCE = "staza-activity-route";
/** The last bit of the travelled trail, up to the rider: small, so it can change every frame. */
const ROUTE_TAIL_SOURCE = "staza-activity-route-tail";
const RUN_SOURCE = "staza-activity-flowline-run";
const RUN_TRACK_LAYER = "staza-activity-flowline-run-track";
const RUN_RIDDEN_CASING_LAYER = "staza-activity-flowline-run-ridden-casing";
const RUN_RIDDEN_LAYER = "staza-activity-flowline-run-ridden";


/** The travelled activity route reads clearly in a Staza accent, distinct from the quest gold. */
const ACTIVITY_ROUTE_ACCENT = STAZA_MAP_PALETTE.activityRoute;
const FIT_PADDING = 48;

/**
 * Extra wall-clock seconds the replay lingers on each kind of moment (see replay-camera.js).
 * A Flowline also plays its whole run slowly (`runPlaySeconds`); its hold is the result beat.
 */
const HOLD_SECONDS = { collectible: 4, revisit: 2, flowline: 1, start: 1.5, finish: 1 };
const MAX_REPLAY_SECONDS = 240;
const FOLLOW_PITCH = 35;
const FOCUS_PITCH = 20;
const FOCUS_ZOOM = 1;
const CAMERA_SMOOTHING_SECONDS = 0.35;
const LEAD_ROOM = 0.3;
/**
 * Action mode on a Flowline run: lower, more road ahead, quicker to react. The zoom follows the
 * run's slower playback so the map moves a little faster on screen than ordinary riding
 * (`pxPerSecond`, vs 110), instead of looking like slow motion.
 */
const ACTION = { pxPerSecond: 250, pitch: 60, leadRoom: 0.4, smoothingSeconds: 0.2, maxZoom: 17 };
const FOLLOW_MAX_ZOOM = 15.5;

/** The moments the replay slows down for, in activity time, with their hold in playback units. */
export const replayFocusMoments = (activity, activityResult) => [
  { timestampMs: activity.startedAt, holdSeconds: HOLD_SECONDS.start },
  ...(activityResult.events ?? []).map((event) => ({
    timestampMs: event.activityTimestamp,
    holdSeconds: event.repeat ? HOLD_SECONDS.revisit : HOLD_SECONDS.collectible
  })),
  ...(activityResult.fartlekCompletions ?? []).map((completion) => ({
    timestampMs: completion.completedAtTimestampMs,
    holdSeconds: HOLD_SECONDS.flowline
  })),
  { timestampMs: activity.endedAt, holdSeconds: HOLD_SECONDS.finish }
].map((moment) => ({ ...moment, holdSeconds: moment.holdSeconds * REPLAY_PLAYBACK_RATE }));

/** Absolute activity timestamp for a 0..1 playback progress. */
export const replayTimestamp = (activity, progress) =>
  activity.startedAt + (activity.endedAt - activity.startedAt) * Math.max(0, Math.min(1, progress));

/**
 * Decorates each replay source with presentation-only activity collection state derived from
 * the historical events, so the shared collectible layers can transition pending -> collected
 * without touching any domain state.
 */
export const activityCollectibleSources = (sources, events, timestampMs) =>
  sources.map((source) => {
    const collected = markerState(source.id, events, timestampMs) === "collected";
    return { ...source, found: false, activityCollected: collected, activityPending: !collected };
  });

/** Completed flowlines are revealed at their collection timestamp, in the shared gold state. */
export const activityFlowlineSources = (completions = [], timestampMs) =>
  completions
    .filter((completion) =>
      completion.fartlekGeometry && completion.completedAtTimestampMs <= timestampMs)
    .map((completion) => ({
      id: completion.fartlekId,
      name: completion.fartlekName,
      geometry: completion.fartlekGeometry,
      completed: true
    }));

/**
 * Absolute activity timestamp past the end of playback, so every historical collection event
 * has resolved. Used to render the settled "result of the replay" for a static thumbnail.
 */
const settledTimestamp = (activity) => activity.endedAt + 10_000;

/**
 * Mounts a static, non-interactive Staza map showing the completed activity: the full route
 * in the Staza accent with every collected collectible in its settled state. It reuses the
 * exact same basemap, theme and collectible vocabulary as the World and replay maps, so a
 * Rides list thumbnail reads as the same world. No animation, controls or interaction.
 */
export const mountReplayStill = async ({ container, activity, activityResult, basemap }) => {
  const { route } = activity;
  const sources = replayMarkers(activityResult);
  const routeCoordinates = route.map((point) => [point.longitude, point.latitude]);

  const staza = await createStazaMap(container, {
    styleUrl: basemap?.styleUrl,
    attribution: basemap?.attribution,
    navigation: false,
    interactive: false
  });
  const { map } = staza;
  await staza.ready;
  await loadCollectibleCategoryIcons(map);

  map.addSource(ROUTE_BACKGROUND_SOURCE, { type: "geojson", data: lineFeature(routeCoordinates) });
  for (const layer of stazaSubduedRouteLayers(ROUTE_BACKGROUND_SOURCE)) map.addLayer(layer);

  map.addSource(ROUTE_PROGRESS_SOURCE, { type: "geojson", data: lineFeature(routeCoordinates) });
  for (const layer of stazaRouteLayers(ROUTE_PROGRESS_SOURCE, { accent: ACTIVITY_ROUTE_ACCENT })) {
    map.addLayer(layer);
  }

  ensureFartlekLayers(map);
  ensureCollectibleLayers(map);
  setCollectibleData(
    map,
    collectiblesToFeatureCollection(
      activityCollectibleSources(sources, activityResult.events, settledTimestamp(activity))
    )
  );
  setFartlekData(
    map,
    fartleksToFeatureCollection(activityFlowlineSources(
      activityResult.fartlekCompletions,
      settledTimestamp(activity)
    ))
  );

  const bounds = pointsToBounds([...route, ...sources]);
  if (bounds) map.fitBounds(bounds, { padding: 18, maxZoom: 15, duration: 0 });

  return { destroy: () => staza.destroy() };
};

const distanceBetween = (a, b) => {
  const radians = Math.PI / 180;
  const dLat = (b.latitude - a.latitude) * radians, dLon = (b.longitude - a.longitude) * radians;
  const h = Math.sin(dLat / 2) ** 2 + Math.cos(a.latitude * radians) * Math.cos(b.latitude * radians) * Math.sin(dLon / 2) ** 2;
  return 2 * 6_371_000 * Math.asin(Math.sqrt(h));
};

/**
 * The rider as an HTML dot over the map, placed with `map.project` right after the camera
 * moves. A GeoJSON source would be updated in a worker a frame or more later than the camera,
 * which makes the dot look like it sticks and jumps.
 */
const createRiderMarker = (container, map) => {
  const document = container?.ownerDocument;
  if (!document || !map?.project) return { update: () => {}, place: () => {}, destroy: () => {} };
  const element = document.createElement("div");
  element.className = "replay-rider";
  element.setAttribute("aria-hidden", "true");
  element.hidden = true;
  container.append(element);
  let lngLat;
  const place = () => {
    if (!lngLat) return;
    const point = map.project(lngLat);
    element.style.transform = `translate(${point.x}px, ${point.y}px)`;
  };
  map.on?.("move", place);
  return {
    update: (next) => {
      lngLat = next;
      element.hidden = !next;
      place();
    },
    destroy: () => {
      map.off?.("move", place);
      element.remove();
    }
  };
};

/** The run being ridden: the whole Flowline dashed ahead, the ridden part solid gold. */
const runLayers = () => [
  {
    id: RUN_TRACK_LAYER,
    type: "line",
    source: RUN_SOURCE,
    filter: ["==", ["get", "part"], "track"],
    layout: { "line-cap": "round", "line-join": "round" },
    paint: {
      "line-color": "#9fd3e4",
      "line-width": ["interpolate", ["linear"], ["zoom"], 10, 2.5, 16, 6],
      "line-dasharray": [1.2, 1.4],
      "line-opacity": ["get", "opacity"]
    }
  },
  {
    id: RUN_RIDDEN_CASING_LAYER,
    type: "line",
    source: RUN_SOURCE,
    filter: ["==", ["get", "part"], "ridden"],
    layout: { "line-cap": "round", "line-join": "round" },
    paint: {
      "line-color": "#0b0c0f",
      "line-width": ["interpolate", ["linear"], ["zoom"], 10, 6, 16, 12],
      "line-opacity": ["*", 0.6, ["get", "opacity"]]
    }
  },
  {
    id: RUN_RIDDEN_LAYER,
    type: "line",
    source: RUN_SOURCE,
    filter: ["==", ["get", "part"], "ridden"],
    layout: { "line-cap": "round", "line-join": "round" },
    paint: {
      "line-color": STAZA_MAP_PALETTE.flowlineCompleted,
      "line-width": ["interpolate", ["linear"], ["zoom"], 10, 3.5, 16, 8],
      "line-opacity": ["get", "opacity"]
    }
  }
];

const runFeatures = (frame) => {
  if (!frame || frame.presence <= 0.001) return { type: "FeatureCollection", features: [] };
  const { run } = frame.active;
  const ridden = lineUpTo(run.coordinates, frame.stats.fraction);
  const line = (part, coordinates, opacity) => ({
    type: "Feature",
    properties: { part, opacity },
    geometry: { type: "LineString", coordinates }
  });
  return {
    type: "FeatureCollection",
    features: [
      line("track", run.coordinates, frame.presence * 0.9),
      ...(ridden.length >= 2 ? [line("ridden", ridden, frame.presence)] : [])
    ]
  };
};

/**
 * Mounts the Activity Detail replay on the shared Staza MapLibre foundation. The replay
 * engine in replay.js remains the source of truth for timing, duration and collection
 * semantics; this module only renders its state as native MapLibre layers:
 *
 *   basemap -> full route (subdued) -> travelled route -> collectibles -> position marker
 *
 * Returns the same play/pause/restart control surface as the previous canvas replay, plus a
 * destroy hook, so the tab wiring stays unchanged.
 */
export const mountReplayMap = async ({
  container,
  activity,
  activityResult,
  basemap,
  onPlaybackStateChange = () => {},
  onProgress = () => {},
  onReplayStart = () => {},
  onReplayComplete = () => {},
  onReady = () => {},
  /** Each frame: the Flowline run at this moment (`{ active, stats, profile, presence, action }`) or undefined. */
  onFlowlineRun = () => {},
  /** The camera stopped (true, the person moved the map) or started again (false) following the rider. */
  onFollowChange = () => {}
}) => {
  const { route } = activity;
  const reduceMotion = globalThis.matchMedia?.("(prefers-reduced-motion: reduce)").matches ?? false;
  // Flowline runs play as a run: slower, with live numbers (replay-flowline.js).
  const runs = flowlineRuns(activityResult);
  const runDistanceAt = routeDistanceAt(route);
  const runStats = new Map();
  const statsFor = (run) => {
    if (!runStats.has(run.id)) runStats.set(run.id, createRunStats(route, run, runDistanceAt));
    return runStats.get(run.id);
  };
  // Stops fold into a short beat instead of a rider frozen for many seconds.
  const stops = detectStops(route);
  // Event-based pacing: rush through empty stretches, linger on collectibles and Flowlines.
  const pacing = replayPacing({
    startedAt: activity.startedAt,
    endedAt: activity.endedAt,
    baseSeconds: replayDurationSeconds(activityResult.duration ?? (activity.endedAt - activity.startedAt) / 1000),
    focus: replayFocusMoments(activity, activityResult),
    stops: stops.map((stop) => ({ ...stop, holdSeconds: STOP_SECONDS[stop.kind] * REPLAY_PLAYBACK_RATE })),
    stretches: runs.flatMap((run) => [
      { startMs: run.startMs, endMs: run.endMs, playSeconds: run.playSeconds * REPLAY_PLAYBACK_RATE, easeOutMs: runEaseOutMs(run) },
      // A sharp slow-down right at the start line ("GO"), then the run picks up its pace.
      { ...runStartWindow(run), holdSeconds: RUN_START_HOLD_SECONDS * REPLAY_PLAYBACK_RATE }
    ]),
    maxSeconds: MAX_REPLAY_SECONDS * REPLAY_PLAYBACK_RATE
  });
  const duration = pacing.durationSeconds;
  const sources = replayMarkers(activityResult);
  const routeCoordinates = route.map((point) => [point.longitude, point.latitude]);

  const staza = await createStazaMap(container, {
    styleUrl: basemap?.styleUrl,
    attribution: basemap?.attribution
  });
  const { map } = staza;
  await staza.ready;
  await loadCollectibleCategoryIcons(map);

  map.addSource(ROUTE_BACKGROUND_SOURCE, { type: "geojson", data: lineFeature(routeCoordinates) });
  for (const layer of stazaSubduedRouteLayers(ROUTE_BACKGROUND_SOURCE)) map.addLayer(layer);

  map.addSource(ROUTE_PROGRESS_SOURCE, { type: "geojson", data: lineFeature([]) });
  for (const layer of stazaRouteLayers(ROUTE_PROGRESS_SOURCE, { accent: ACTIVITY_ROUTE_ACCENT })) {
    map.addLayer(layer);
  }
  map.addSource(ROUTE_TAIL_SOURCE, { type: "geojson", data: lineFeature([]) });
  for (const layer of stazaRouteLayers(ROUTE_TAIL_SOURCE, { accent: ACTIVITY_ROUTE_ACCENT })) {
    map.addLayer(layer);
  }
  const trail = createTrail(route);

  ensureFartlekLayers(map);
  map.addSource(RUN_SOURCE, { type: "geojson", data: runFeatures() });
  for (const layer of runLayers()) map.addLayer(layer);
  ensureCollectibleLayers(map);

  // Before the moment and Flowline overlays, so those are drawn above the rider.
  const rider = createRiderMarker(container, map);

  const bounds = pointsToBounds([...route, ...sources]);
  let overviewPadding = FIT_PADDING;
  // The collectible moment: drawn over the map at the collectible, timed in wall-clock seconds.
  const moments = collectibleMoments(activityResult, { locale: getAppLocale() });
  const momentOverlay = createMomentOverlay(container, map, {
    reduceMotion,
    formatNumber: (value) => new Intl.NumberFormat(undefined, { maximumFractionDigits: 0 }).format(value)
  });
  const playSecondsFromCollect = (progress) => (timestampMs) =>
    (progress - pacing.progressAt(timestampMs)) * duration / REPLAY_PLAYBACK_RATE;
  const stopOverlay = createStopOverlay(container, map, stops);
  const flowlineOverlay = createFlowlineOverlay(container, map);
  /** The Flowline run at this moment, with its live numbers, or undefined. */
  const runFrameAt = (progress, timestamp) => {
    const active = activeFlowlineRun(runs, timestamp, playSecondsFromCollect(progress));
    if (!active) return undefined;
    const runStatsFor = statsFor(active.run);
    return {
      active,
      stats: runStatsFor.statsAt(timestamp),
      profile: runStatsFor.profile,
      presence: runPresence(active),
      action: actionBlend(active, { reduceMotion })
    };
  };

  const fitRoute = (padding = FIT_PADDING, { duration = 0 } = {}) => {
    overviewPadding = padding;
    if (!bounds) return;
    // The follow camera leaves its lead room as top padding on the map, and fitBounds adds its own
    // padding to it. Clear it while framing, or the route lands low and small whenever the replay
    // ends without the outro easing it away (skip to the end, or after the map was moved by hand).
    const fit = map.cameraForBounds?.(bounds, { padding, maxZoom: 15 });
    if (fit && map.easeTo) {
      map.easeTo({ ...fit, bearing: 0, pitch: 0, padding: { top: 0, right: 0, bottom: 0, left: 0 }, duration });
    } else {
      map.fitBounds(bounds, { padding, maxZoom: 15, duration });
    }
  };
  fitRoute();

  // Follow camera. Stops following once the person moves the map themselves, until the next replay.
  let followSuspended = false;
  let smoothed;
  let lastBearing = 0;
  let lastFrameAt;
  for (const type of ["dragstart", "zoomstart", "rotatestart", "pitchstart"]) {
    map.on?.(type, (event) => {
      if (!event?.originalEvent || followSuspended) return;
      followSuspended = true;
      onFollowChange(true);
    });
  }
  const overviewCamera = () => {
    const fit = map.cameraForBounds?.(bounds, { padding: overviewPadding, maxZoom: 15 });
    if (!fit) return undefined;
    const center = Array.isArray(fit.center) ? fit.center : [fit.center.lng, fit.center.lat];
    return { center, zoom: fit.zoom, bearing: 0, pitch: 0 };
  };
  const moveCamera = (progress, timestamp, runFrame) => {
    if (!bounds || followSuspended || !map.jumpTo) return;
    const overview = overviewCamera();
    if (!overview) return;
    const playSeconds = progress * duration / REPLAY_PLAYBACK_RATE;
    const blend = introOutroBlend(playSeconds, duration / REPLAY_PLAYBACK_RATE);
    // Activity time that passes per wall-clock second right now: sets windows and zoom.
    // Capped at the ordinary rate: inside a folded stop time races, but the camera should not react.
    const activityMsPerSecond = Math.min(pacing.activityMsPerSecondAt(progress), pacing.baseActivityMsPerSecond)
      * REPLAY_PLAYBACK_RATE;
    const ahead = interpolatePosition(route, timestamp + activityMsPerSecond);
    const behind = interpolatePosition(route, timestamp - activityMsPerSecond);
    const metresPerSecond = Math.max(15, distanceBetween(behind, ahead) / 2);
    const action = runFrame?.action ?? 0;
    const follow = followCamera(route, timestamp, {
      centerWindowMs: activityMsPerSecond * 0.4,
      headingWindowMs: activityMsPerSecond * 1.5,
      metresPerPlaySecond: metresPerSecond,
      pxPerSecond: 110 + (ACTION.pxPerSecond - 110) * action,
      maxZoom: FOLLOW_MAX_ZOOM + (ACTION.maxZoom - FOLLOW_MAX_ZOOM) * action,
      headingRange: ridingRange(timestamp)
    });
    // Standing still (or in a stop, where GPS jitter fakes a heading): keep facing the same way.
    if (distanceBetween(behind, ahead) < 30 || stopAt(stops, timestamp)) follow.bearing = lastBearing;
    lastBearing = follow.bearing;
    const focus = pacing.focusAt(timestamp);
    let target = { ...follow, zoom: follow.zoom + FOCUS_ZOOM * focus, pitch: FOLLOW_PITCH + FOCUS_PITCH * focus };
    // Action mode on a Flowline: chase-cam, heading taken from the segment instead of GPS.
    if (action > 0) {
      const runBearing = bearingAlongLine(runFrame.active.run.coordinates, runFrame.stats.fraction);
      const chase = {
        ...target,
        bearing: runBearing ?? target.bearing,
        // The zoom already follows the run's pace (see `ACTION.pxPerSecond`); no extra focus zoom.
        zoom: follow.zoom,
        pitch: ACTION.pitch
      };
      target = { ...mixCamera(target, chase, action), center: target.center };
      lastBearing = target.bearing;
    }
    // Smooth zoom and bearing over a fraction of a second so speed changes never jolt the camera.
    const now = performance.now();
    const dt = lastFrameAt === undefined ? 1 : Math.min(1, (now - lastFrameAt) / 1000);
    lastFrameAt = now;
    const smoothing = CAMERA_SMOOTHING_SECONDS + (ACTION.smoothingSeconds - CAMERA_SMOOTHING_SECONDS) * action;
    smoothed = smoothed ? mixCamera(smoothed, target, 1 - Math.exp(-dt / smoothing)) : target;
    smoothed.center = target.center;
    const camera = mixCamera(overview, smoothed, blend);
    // Lead room: the rider sits in the lower third while following, so the road ahead shows.
    const leadRoom = Math.round((container.clientHeight ?? 0) * (LEAD_ROOM + (ACTION.leadRoom - LEAD_ROOM) * action) * blend);
    map.jumpTo({ center: camera.center, zoom: camera.zoom, bearing: camera.bearing, pitch: camera.pitch, padding: { top: leadRoom, bottom: 0, left: 0, right: 0 } });
  };
  /** The riding time around `timestamp`: from the end of the previous stop to the start of the next. */
  const ridingRange = (timestamp) => [
    stops.findLast((stop) => stop.endMs <= timestamp)?.endMs ?? -Infinity,
    stops.find((stop) => stop.startMs >= timestamp)?.startMs ?? Infinity
  ];
  const resetCamera = () => {
    const wasSuspended = followSuspended;
    followSuspended = false;
    smoothed = undefined;
    lastFrameAt = undefined;
    if (wasSuspended) onFollowChange(false);
  };

  let shownCollectibleKey;
  let shownFlowlineCount;
  let runShown = false;
  const render = (progress, { camera = false } = {}) => {
    const timestamp = pacing.timestampAt(progress);
    const runFrame = runFrameAt(progress, timestamp);
    if (camera) moveCamera(progress, timestamp, runFrame);
    const riderAt = smoothedRiderPosition(route, timestamp);
    rider.update(riderAt);
    // The trail: the long body only every few hundred points, the short tail every frame.
    const { body, tail } = trail.update(timestamp, riderAt);
    if (body) map.getSource(ROUTE_PROGRESS_SOURCE)?.setData(lineFeature(body));
    map.getSource(ROUTE_TAIL_SOURCE)?.setData(lineFeature(tail));
    // Collectibles and Flowlines change a few times per ride: only send them when they do.
    const collectibleStates = activityCollectibleSources(sources, activityResult.events, timestamp);
    const collectibleKey = collectibleStates.map((source) => (source.activityCollected ? 1 : 0)).join("");
    if (collectibleKey !== shownCollectibleKey) {
      shownCollectibleKey = collectibleKey;
      setCollectibleData(map, collectiblesToFeatureCollection(collectibleStates));
    }
    const flowlines = activityFlowlineSources(activityResult.fartlekCompletions, timestamp);
    if (flowlines.length !== shownFlowlineCount) {
      shownFlowlineCount = flowlines.length;
      setFartlekData(map, fartleksToFeatureCollection(flowlines));
    }
    const secondsFrom = playSecondsFromCollect(progress);
    momentOverlay.update(activeCollectibleMoment(moments, secondsFrom));
    stopOverlay.update(timestamp, activeStopBeat(stops, timestamp, secondsFrom));
    // The run line changes every frame while a run is on, and not at all between runs.
    if (runFrame || runShown) map.getSource(RUN_SOURCE)?.setData(runFeatures(runFrame));
    runShown = Boolean(runFrame);
    flowlineOverlay.update(runFrame);
    onFlowlineRun(runFrame);
    onProgress(timestamp, progress);
  };

  let lastTickAt;
  let elapsed = 0;
  let frame;
  let replayStarted = false;
  /** Playback speed: 1 or 2. */
  let speed = 1;

  const play = (now) => {
    // Capped so a background tab or a long frame never jumps the replay ahead.
    const dt = lastTickAt === undefined ? 0 : Math.min(0.1, (now - lastTickAt) / 1000);
    lastTickAt = now;
    elapsed = Math.min(duration, elapsed + dt * REPLAY_PLAYBACK_RATE * speed);
    render(elapsed / duration, { camera: true });
    if (elapsed < duration) frame = requestAnimationFrame(play);
    else {
      frame = undefined;
      onPlaybackStateChange(false);
      onReplayComplete();
    }
  };

  const pause = () => {
    if (frame !== undefined) cancelAnimationFrame(frame);
    frame = undefined;
    lastTickAt = undefined;
    onPlaybackStateChange(false);
  };

  render(0);
  onReady();

  return {
    play: () => {
      if (frame !== undefined) return;
      const replayEnded = elapsed >= duration;
      if (replayEnded) {
        elapsed = 0;
        speed = 1;
        replayStarted = false;
        resetCamera();
      }
      lastFrameAt = undefined;
      lastTickAt = undefined;
      if (!replayStarted) {
        replayStarted = true;
        onReplayStart();
      }
      if (replayEnded) render(0);
      onPlaybackStateChange(true);
      frame = requestAnimationFrame(play);
    },
    pause,
    restart: () => {
      pause();
      elapsed = 0;
      speed = 1;
      replayStarted = false;
      resetCamera();
      onReplayStart();
      replayStarted = true;
      render(0);
    },
    /** Jumps to a playback progress (0..1); keeps playing if it was playing. */
    seek: (progress) => {
      const target = Math.max(0, Math.min(1, progress));
      elapsed = target * duration;
      lastTickAt = undefined;
      resetCamera();
      if (!replayStarted) {
        replayStarted = true;
        onReplayStart();
      }
      render(target, { camera: true });
    },
    get speed() { return speed; },
    /** Sets the playback speed (1 or 2); takes effect on the next frame. */
    setSpeed: (value) => { speed = value; },
    /** Jumps to the end: the final state, as if played through. */
    skipToEnd: () => {
      if (frame !== undefined) cancelAnimationFrame(frame);
      frame = undefined;
      lastTickAt = undefined;
      elapsed = duration;
      replayStarted = true;
      render(1);
      onPlaybackStateChange(false);
      onReplayComplete();
    },
    /** Follows the rider again after the person moved the map. */
    recenter: () => {
      resetCamera();
      if (frame === undefined) render(elapsed / duration, { camera: true });
    },
    /** Playback progress (0..1) at an activity timestamp, for placing things on a timeline. */
    progressAt: (timestampMs) => pacing.progressAt(timestampMs),
    /** Wall-clock length of the whole replay, in seconds. */
    playbackSeconds: duration / REPLAY_PLAYBACK_RATE,
    stops,
    /** The Flowline runs, in ride order, for the timeline and the list. */
    runs,
    fitRoute,
    destroy: () => {
      if (frame !== undefined) cancelAnimationFrame(frame);
      momentOverlay.destroy();
      stopOverlay.destroy();
      flowlineOverlay.destroy();
      rider.destroy();
      staza.destroy();
    }
  };
};
