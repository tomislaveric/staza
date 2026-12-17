import { createStazaMap } from "./shared/map/staza-map.js";
import { stazaRouteLayers, stazaSubduedRouteLayers } from "./shared/map/staza-route-layers.js";
import { ensureFartlekLayers, fartleksToFeatureCollection, setFartlekData } from "./shared/map/staza-fartlek-layers.js";
import {
  ensureCollectibleLayers,
  loadCollectibleCategoryIcons,
  setCollectibleData
} from "./shared/map/staza-collectible-layers.js";
import { collectiblesToFeatureCollection } from "./shared/map/staza-collectible-features.js";
import { lineFeature, pointFeature, pointsToBounds } from "./shared/map/staza-map-utils.js";
import { REPLAY_PLAYBACK_RATE, interpolatePosition, markerState, replayDurationSeconds, replayMarkers } from "../replay.js";
import { STAZA_MAP_PALETTE } from "./shared/map/staza-map-palette.js";
import { followCamera, introOutroBlend, mixCamera, replayPacing } from "../replay-camera.js";
import { activeCollectibleMoment, collectibleMoments } from "../replay-moment.js";
import { createMomentOverlay } from "./replay-moment-overlay.js";
import { STOP_SECONDS, detectStops, stopAt } from "../replay-stops.js";
import { activeStopBeat, createStopOverlay } from "./replay-stop-overlay.js";
import { getAppLocale } from "../app-locales.js";

const ROUTE_BACKGROUND_SOURCE = "staza-activity-route-background";
const ROUTE_PROGRESS_SOURCE = "staza-activity-route";
const POSITION_SOURCE = "staza-activity-position";

const POSITION_HALO_LAYER = "staza-activity-position-halo";
const POSITION_LAYER = "staza-activity-position";

/** The travelled activity route reads clearly in a Staza accent, distinct from the quest gold. */
const ACTIVITY_ROUTE_ACCENT = STAZA_MAP_PALETTE.activityRoute;
const POSITION_ACCENT = STAZA_MAP_PALETTE.position;
const FIT_PADDING = 48;

/** Extra wall-clock seconds the replay lingers on each kind of moment (see replay-camera.js). */
const HOLD_SECONDS = { collectible: 4, revisit: 2, flowline: 1.5, start: 1.5, finish: 1 };
const MAX_REPLAY_SECONDS = 240;
const FOLLOW_PITCH = 35;
const FOCUS_PITCH = 20;
const FOCUS_ZOOM = 1;
const CAMERA_SMOOTHING_SECONDS = 0.35;
const LEAD_ROOM = 0.3;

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
 * The travelled portion of the route as a `[longitude, latitude]` list, with the current
 * interpolated position appended so the progress line always reaches the rider.
 */
export const traveledCoordinates = (route, timestampMs) => {
  const coordinates = route
    .filter((point) => point.timestampMs <= timestampMs)
    .map((point) => [point.longitude, point.latitude]);
  const head = interpolatePosition(route, timestampMs);
  if (head) coordinates.push([head.longitude, head.latitude]);
  return coordinates;
};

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

