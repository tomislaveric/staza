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
