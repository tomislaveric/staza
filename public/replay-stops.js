/**
 * Stops in an activity's route, for the replay: places where the rider stayed within a small
 * radius for a while (a coffee break, a traffic light, a paused recording). Presentation only:
 * the replay folds them into a short beat instead of showing a frozen rider for many seconds.
 */

export const STOP_RADIUS_METERS = 40;
export const MIN_STOP_MS = 2 * 60_000;
/** From this length a stop gets a visible beat (pause sign); from BREAK_MS a coffee cup. */
export const MARKED_STOP_MS = 5 * 60_000;
export const BREAK_MS = 10 * 60_000;
/** Wall-clock seconds a stop takes in the replay, by kind. */
export const STOP_SECONDS = { short: 0.5, pause: 1.4, break: 2.2 };

const distanceMeters = (a, b) => {
  const radians = Math.PI / 180;
  const dLat = (b.latitude - a.latitude) * radians, dLon = (b.longitude - a.longitude) * radians;
  const h = Math.sin(dLat / 2) ** 2 + Math.cos(a.latitude * radians) * Math.cos(b.latitude * radians) * Math.sin(dLon / 2) ** 2;
  return 2 * 6_371_000 * Math.asin(Math.sqrt(h));
};

export const stopKind = (durationMs) =>
  durationMs >= BREAK_MS ? "break" : durationMs >= MARKED_STOP_MS ? "pause" : "short";

/**
 * Walks the route once: from each point, extends as long as the following points stay within
 * `radiusMeters` of it. A run lasting at least `minMs` is a stop, placed at the run's centroid.
 */
export const detectStops = (route, { radiusMeters = STOP_RADIUS_METERS, minMs = MIN_STOP_MS } = {}) => {
  const stops = [];
  let i = 0;
  while (i < route.length - 1) {
    let end = i;
    while (end + 1 < route.length && distanceMeters(route[i], route[end + 1]) <= radiusMeters) end++;
    const durationMs = route[end].timestampMs - route[i].timestampMs;
    if (durationMs >= minMs) {
      let latitude = 0, longitude = 0;
      for (let k = i; k <= end; k++) { latitude += route[k].latitude; longitude += route[k].longitude; }
      const count = end - i + 1;
      stops.push({
        startMs: route[i].timestampMs,
        endMs: route[end].timestampMs,
        durationMs,
        latitude: latitude / count,
        longitude: longitude / count,
        kind: stopKind(durationMs)
      });
      i = end;
    } else {
      i++;
    }
  }
  return stops;
};

/** The stop the activity is in at `timestampMs`, or undefined. */
export const stopAt = (stops, timestampMs) =>
  stops.find((stop) => timestampMs >= stop.startMs && timestampMs <= stop.endMs);

/** "38 min", or "1 h 05 min" for long breaks. */
export const stopDurationLabel = (durationMs) => {
  const minutes = Math.round(durationMs / 60_000);
  if (minutes < 60) return `${minutes} min`;
  return `${Math.floor(minutes / 60)} h ${String(minutes % 60).padStart(2, "0")} min`;
};
