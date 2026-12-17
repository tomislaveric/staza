import { describe, expect, it } from "vitest";
import { followCamera, introOutroBlend, mixCamera, replayPacing } from "./replay-camera.js";

const startedAt = 0;
const endedAt = 3_600_000; // one hour

describe("replayPacing", () => {
  it("plays linearly when there are no events to linger on", () => {
    const pacing = replayPacing({ startedAt, endedAt, baseSeconds: 20, focus: [] });

    expect(pacing.durationSeconds).toBe(20);
    expect(pacing.timestampAt(0)).toBe(startedAt);
    expect(pacing.timestampAt(1)).toBe(endedAt);
    expect(pacing.timestampAt(0.5)).toBeCloseTo(endedAt / 2, -3);
  });

  it("adds hold time for each event and slows playback around it", () => {
    const eventAt = endedAt / 2;
    const pacing = replayPacing({ startedAt, endedAt, baseSeconds: 20, focus: [{ timestampMs: eventAt, holdSeconds: 2 }] });

    expect(pacing.durationSeconds).toBeCloseTo(22, 5);
    // Activity time passed per playback second is much lower at the event than far from it.
    const step = 0.01;
    const near = pacing.timestampAt(pacing.progressAt(eventAt) + step) - pacing.timestampAt(pacing.progressAt(eventAt));
    const far = pacing.timestampAt(0.05 + step) - pacing.timestampAt(0.05);
    expect(near).toBeLessThan(far / 3);
    expect(pacing.focusAt(eventAt)).toBeCloseTo(1, 1);
    expect(pacing.focusAt(endedAt * 0.1)).toBeLessThan(0.05);
  });

  it("caps the total length and shrinks holds to fit", () => {
    const focus = Array.from({ length: 30 }, (_, i) => ({ timestampMs: (i + 0.5) * 120_000, holdSeconds: 2 }));
    const pacing = replayPacing({ startedAt, endedAt, baseSeconds: 20, focus, maxSeconds: 40 });

    expect(pacing.durationSeconds).toBe(40);
    expect(pacing.timestampAt(1)).toBe(endedAt);
  });

  it("gives a stretch (a Flowline run) its playback time and shrinks it under the cap", () => {
    // Minutes 30 to 33 of a one-hour ride: 1 s of a 20 s replay, stretched to 5 s.
    const stretches = [{ startMs: 1_800_000, endMs: 1_980_000, playSeconds: 5 }];
    const pacing = replayPacing({ startedAt, endedAt, baseSeconds: 20, stretches });
    expect(pacing.durationSeconds).toBeCloseTo(24, 1);
    const played = (pacing.progressAt(1_980_000) - pacing.progressAt(1_800_000)) * pacing.durationSeconds;
    expect(played).toBeCloseTo(5, 1);
    expect(pacing.focusAt(1_890_000)).toBe(0);

    const capped = replayPacing({ startedAt, endedAt, baseSeconds: 20, stretches, maxSeconds: 22 });
    expect(capped.durationSeconds).toBe(22);
    const cappedPlayed = (capped.progressAt(1_980_000) - capped.progressAt(1_800_000)) * capped.durationSeconds;
    expect(cappedPlayed).toBeCloseTo(3, 1);
  });

  it("eases playback back up after a stretch instead of jumping to full speed", () => {
    const stretches = [{ startMs: 1_800_000, endMs: 1_980_000, playSeconds: 5, easeOutMs: 180_000 }];
    const pacing = replayPacing({ startedAt, endedAt, baseSeconds: 20, stretches });
    const rateAt = (timestampMs) => pacing.activityMsPerSecondAt(pacing.progressAt(timestampMs));
    const inside = rateAt(1_950_000), base = rateAt(3_000_000);
    const steps = [1_990_000, 2_040_000, 2_090_000, 2_140_000].map(rateAt);
    // Climbs steadily from the stretch's rate to the ordinary one.
    expect(steps[0]).toBeLessThan(base * 0.5);
    steps.forEach((rate, i) => i > 0 && expect(rate).toBeGreaterThan(steps[i - 1]));
    expect(steps.at(-1)).toBeGreaterThan(inside);
    expect(rateAt(2_200_000)).toBeCloseTo(base, -2);
  });

  it("adds a hold to a short stretch, for a sharp slow-down", () => {
    const pacing = replayPacing({ startedAt, endedAt, baseSeconds: 20, stretches: [{ startMs: 1_800_000, endMs: 1_836_000, holdSeconds: 1 }] });
    expect(pacing.durationSeconds).toBeCloseTo(21, 1);
    const played = (pacing.progressAt(1_836_000) - pacing.progressAt(1_800_000)) * pacing.durationSeconds;
    expect(played).toBeCloseTo(1.2, 1);
  });

  it("folds a stop into its fixed playback time", () => {
    // A 30-minute stop in a one-hour ride takes 1 s instead of 10 s of a 20 s replay.
    const stop = { startMs: 900_000, endMs: 2_700_000, holdSeconds: 1 };
    const pacing = replayPacing({ startedAt, endedAt, baseSeconds: 20, stops: [stop] });

    expect(pacing.durationSeconds).toBeCloseTo(11, 1);
    const stopSeconds = (pacing.progressAt(stop.endMs) - pacing.progressAt(stop.startMs)) * pacing.durationSeconds;
    expect(stopSeconds).toBeCloseTo(1, 1);
    expect(pacing.timestampAt(1)).toBe(endedAt);
    expect(pacing.baseActivityMsPerSecond).toBe(endedAt / 20);
  });

  it("never stretches a stop that is already shorter than its hold", () => {
    const pacing = replayPacing({ startedAt, endedAt, baseSeconds: 20, stops: [{ startMs: 0, endMs: 60_000, holdSeconds: 5 }] });
    expect(pacing.durationSeconds).toBeCloseTo(20, 1);
  });

  it("is monotonic, so the rider never moves backwards", () => {
    const pacing = replayPacing({ startedAt, endedAt, baseSeconds: 15, focus: [{ timestampMs: 600_000, holdSeconds: 1.5 }, { timestampMs: 620_000, holdSeconds: 1.5 }] });
    let previous = -Infinity;
    for (let u = 0; u <= 1; u += 0.001) {
      const timestamp = pacing.timestampAt(u);
      expect(timestamp).toBeGreaterThanOrEqual(previous);
      previous = timestamp;
    }
  });
});

