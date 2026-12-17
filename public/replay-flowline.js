/**
 * Flowline runs in the replay: a completed Flowline is a timed segment, so the replay plays it as
 * a run (approach → run → result) with live numbers. Pure functions only, so the timing and the
 * numbers can be tested without MapLibre or the DOM.
 *
 * Times: "activity" timestamps are milliseconds of the real ride; "wall" seconds are what the
 * viewer experiences. `secondsFrom(timestampMs)` (from the replay map) converts between them.
 */

/** Wall-clock seconds the gate shows before the start, and the result stays after the finish. */
export const RUN_APPROACH_SECONDS = 2.4;
export const RUN_RESULT_SECONDS = 2.4;
/** Extra wall-clock seconds the replay slows down for right at the start line. */
export const RUN_START_HOLD_SECONDS = 0;

/**
 * The short stretch of ride time right at the start line that the replay slows down for: from
 * just before the line to about the first 8 % of the run (10–25 s of riding).
 */
/**
 * Ride time after the finish over which playback speeds back up to normal, so the map doesn't
 * suddenly race away once the run is done (1.5 to 4 min of riding).
 */
export const runEaseOutMs = (run) => clamp(run.elapsedS * 1000, 90_000, 240_000);

export const runStartWindow = (run) => {
  const afterMs = clamp(run.elapsedS * 1000 * 0.08, 10_000, 25_000);
  return { startMs: run.startMs - 2_000, endMs: Math.min(run.endMs, run.startMs + afterMs) };
};
/** Below this the rider is "standing", and the gain ignores GPS altitude noise smaller than it. */
const GAIN_THRESHOLD_M = 3;
const SPEED_WINDOW_MS = 4_000;

const clamp = (value, min = 0, max = 1) => Math.min(max, Math.max(min, value));
const smoothstep = (edge0, edge1, x) => {
  const t = clamp((x - edge0) / (edge1 - edge0));
  return t * t * (3 - 2 * t);
};

/** Wall-clock seconds a run of this length plays for: 4 s for short ones up to 8 s for long ones. */
export const runPlaySeconds = (lengthMeters) => clamp(2 + (lengthMeters / 1000) * 1.5, 4, 8);

/**
 * The completed Flowlines of the ride as runs, in ride order. The geometry is turned to the
 * direction the rider took, so "start" and "finish" are where the run began and ended.
 */
export const flowlineRuns = (activityResult) =>
  (activityResult?.fartlekCompletions ?? [])
    .map((completion, index) => ({ completion, index }))
    .filter(({ completion }) =>
      Number.isFinite(completion.completedAtTimestampMs) && Number.isFinite(completion.elapsedTimeS) && completion.elapsedTimeS > 0)
    .map(({ completion, index }) => {
      const coordinates = completion.fartlekGeometry?.coordinates ?? [];
      const lengthMeters = Number.isFinite(completion.fartlekLengthMSnapshot) && completion.fartlekLengthMSnapshot > 0
        ? completion.fartlekLengthMSnapshot
        : lineLength(coordinates);
      const best = completion.previousBestElapsedTimeS;
      return {
        id: `${completion.fartlekId}:${index}`,
        fartlekId: completion.fartlekId,
        name: completion.fartlekName || completion.fartlekId,
        coordinates: completion.traversalDirection === "b_to_a" ? [...coordinates].reverse() : coordinates,
        lengthMeters,
        startMs: completion.completedAtTimestampMs - completion.elapsedTimeS * 1000,
        endMs: completion.completedAtTimestampMs,
        elapsedS: completion.elapsedTimeS,
        averageSpeedMps: completion.averageSpeedMps,
        previousBestS: Number.isFinite(best) && best > 0 ? best : undefined,
        hiddenFound: Boolean(completion.hiddenFound),
        xp: completion.xp,
        playSeconds: runPlaySeconds(lengthMeters)
      };
    })
    .sort((left, right) => left.startMs - right.startMs);

/**
 * The run at the current playback position, or undefined between runs. Phases: "approach"
 * (gate ahead, before the start), "run" (on the segment), "result" (just finished).
 * `sinceStart` / `sinceFinish` are wall-clock seconds from the start / finish (negative before).
 */
export const activeFlowlineRun = (runs, timestampMs, secondsFrom) => {
  let best;
  for (const run of runs) {
    const sinceStart = secondsFrom(run.startMs);
    const sinceFinish = secondsFrom(run.endMs);
    if (sinceStart < -RUN_APPROACH_SECONDS || sinceFinish > RUN_RESULT_SECONDS) continue;
    const phase = timestampMs < run.startMs ? "approach" : timestampMs < run.endMs ? "run" : "result";
    const candidate = { run, phase, sinceStart, sinceFinish };
    // Overlapping windows: the run being ridden wins, else the one whose start is nearest.
    if (!best || (phase === "run" && best.phase !== "run")
      || (phase === best.phase && Math.abs(sinceStart) < Math.abs(best.sinceStart))) best = candidate;
  }
  return best;
};

