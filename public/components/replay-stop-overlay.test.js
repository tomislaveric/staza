import { describe, expect, it } from "vitest";
import { activeStopBeat, stopTitle } from "./replay-stop-overlay.js";

const stops = [
  { startMs: 1_000, endMs: 2_000, kind: "short" },
  { startMs: 10_000, endMs: 50_000, kind: "break", durationMs: 40_000 }
];
// The stop folds into 2 playback seconds: 20 s of activity per second inside it.
const secondsFrom = (now) => (timestampMs) => (now - timestampMs) / 20_000;

describe("activeStopBeat", () => {
  it("fills like a clock through the stop's real duration", () => {
    expect(activeStopBeat(stops, 30_000, secondsFrom(30_000))).toMatchObject({ stop: stops[1], fill: 0.5, presence: 1 });
  });

  it("fades in just before and out just after the stop", () => {
    expect(activeStopBeat(stops, 6_000, secondsFrom(6_000)).presence).toBeGreaterThan(0);
    expect(activeStopBeat(stops, 50_000 + 20_000 * 0.7, secondsFrom(50_000 + 20_000 * 0.7)).presence).toBeLessThan(0.2);
    expect(activeStopBeat(stops, 80_000, secondsFrom(80_000))).toBeUndefined();
  });

  it("skips short stops", () => {
    expect(activeStopBeat(stops, 1_500, secondsFrom(1_500))).toBeUndefined();
  });
});

describe("stopTitle", () => {
  it("names breaks and shorter stops", () => {
    expect(stopTitle({ kind: "break" })).toBe("Break");
    expect(stopTitle({ kind: "pause" })).toBe("Stop");
  });
});
