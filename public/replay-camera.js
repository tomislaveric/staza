import { interpolatePosition } from "./replay.js";

/**
 * Camera and pacing for the Activity Detail replay. Pure functions only: the replay map asks
 * them for "where is the activity at this moment of playback" and "where should the camera be",
 * so both can be tested without MapLibre.
 *
 * Pacing: playback no longer runs at a constant rate. Each focus moment (a collectible, a
 * Flowline, the start and the finish) adds a Gaussian bump to a playback weight over activity
 * time. Playback time is the integral of that weight, so the replay rushes through empty
 * stretches and lingers around the moments that matter.
 */

const GRID = 4000;
const DEFAULT_SIGMA = 0.012; // share of the activity's duration covered by one focus bump
const SQRT_PI = Math.sqrt(Math.PI);

const clamp = (value, min, max) => Math.min(max, Math.max(min, value));
const smoothstep = (edge0, edge1, x) => {
  const t = clamp((x - edge0) / (edge1 - edge0), 0, 1);
  return t * t * (3 - 2 * t);
};

/**
 * @param {object} options
 * @param {number} options.startedAt  activity start (ms)
 * @param {number} options.endedAt    activity end (ms)
 * @param {number} options.baseSeconds playback length of the activity without any holds
 * @param {{ timestampMs: number, holdSeconds: number }[]} options.focus extra playback time per moment
 * @param {number} [options.maxSeconds] cap for the total length; holds shrink to fit
 * @param {{ startMs: number, endMs: number, holdSeconds: number }[]} [options.stops] stretches
 *   that take a fixed playback time instead of their real share (stops fold into a short beat)
 * @param {{ startMs: number, endMs: number, playSeconds?: number, holdSeconds?: number, easeOutMs?: number }[]} [options.stretches] the
 *   opposite: stretches that get at least this playback time (Flowline runs), or `holdSeconds`
 *   more than their share (a sharp slow-down at a start line, where a focus bump would be too
 *   wide). Like the focus holds, the extra time shrinks when the replay would get longer than
 *   `maxSeconds`. `easeOutMs` lets playback speed back up gradually after the stretch.
 */
export const replayPacing = ({ startedAt, endedAt, baseSeconds, focus = [], stops = [], stretches = [], maxSeconds = Infinity, sigma = DEFAULT_SIGMA }) => {
  const span = Math.max(1, endedAt - startedAt);
  const bumps = focus
    .filter((moment) => Number.isFinite(moment.timestampMs) && moment.holdSeconds > 0)
    .map((moment) => ({
      p: clamp((moment.timestampMs - startedAt) / span, 0, 1),
      amplitude: moment.holdSeconds / (baseSeconds * sigma * SQRT_PI)
    }));

  const folds = stops
    .map((stop) => ({
      from: clamp((stop.startMs - startedAt) / span, 0, 1),
      to: clamp((stop.endMs - startedAt) / span, 0, 1),
      holdSeconds: stop.holdSeconds
    }))
    .filter((fold) => fold.to > fold.from && fold.holdSeconds > 0)
    .map((fold) => ({ ...fold, weight: fold.holdSeconds / (baseSeconds * (fold.to - fold.from)) }));
  const baseWeight = (p) => {
    for (const fold of folds) if (p >= fold.from && p <= fold.to) return Math.min(1, fold.weight);
    return 1;
  };

  // Extra weight on top of the base rate, so the window takes `playSeconds` in all.
  const slows = stretches
    .map((stretch) => ({
      from: clamp((stretch.startMs - startedAt) / span, 0, 1),
      to: clamp((stretch.endMs - startedAt) / span, 0, 1),
      playSeconds: stretch.playSeconds ?? 0,
      holdSeconds: stretch.holdSeconds ?? 0,
      tail: Math.max(0, (stretch.easeOutMs ?? 0) / span)
    }))
    .filter((slow) => slow.to > slow.from && (slow.playSeconds > 0 || slow.holdSeconds > 0))
    .map((slow) => ({ ...slow, extra: Math.max(0, slow.playSeconds / (baseSeconds * (slow.to - slow.from)) - 1) + (slow.holdSeconds ?? 0) / (baseSeconds * (slow.to - slow.from)) }))
    .filter((slow) => slow.extra > 0);
  const slowSum = (p, scale) => {
    let sum = 0;
    for (const slow of slows) {
      if (p >= slow.from && p <= slow.to) sum += scale * slow.extra;
      else if (p > slow.to && p < slow.to + slow.tail) {
        // Ease out: the playback rate (1 / weight) climbs back to normal smoothly, no jump.
        const rateInside = 1 / (1 + scale * slow.extra);
        const rate = rateInside + (1 - rateInside) * smoothstep(0, 1, (p - slow.to) / slow.tail);
        sum += 1 / rate - 1;
      }
    }
    return sum;
  };

  const bumpSum = (p, scale) => slowSum(p, scale) + bumps.reduce((sum, bump) => sum + scale * bump.amplitude * Math.exp(-(((p - bump.p) / sigma) ** 2)), 0);
  const integrate = (scale) => {
    const cumulative = new Float64Array(GRID + 1);
    let previous = baseWeight(0) + bumpSum(0, scale);
    for (let i = 1; i <= GRID; i++) {
      const current = baseWeight(i / GRID) + bumpSum(i / GRID, scale);
      cumulative[i] = cumulative[i - 1] + (previous + current) / (2 * GRID);
      previous = current;
    }
    return cumulative;
  };

  let scale = 1;
  let cumulative = integrate(scale);
  const baseTotal = integrate(0)[GRID];
  if (baseSeconds * cumulative[GRID] > maxSeconds && cumulative[GRID] > baseTotal) {
    scale = Math.max(0, (maxSeconds / baseSeconds - baseTotal) / (cumulative[GRID] - baseTotal));
    cumulative = integrate(scale);
  }
  const total = cumulative[GRID];
  const durationSeconds = Math.round(Math.min(maxSeconds, baseSeconds * total) * 1000) / 1000;

  const progressAtFraction = (p) => {
    const x = clamp(p, 0, 1) * GRID, i = Math.min(GRID - 1, Math.floor(x));
    return (cumulative[i] + (cumulative[i + 1] - cumulative[i]) * (x - i)) / total;
  };
  const fractionAtProgress = (u) => {
    const target = clamp(u, 0, 1) * total;
    let lo = 0, hi = GRID;
    while (hi - lo > 1) {
      const mid = (lo + hi) >> 1;
      if (cumulative[mid] < target) lo = mid; else hi = mid;
    }
    const segment = cumulative[hi] - cumulative[lo] || 1;
    return (lo + (target - cumulative[lo]) / segment) / GRID;
  };

  const timestampAt = (u) => (u >= 1 ? endedAt : u <= 0 ? startedAt : startedAt + span * fractionAtProgress(u));
  return {
    durationSeconds,
    /** Activity milliseconds per playback second on an ordinary stretch (no hold, no stop). */
    baseActivityMsPerSecond: span / baseSeconds,
    timestampAt,
    progressAt: (timestampMs) => progressAtFraction((timestampMs - startedAt) / span),
    /** 0 far from any focus moment, 1 right at one. Drives camera zoom and pitch. */
    focusAt: (timestampMs) => {
      const p = (timestampMs - startedAt) / span;
      return Math.min(1, bumps.reduce((sum, bump) => sum + Math.exp(-(((p - bump.p) / sigma) ** 2)), 0));
    },
    /** Activity milliseconds that pass per playback second at progress `u`. */
    activityMsPerSecondAt: (u) => {
      const delta = 0.002;
      const a = timestampAt(Math.max(0, u - delta)), b = timestampAt(Math.min(1, u + delta));
      return (b - a) / ((Math.min(1, u + delta) - Math.max(0, u - delta)) * durationSeconds);
    }
  };
};