const positionLayers = () => [
  {
    id: POSITION_HALO_LAYER,
    type: "circle",
    source: POSITION_SOURCE,
    paint: {
      "circle-radius": ["interpolate", ["linear"], ["zoom"], 9, 9, 15, 16],
      "circle-color": POSITION_ACCENT,
      "circle-opacity": 0.18
    }
  },
  {
    id: POSITION_LAYER,
    type: "circle",
    source: POSITION_SOURCE,
    paint: {
      "circle-radius": ["interpolate", ["linear"], ["zoom"], 9, 4, 15, 7],
      "circle-color": STAZA_MAP_PALETTE.positionCore,
      "circle-stroke-width": 2,
      "circle-stroke-color": POSITION_ACCENT
    }
  }
];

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
  onReady = () => {}
}) => {
  const { route } = activity;
  // Stops fold into a short beat instead of a rider frozen for many seconds.
  const stops = detectStops(route);
  // Event-based pacing: rush through empty stretches, linger on collectibles and Flowlines.
  const pacing = replayPacing({
    startedAt: activity.startedAt,
    endedAt: activity.endedAt,
    baseSeconds: replayDurationSeconds(activityResult.duration ?? (activity.endedAt - activity.startedAt) / 1000),
    focus: replayFocusMoments(activity, activityResult),
    stops: stops.map((stop) => ({ ...stop, holdSeconds: STOP_SECONDS[stop.kind] * REPLAY_PLAYBACK_RATE })),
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

  ensureFartlekLayers(map);
  ensureCollectibleLayers(map);

  map.addSource(POSITION_SOURCE, { type: "geojson", data: pointFeature() });
  for (const layer of positionLayers()) map.addLayer(layer);

  const bounds = pointsToBounds([...route, ...sources]);
  let overviewPadding = FIT_PADDING;
  // The collectible moment: drawn over the map at the collectible, timed in wall-clock seconds.
  const moments = collectibleMoments(activityResult, { locale: getAppLocale() });
  const momentOverlay = createMomentOverlay(container, map, {
    reduceMotion: globalThis.matchMedia?.("(prefers-reduced-motion: reduce)").matches ?? false,
    formatNumber: (value) => new Intl.NumberFormat(undefined, { maximumFractionDigits: 0 }).format(value)
  });
  const playSecondsFromCollect = (progress) => (timestampMs) =>
    (progress - pacing.progressAt(timestampMs)) * duration / REPLAY_PLAYBACK_RATE;
  const stopOverlay = createStopOverlay(container, map, stops);

  const fitRoute = (padding = FIT_PADDING, { duration = 0 } = {}) => {
    overviewPadding = padding;
    if (bounds) map.fitBounds(bounds, { padding, maxZoom: 15, duration });
  };
  fitRoute();

  // Follow camera. Stops following once the person moves the map themselves, until the next replay.
  let followSuspended = false;
  let smoothed;
  let lastBearing = 0;
  let lastFrameAt;
  for (const type of ["dragstart", "zoomstart", "rotatestart", "pitchstart"]) {
    map.on?.(type, (event) => { if (event?.originalEvent) followSuspended = true; });
  }
  const overviewCamera = () => {
    const fit = map.cameraForBounds?.(bounds, { padding: overviewPadding, maxZoom: 15 });
    if (!fit) return undefined;
    const center = Array.isArray(fit.center) ? fit.center : [fit.center.lng, fit.center.lat];
    return { center, zoom: fit.zoom, bearing: 0, pitch: 0 };
  };
  const moveCamera = (progress, timestamp) => {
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
    const follow = followCamera(route, timestamp, {
      centerWindowMs: activityMsPerSecond * 0.4,
      headingWindowMs: activityMsPerSecond * 1.5,
      metresPerPlaySecond: metresPerSecond,
      headingRange: ridingRange(timestamp)
    });
    // Standing still (or in a stop, where GPS jitter fakes a heading): keep facing the same way.
    if (distanceBetween(behind, ahead) < 30 || stopAt(stops, timestamp)) follow.bearing = lastBearing;
    lastBearing = follow.bearing;
    const focus = pacing.focusAt(timestamp);
    const target = { ...follow, zoom: follow.zoom + FOCUS_ZOOM * focus, pitch: FOLLOW_PITCH + FOCUS_PITCH * focus };
    // Smooth zoom and bearing over a fraction of a second so speed changes never jolt the camera.
    const now = performance.now();
    const dt = lastFrameAt === undefined ? 1 : Math.min(1, (now - lastFrameAt) / 1000);
    lastFrameAt = now;
    smoothed = smoothed ? mixCamera(smoothed, target, 1 - Math.exp(-dt / CAMERA_SMOOTHING_SECONDS)) : target;
    smoothed.center = target.center;
    const camera = mixCamera(overview, smoothed, blend);
    // Lead room: the rider sits in the lower third while following, so the road ahead shows.
    const leadRoom = Math.round((container.clientHeight ?? 0) * LEAD_ROOM * blend);
    map.jumpTo({ center: camera.center, zoom: camera.zoom, bearing: camera.bearing, pitch: camera.pitch, padding: { top: leadRoom, bottom: 0, left: 0, right: 0 } });
  };
  /** The riding time around `timestamp`: from the end of the previous stop to the start of the next. */
  const ridingRange = (timestamp) => [
    stops.findLast((stop) => stop.endMs <= timestamp)?.endMs ?? -Infinity,
    stops.find((stop) => stop.startMs >= timestamp)?.startMs ?? Infinity
  ];
  const resetCamera = () => { followSuspended = false; smoothed = undefined; lastFrameAt = undefined; };

  const render = (progress, { camera = false } = {}) => {
    const timestamp = pacing.timestampAt(progress);
    if (camera) moveCamera(progress, timestamp);
    map.getSource(ROUTE_PROGRESS_SOURCE)?.setData(lineFeature(traveledCoordinates(route, timestamp)));
    const rider = interpolatePosition(route, timestamp);
    map.getSource(POSITION_SOURCE)?.setData(
      pointFeature(rider ? [rider.longitude, rider.latitude] : undefined)
    );
    setCollectibleData(
      map,
      collectiblesToFeatureCollection(activityCollectibleSources(sources, activityResult.events, timestamp))
    );
    setFartlekData(
      map,
      fartleksToFeatureCollection(activityFlowlineSources(
        activityResult.fartlekCompletions,
        timestamp
      ))
    );
    const secondsFrom = playSecondsFromCollect(progress);
    momentOverlay.update(activeCollectibleMoment(moments, secondsFrom));
    stopOverlay.update(timestamp, activeStopBeat(stops, timestamp, secondsFrom));
    onProgress(timestamp, progress);
  };

  let startedAt;
  let elapsed = 0;
  let frame;
  let replayStarted = false;

  const play = (now) => {
    if (startedAt === undefined) startedAt = now - elapsed * 1000 / REPLAY_PLAYBACK_RATE;
    elapsed = Math.min(duration, (now - startedAt) / 1000 * REPLAY_PLAYBACK_RATE);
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
    startedAt = undefined;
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
        startedAt = undefined;
        replayStarted = false;
        resetCamera();
      }
      lastFrameAt = undefined;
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
      startedAt = undefined;
      smoothed = undefined;
      lastFrameAt = undefined;
      if (!replayStarted) {
        replayStarted = true;
        onReplayStart();
      }
      render(target, { camera: true });
    },
    /** Playback progress (0..1) at an activity timestamp, for placing things on a timeline. */
    progressAt: (timestampMs) => pacing.progressAt(timestampMs),
    /** Wall-clock length of the whole replay, in seconds. */
    playbackSeconds: duration / REPLAY_PLAYBACK_RATE,
    stops,
    fitRoute,
    destroy: () => {
      if (frame !== undefined) cancelAnimationFrame(frame);
      momentOverlay.destroy();
      stopOverlay.destroy();
      staza.destroy();
    }
  };
};
