import { describe, expect, it } from "vitest";
import { hudDistanceLabel, replayButtonState, routeDistanceAt, timelineMarks } from "./replay-hud.js";

// 0.0009° latitude ≈ 100 m per minute.
const route = Array.from({ length: 11 }, (_, i) => ({ latitude: 48 + i * 0.0009, longitude: 8, timestampMs: i * 60_000 }));

describe("routeDistanceAt", () => {
  it("interpolates the distance ridden and ends on the stated distance", () => {
    const distanceAt = routeDistanceAt(route, 1_000);
    expect(distanceAt(-1)).toBe(0);
    expect(distanceAt(5 * 60_000)).toBeCloseTo(500, 0);
    expect(distanceAt(5.5 * 60_000)).toBeCloseTo(550, 0);
    expect(distanceAt(99 * 60_000)).toBeCloseTo(1_000, 6);
  });
});

describe("timelineMarks", () => {
  it("places collectibles, revisits, Flowlines and breaks by activity time and skips short stops", () => {
    const marks = timelineMarks({
      activity: { startedAt: 0, endedAt: 1_000 },
      activityResult: {
        events: [
          { sourceId: "a", activityTimestamp: 250, collectible: { name: "Col" } },
          { sourceId: "b", activityTimestamp: 500, repeat: true }
        ],
        fartlekCompletions: [{ fartlekName: "K 20", completedAtTimestampMs: 750, elapsedTimeS: 0.1 }]
      }
    }, [{ kind: "break", startMs: 100 }, { kind: "short", startMs: 200 }, { kind: "pause", startMs: 900 }]);

    expect(marks.map(({ kind, at, label }) => ({ kind, at, label }))).toEqual([
      { kind: "break", at: 0.1, label: "Break" },
      { kind: "stop", at: 0.9, label: "Stop" },
      { kind: "flowline", at: 0.65, label: "K 20" },
      { kind: "collectible", at: 0.25, label: "Col" },
      { kind: "revisit", at: 0.5, label: "b" }
    ]);
    // A Flowline spans from its start to its finish.
    expect(marks.find((mark) => mark.kind === "flowline")).toMatchObject({ at: 0.65, endAt: 0.75 });
  });
});

describe("hudDistanceLabel", () => {
  it("uses one decimal below 100 km", () => {
    expect(hudDistanceLabel(64_230)).toBe("64.2 km");
    expect(hudDistanceLabel(107_400)).toBe("107 km");
  });
});

describe("replayButtonState", () => {
  const base = { ready: true, playing: true, ended: false, speed: 1, followSuspended: false };
  it("offers play before the replay runs", () => {
    expect(replayButtonState({ ...base, ready: false, playing: false })).toEqual({ kind: "play", label: "Play replay" });
    expect(replayButtonState({ ...base, playing: false, followSuspended: true })).toEqual({ kind: "play", label: "Play replay" });
  });
  it("shows the next speed, then skip to the end", () => {
    expect(replayButtonState(base)).toEqual({ kind: "speed", nextSpeed: 2, label: "Play at 2× speed" });
    expect(replayButtonState({ ...base, speed: 2 })).toEqual({ kind: "speed", nextSpeed: 4, label: "Play at 4× speed" });
    expect(replayButtonState({ ...base, speed: 4 })).toEqual({ kind: "skip", label: "Skip to end" });
  });
  it("offers restart at the end, even after the map was moved", () => {
    expect(replayButtonState({ ...base, playing: false, ended: true, followSuspended: true })).toEqual({ kind: "restart", label: "Replay again" });
  });
  it("offers to center again while playing with the map moved by hand", () => {
    expect(replayButtonState({ ...base, speed: 4, followSuspended: true })).toEqual({ kind: "center", label: "Center on rider" });
  });
});
