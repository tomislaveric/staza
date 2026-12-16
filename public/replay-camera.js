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
 */
export const replayPacing = ({ startedAt, endedAt, baseSeconds, focus = [], maxSeconds = Infinity, sigma = DEFAULT_SIGMA }) => {
  const span = Math.max(1, endedAt - startedAt);
  const bumps = focus
    .filter((moment) => Number.isFinite(moment.timestampMs) && moment.holdSeconds > 0)
    .map((moment) => ({
      p: clamp((moment.timestampMs - startedAt) / span, 0, 1),
      amplitude: moment.holdSeconds / (baseSeconds * sigma * SQRT_PI)
    }));

  const bumpSum = (p, scale) => bumps.reduce((sum, bump) => sum + scale * bump.amplitude * Math.exp(-(((p - bump.p) / sigma) ** 2)), 0);
  const integrate = (scale) => {
    const cumulative = new Float64Array(GRID + 1);
    let previous = 1 + bumpSum(0, scale);
    for (let i = 1; i <= GRID; i++) {
      const current = 1 + bumpSum(i / GRID, scale);
      cumulative[i] = cumulative[i - 1] + (previous + current) / (2 * GRID);
      previous = current;
    }
    return cumulative;
  };

  let scale = 1;
  let cumulative = integrate(scale);
  if (baseSeconds * cumulative[GRID] > maxSeconds && cumulative[GRID] > 1) {
    scale = (maxSeconds / baseSeconds - 1) / (cumulative[GRID] - 1);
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
 */
export const followCamera = (route, timestampMs, { centerWindowMs, headingWindowMs, metresPerPlaySecond, pxPerSecond = 110 }) => {
  let longitude = 0, latitude = 0;
  const samples = 9;
  for (let i = 0; i < samples; i++) {
    const point = positionAt(route, timestampMs + centerWindowMs * ((2 * i) / (samples - 1) - 1));
    longitude += point.longitude; latitude += point.latitude;
  }
  longitude /= samples; latitude /= samples;

  const from = positionAt(route, timestampMs - headingWindowMs), to = positionAt(route, timestampMs + headingWindowMs);
  const cosLat = Math.cos((latitude * Math.PI) / 180);
  const east = (to.longitude - from.longitude) * cosLat, north = to.latitude - from.latitude;
  const bearing = east === 0 && north === 0 ? 0 : (Math.atan2(east, north) * 180) / Math.PI;

  const metresPerPixel = Math.max(0.05, metresPerPlaySecond / pxPerSecond);
  const zoom = clamp(Math.log2((156_543.03 * cosLat) / metresPerPixel), 10, 15.5);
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
