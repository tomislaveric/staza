/**
 * Numbers for the replay HUD that sits on the map: distance ridden so far and the timeline's
 * markers. Pure functions, so they can be tested without the DOM.
 */

const distanceMeters = (a, b) => {
  const radians = Math.PI / 180;
  const dLat = (b.latitude - a.latitude) * radians, dLon = (b.longitude - a.longitude) * radians;
  const h = Math.sin(dLat / 2) ** 2 + Math.cos(a.latitude * radians) * Math.cos(b.latitude * radians) * Math.sin(dLon / 2) ** 2;
  return 2 * 6_371_000 * Math.asin(Math.sqrt(h));
};

/**
 * Returns `(timestampMs) => metres ridden so far`. Scaled so the end of the route matches the
 * activity's stated distance (`totalMeters`), which the HUD then ends on.
 */
export const routeDistanceAt = (route, totalMeters) => {
  const cumulative = new Float64Array(route.length);
  for (let i = 1; i < route.length; i++) cumulative[i] = cumulative[i - 1] + distanceMeters(route[i - 1], route[i]);
  const measured = cumulative[route.length - 1] || 1;
  const scale = Number.isFinite(totalMeters) && totalMeters > 0 ? totalMeters / measured : 1;
  return (timestampMs) => {
    if (route.length === 0 || timestampMs <= route[0].timestampMs) return 0;
    if (timestampMs >= route.at(-1).timestampMs) return cumulative[route.length - 1] * scale;
    let lo = 0, hi = route.length - 1;
    while (hi - lo > 1) {
      const mid = (lo + hi) >> 1;
      if (route[mid].timestampMs <= timestampMs) lo = mid; else hi = mid;
    }
    const span = route[hi].timestampMs - route[lo].timestampMs || 1;
    const fraction = (timestampMs - route[lo].timestampMs) / span;
    return (cumulative[lo] + (cumulative[hi] - cumulative[lo]) * fraction) * scale;
  };
};

/**
 * Markers along the timeline, placed by activity time (0..1) so it shows where in the ride
 * things happened: collectibles (revisits muted), completed Flowlines (as ranges, `at`..`endAt`)
 * and breaks.
 */
export const timelineMarks = ({ activity, activityResult }, stops = []) => {
  const span = Math.max(1, activity.endedAt - activity.startedAt);
  const at = (timestampMs) => Math.max(0, Math.min(1, (timestampMs - activity.startedAt) / span));
  return [
    ...stops
      .filter((stop) => stop.kind !== "short")
      .map((stop) => ({ kind: stop.kind === "break" ? "break" : "stop", at: at(stop.startMs), timestampMs: stop.startMs, label: stop.kind === "break" ? "Break" : "Stop" })),
    // A Flowline is a stretch of the ride: from its start (completion minus its time) to its finish.
    ...(activityResult.fartlekCompletions ?? [])
      .filter((completion) => Number.isFinite(completion.completedAtTimestampMs))
      .map((completion) => {
        const startMs = completion.completedAtTimestampMs - (Number.isFinite(completion.elapsedTimeS) ? completion.elapsedTimeS * 1000 : 0);
        return {
          kind: "flowline",
          at: at(startMs),
          endAt: at(completion.completedAtTimestampMs),
          timestampMs: startMs,
          label: completion.fartlekName
        };
      }),
    ...(activityResult.events ?? [])
      .filter((event) => Number.isFinite(event.activityTimestamp))
      .map((event) => ({
        kind: event.repeat ? "revisit" : "collectible",
        at: at(event.activityTimestamp),
        timestampMs: event.activityTimestamp,
        label: event.collectible?.name ?? event.sourceId
      }))
  ];
};

/** "64.2 km" (one decimal below 100 km, none above). */
export const hudDistanceLabel = (meters, formatNumber = (value, digits) => value.toFixed(digits)) => {
  const km = meters / 1000;
  return `${formatNumber(km, km < 100 ? 1 : 0)} km`;
};

/**
 * What the replay's one round button shows, and so what a tap does: the next speed (2×, 4×), then
 * skip to the end; restart once ended; "center on rider" while playing after the map was moved.
 */
export const replayButtonState = ({ ready, playing, ended, speed, followSuspended }) => {
  if (ended) return { kind: "restart", label: "Replay again" };
  if (!ready || !playing) return { kind: "play", label: "Play replay" };
  if (followSuspended) return { kind: "center", label: "Center on rider" };
  if (speed < 2) return { kind: "speed", nextSpeed: 2, label: "Play at 2× speed" };
  if (speed < 4) return { kind: "speed", nextSpeed: 4, label: "Play at 4× speed" };
  return { kind: "skip", label: "Skip to end" };
};