/**
 * 0..1 for the camera and the map: 0 = ordinary follow, 1 = action mode. Eases in around the
 * start and out at the end of the result beat. Reduced motion keeps the ordinary camera.
 */
export const actionBlend = (active, { reduceMotion = false } = {}) => {
  if (!active || reduceMotion) return 0;
  return smoothstep(-0.5, 0.5, active.sinceStart) * (1 - smoothstep(RUN_RESULT_SECONDS - 1, RUN_RESULT_SECONDS, active.sinceFinish));
};

/**
 * 0..1 for the gate and the HUD swap: fades in over the approach, out at the end of the result.
 * Unlike `actionBlend` it also runs with reduced motion: the numbers still matter.
 */
export const runPresence = (active) => {
  if (!active) return 0;
  return smoothstep(-RUN_APPROACH_SECONDS, -RUN_APPROACH_SECONDS + 0.5, active.sinceStart)
    * (1 - smoothstep(RUN_RESULT_SECONDS - 0.5, RUN_RESULT_SECONDS, active.sinceFinish));
};

const METRES_PER_DEGREE = 111_320;
const segmentMeters = ([lon1, lat1], [lon2, lat2]) => {
  const cosLat = Math.cos((((lat1 + lat2) / 2) * Math.PI) / 180);
  return Math.hypot((lon2 - lon1) * cosLat, lat2 - lat1) * METRES_PER_DEGREE;
};
const lineLength = (coordinates) => {
  let total = 0;
  for (let i = 1; i < coordinates.length; i++) total += segmentMeters(coordinates[i - 1], coordinates[i]);
  return total;
};

/** `[longitude, latitude]` at a 0..1 share of the line's length. */
export const pointAlongLine = (coordinates, fraction) => {
  if (coordinates.length === 0) return undefined;
  if (coordinates.length === 1) return coordinates[0];
  const target = clamp(fraction) * lineLength(coordinates);
  let walked = 0;
  for (let i = 1; i < coordinates.length; i++) {
    const length = segmentMeters(coordinates[i - 1], coordinates[i]);
    if (walked + length >= target) {
      const t = length > 0 ? (target - walked) / length : 0;
      const [a, b] = [coordinates[i - 1], coordinates[i]];
      return [a[0] + (b[0] - a[0]) * t, a[1] + (b[1] - a[1]) * t];
    }
    walked += length;
  }
  return coordinates.at(-1);
};

/** The line up to a 0..1 share of its length, ending exactly at that point. */
export const lineUpTo = (coordinates, fraction) => {
  if (coordinates.length < 2 || fraction <= 0) return [];
  const target = clamp(fraction) * lineLength(coordinates);
  const result = [coordinates[0]];
  let walked = 0;
  for (let i = 1; i < coordinates.length; i++) {
    const length = segmentMeters(coordinates[i - 1], coordinates[i]);
    if (walked + length >= target) {
      result.push(pointAlongLine(coordinates, fraction));
      return result;
    }
    result.push(coordinates[i]);
    walked += length;
  }
  return result;
};

/**
 * Compass bearing (degrees) of the line looking `aheadMeters` past the 0..1 share `fraction`:
 * a calm heading for the action camera, taken from the segment rather than from GPS noise.
 */
export const bearingAlongLine = (coordinates, fraction, aheadMeters = 150) => {
  const length = lineLength(coordinates);
  if (length <= 0) return undefined;
  const ahead = aheadMeters / length;
  // Near the finish, look at the last stretch instead of a point past the end.
  const fromFraction = Math.max(0, Math.min(clamp(fraction), 1 - ahead));
  const a = pointAlongLine(coordinates, fromFraction);
  const b = pointAlongLine(coordinates, Math.min(1, fromFraction + ahead));
  const cosLat = Math.cos((a[1] * Math.PI) / 180);
  const east = (b[0] - a[0]) * cosLat, north = b[1] - a[1];
  if (east === 0 && north === 0) return undefined;
  return (Math.atan2(east, north) * 180) / Math.PI;
};

/** Altitude at a timestamp, interpolated between the two route points around it, if both have one. */
const elevationAt = (route, timestampMs) => {
  let lo = 0, hi = route.length - 1;
  if (hi < 0) return undefined;
  if (timestampMs <= route[0].timestampMs) return route[0].elevationM;
  if (timestampMs >= route[hi].timestampMs) return route[hi].elevationM;
  while (hi - lo > 1) {
    const mid = (lo + hi) >> 1;
    if (route[mid].timestampMs <= timestampMs) lo = mid; else hi = mid;
  }
  const a = route[lo].elevationM, b = route[hi].elevationM;
  if (!Number.isFinite(a) || !Number.isFinite(b)) return Number.isFinite(a) ? a : Number.isFinite(b) ? b : undefined;
  const span = route[hi].timestampMs - route[lo].timestampMs || 1;
  return a + (b - a) * ((timestampMs - route[lo].timestampMs) / span);
};