const METRES_PER_DEGREE = 111_320;
const positionAt = (route, timestampMs) => interpolatePosition(route, timestampMs);

/**
 * Camera that follows the rider: centred on the route averaged around the current moment (so
 * GPS noise and short wiggles don't shake it), facing the direction of travel over a longer
 * window, and zoomed so the rider covers roughly `pxPerSecond` of screen per playback second.
 * `headingRange` ([fromMs, toMs]) limits the heading window, for example to the riding between stops.
 */
export const followCamera = (route, timestampMs, { centerWindowMs, headingWindowMs, metresPerPlaySecond, pxPerSecond = 110, maxZoom = 15.5, headingRange = [-Infinity, Infinity] }) => {
  let longitude = 0, latitude = 0;
  const samples = 9;
  for (let i = 0; i < samples; i++) {
    const point = positionAt(route, timestampMs + centerWindowMs * ((2 * i) / (samples - 1) - 1));
    longitude += point.longitude; latitude += point.latitude;
  }
  longitude /= samples; latitude /= samples;

  // `headingRange` keeps the heading to riding time, so a stop's GPS jitter can't fake a direction.
  const from = positionAt(route, Math.max(headingRange[0], timestampMs - headingWindowMs));
  const to = positionAt(route, Math.min(headingRange[1], timestampMs + headingWindowMs));
  const cosLat = Math.cos((latitude * Math.PI) / 180);
  const east = (to.longitude - from.longitude) * cosLat, north = to.latitude - from.latitude;
  const bearing = east === 0 && north === 0 ? 0 : (Math.atan2(east, north) * 180) / Math.PI;

  const metresPerPixel = Math.max(0.05, metresPerPlaySecond / pxPerSecond);
  const zoom = clamp(Math.log2((156_543.03 * cosLat) / metresPerPixel), 10, maxZoom);
  return { center: [longitude, latitude], bearing, zoom };
};

/** Linear blend of two camera states; bearing turns the short way round. */
export const mixCamera = (from, to, t) => {
  const lerp = (a, b) => a + (b - a) * t;
  const turn = ((((to.bearing - from.bearing) % 360) + 540) % 360) - 180;
  return {
    center: [lerp(from.center[0], to.center[0]), lerp(from.center[1], to.center[1])],
    zoom: lerp(from.zoom, to.zoom),
    bearing: from.bearing + turn * t,
    pitch: lerp(from.pitch, to.pitch)
  };
};

/** 0 = route overview, 1 = follow camera. Flies in after the start and back out before the end. */
export const introOutroBlend = (playSeconds, durationSeconds) =>
  smoothstep(0.3, 2.2, playSeconds) * (1 - smoothstep(durationSeconds - 2.2, durationSeconds - 0.2, playSeconds));

export { METRES_PER_DEGREE };