const straightNorth = Array.from({ length: 61 }, (_, i) => ({ longitude: 8, latitude: 49 + i * 0.001, timestampMs: i * 60_000 }));

describe("followCamera", () => {
  it("centres on the rider and looks along the direction of travel", () => {
    const camera = followCamera(straightNorth, 30 * 60_000, { centerWindowMs: 60_000, headingWindowMs: 300_000, metresPerPlaySecond: 200 });

    expect(camera.center[0]).toBeCloseTo(8, 6);
    expect(camera.center[1]).toBeCloseTo(49.03, 4);
    expect(Math.abs(camera.bearing)).toBeLessThan(1);
  });

  it("keeps the heading to riding time, so a stop's jitter can't turn the camera", () => {
    // North for 30 min, then 10 min of jitter east and west at the same spot.
    const route = [
      ...straightNorth.slice(0, 31),
      ...Array.from({ length: 10 }, (_, i) => ({ longitude: 8 + (i % 2 ? 0.0003 : -0.0003), latitude: 49.03, timestampMs: (31 + i) * 60_000 }))
    ];
    const free = followCamera(route, 29 * 60_000, { centerWindowMs: 60_000, headingWindowMs: 600_000, metresPerPlaySecond: 200 });
    const clamped = followCamera(route, 29 * 60_000, { centerWindowMs: 60_000, headingWindowMs: 600_000, metresPerPlaySecond: 200, headingRange: [-Infinity, 30 * 60_000] });

    expect(Math.abs(free.bearing)).toBeGreaterThan(1);
    expect(Math.abs(clamped.bearing)).toBeLessThan(1);
  });

  it("zooms out when playback covers more ground per second", () => {
    const slow = followCamera(straightNorth, 30 * 60_000, { centerWindowMs: 60_000, headingWindowMs: 300_000, metresPerPlaySecond: 100 });
    const fast = followCamera(straightNorth, 30 * 60_000, { centerWindowMs: 60_000, headingWindowMs: 300_000, metresPerPlaySecond: 3_000 });

    expect(fast.zoom).toBeLessThan(slow.zoom);
    expect(fast.zoom).toBeGreaterThanOrEqual(10);
    expect(slow.zoom).toBeLessThanOrEqual(15.5);
  });
});

describe("mixCamera", () => {
  it("blends centre, zoom and pitch, and turns the short way round for bearing", () => {
    const camera = mixCamera(
      { center: [0, 0], zoom: 10, bearing: 350, pitch: 0 },
      { center: [2, 4], zoom: 14, bearing: 10, pitch: 50 },
      0.5
    );

    expect(camera.center).toEqual([1, 2]);
    expect(camera.zoom).toBe(12);
    expect(camera.pitch).toBe(25);
    expect(((camera.bearing % 360) + 360) % 360).toBeCloseTo(0, 6);
  });
});

describe("introOutroBlend", () => {
  it("starts on the overview, follows in the middle and returns to the overview at the end", () => {
    expect(introOutroBlend(0, 30)).toBe(0);
    expect(introOutroBlend(15, 30)).toBe(1);
    expect(introOutroBlend(30, 30)).toBe(0);
    expect(introOutroBlend(1, 30)).toBeGreaterThan(0);
    expect(introOutroBlend(1, 30)).toBeLessThan(1);
  });
});
