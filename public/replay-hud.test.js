import { describe, expect, it } from "vitest";
import { hudDistanceLabel, routeDistanceAt, timelineMarks } from "./replay-hud.js";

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
