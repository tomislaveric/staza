import { describe, expect, it } from "vitest";
import { detectStops, stopAt, stopDurationLabel, stopKind } from "./replay-stops.js";

// ~0.0009° latitude ≈ 100 m. One point per 10 s.
const ride = (segments) => {
  const route = [];
  let t = 0, latitude = 48;
  for (const segment of segments) {
    for (let k = 0; k < segment.points; k++) {
      route.push({ latitude, longitude: 8, timestampMs: t });
      t += 10_000;
      if (segment.moving) latitude += 0.0009;
      else latitude += (k % 2 ? 1 : -1) * 0.00005; // GPS jitter of a few metres
    }
  }
  return route;
};

describe("detectStops", () => {
  it("finds a stop where the rider stays in place and classifies it by length", () => {
    const route = ride([{ points: 20, moving: true }, { points: 240, moving: false }, { points: 20, moving: true }]);
    const stops = detectStops(route);
    expect(stops).toHaveLength(1);
    expect(stops[0].durationMs).toBeGreaterThanOrEqual(39 * 60_000);
    expect(stops[0].kind).toBe("break");
  });

  it("finds a stop across a gap in the recording", () => {
    const route = [
      { latitude: 48, longitude: 8, timestampMs: 0 },
      { latitude: 48.0009, longitude: 8, timestampMs: 10_000 },
      { latitude: 48.00091, longitude: 8, timestampMs: 10_000 + 17 * 60_000 },
      { latitude: 48.0018, longitude: 8, timestampMs: 20_000 + 17 * 60_000 }
    ];
    expect(detectStops(route)).toMatchObject([{ startMs: 10_000, kind: "break" }]);
  });

  it("ignores short holds and steady riding", () => {
    expect(detectStops(ride([{ points: 50, moving: true }, { points: 6, moving: false }, { points: 50, moving: true }]))).toEqual([]);
  });
});

describe("stopKind and stopAt", () => {
  it("splits short stops, pauses and breaks", () => {
    expect(stopKind(3 * 60_000)).toBe("short");
    expect(stopKind(6 * 60_000)).toBe("pause");
    expect(stopKind(12 * 60_000)).toBe("break");
  });

  it("returns the stop containing a timestamp", () => {
    const stops = [{ startMs: 100, endMs: 200 }];
    expect(stopAt(stops, 150)).toBe(stops[0]);
    expect(stopAt(stops, 250)).toBeUndefined();
  });
});

describe("stopDurationLabel", () => {
  it("formats minutes and hours", () => {
    expect(stopDurationLabel(37.9 * 60_000)).toBe("38 min");
    expect(stopDurationLabel(65 * 60_000)).toBe("1 h 05 min");
  });
});