/** Climbed metres along a series of altitudes, ignoring wobbles smaller than the threshold. */
export const elevationGain = (elevations, threshold = GAIN_THRESHOLD_M) => {
  const gains = [0];
  let reference = elevations[0];
  let total = 0;
  for (let i = 1; i < elevations.length; i++) {
    const value = elevations[i];
    if (value > reference + threshold) {
      total += value - reference;
      reference = value;
    } else if (value < reference) {
      reference = value;
    }
    gains.push(total);
  }
  return gains;
};

/**
 * Prepares the live numbers of one run against the ride's route. `distanceAt(timestampMs)` gives
 * metres ridden (see `routeDistanceAt`). Returns the elevation profile (for the sparkline; absent
 * when the track has no altitude) and `statsAt(timestampMs)` for each frame.
 */
export const createRunStats = (route, run, distanceAt) => {
  const startDistance = distanceAt(run.startMs);
  const ridden = distanceAt(run.endMs) - startDistance;
  const totalMs = run.endMs - run.startMs;
  // Metres along the segment: the route's own distance scaled so the finish is exactly its length.
  const metresAlong = (timestampMs) => {
    const t = clamp(timestampMs, run.startMs, run.endMs);
    return ridden > 0
      ? clamp(((distanceAt(t) - startDistance) / ridden) * run.lengthMeters, 0, run.lengthMeters)
      : run.lengthMeters * ((t - run.startMs) / (totalMs || 1));
  };

  const inside = route.filter((point) => point.timestampMs >= run.startMs && point.timestampMs <= run.endMs);
  const withElevation = inside.filter((point) => Number.isFinite(point.elevationM));
  const hasElevation = inside.length >= 2 && withElevation.length >= inside.length * 0.8;
  let profile;
  if (hasElevation) {
    const samples = [run.startMs, ...withElevation.map((point) => point.timestampMs), run.endMs];
    const elevations = samples.map((timestampMs) => elevationAt(route, timestampMs));
    const gains = elevationGain(elevations);
    profile = samples.map((timestampMs, index) => ({
      timestampMs,
      fraction: metresAlong(timestampMs) / run.lengthMeters,
      elevationM: elevations[index],
      gainM: gains[index]
    }));
  }

  const gainAt = (timestampMs) => {
    if (!profile) return undefined;
    let gain = 0;
    for (const sample of profile) {
      if (sample.timestampMs > timestampMs) break;
      gain = sample.gainM;
    }
    return gain;
  };

  const speedScale = ridden > 0 ? run.lengthMeters / ridden : 1;
  const statsAt = (timestampMs) => {
    const t = clamp(timestampMs, run.startMs, run.endMs);
    const finished = timestampMs >= run.endMs;
    const elapsedS = finished ? run.elapsedS : (t - run.startMs) / 1000;
    const distanceMeters = finished ? run.lengthMeters : metresAlong(t);
    const fraction = run.lengthMeters > 0 ? distanceMeters / run.lengthMeters : 0;
    const from = Math.max(run.startMs, t - SPEED_WINDOW_MS), to = Math.min(run.endMs, t + SPEED_WINDOW_MS);
    const speedMps = finished || to - from < 1_000
      ? run.averageSpeedMps
      : Math.max(0, ((distanceAt(to) - distanceAt(from)) * speedScale) / ((to - from) / 1000));
    const best = run.previousBestS;
    return {
      elapsedS,
      distanceMeters,
      fraction,
      speedMps,
      elevationM: profile ? elevationAt(route, t) : undefined,
      gainM: gainAt(t),
      // Linear pace model: where the best run would have been at this share of the segment.
      gapS: best === undefined ? undefined : finished ? run.elapsedS - best : elapsedS - best * fraction,
      ghostFraction: best === undefined ? undefined : clamp(elapsedS / best),
      finished
    };
  };

  return { profile, statsAt };
};

/** "−0:06" (ahead of the best) or "+0:04" (behind); "±0:00" when level. */
export const formatGap = (seconds) => {
  const rounded = Math.round(seconds);
  const sign = rounded < 0 ? "−" : rounded > 0 ? "+" : "±";
  const total = Math.abs(rounded);
  return `${sign}${Math.floor(total / 60)}:${String(total % 60).padStart(2, "0")}`;
};

/** The result line under the time: "New best −0:08", "+0:05 vs best" or "First run". */
export const runVerdict = (run) => {
  if (run.previousBestS === undefined) return { kind: "first", label: "First run" };
  const gap = run.elapsedS - run.previousBestS;
  if (Math.round(gap) < 0) return { kind: "best", label: `New best ${formatGap(gap)}` };
  return { kind: "slower", label: `${formatGap(gap)} vs best` };
};

/** Polyline points (SVG `points`) for the elevation sparkline, `width` × `height`. */
export const profilePoints = (profile, width, height) => {
  if (!profile?.length) return "";
  const elevations = profile.map((sample) => sample.elevationM);
  const min = Math.min(...elevations), max = Math.max(...elevations);
  const range = Math.max(10, max - min);
  const base = min - (range - (max - min)) / 2;
  return profile
    .map((sample) => `${(sample.fraction * width).toFixed(1)},${(height - ((sample.elevationM - base) / range) * height).toFixed(1)}`)
    .join(" ");
};
