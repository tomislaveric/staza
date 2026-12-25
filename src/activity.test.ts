import { describe, expect, it } from "vitest";
import { deriveActivity, deriveActivityResult } from "./activity.js";

const route = [
  { latitude: 0, longitude: 0, timestampMs: 1_000 },
  { latitude: 0, longitude: 0.001, timestampMs: 61_000 },
  { latitude: 0, longitude: 0.002, timestampMs: 121_000 }
];
const metersToDegrees = (meters: number) => meters / 6_371_000 * 180 / Math.PI;

describe("activity derivation", () => {
  it("derives route measurements and visited places in the order of the route", () => {
    const activity = deriveActivity("ride", route);
    const result = deriveActivityResult(activity, [
      { id: "later", name: "Later", type: "landmark", latitude: 0, longitude: 0.00195, radiusMeters: 10 },
      { id: "first", name: "First", type: "mountain_pass", latitude: 0, longitude: 0.00095, radiusMeters: 10 }
    ]);

    expect(activity).toMatchObject({ id: "ride", source: "fit", type: "unknown", startedAt: 1_000, endedAt: 121_000, duration: 120 });
    expect(activity.distance).toBeGreaterThan(200);
    expect(result.events.map((event) => [event.sourceId, event.collectible.name])).toEqual([["first", "First"], ["later", "Later"]]);
    expect(result.collectibles.map((place) => place.id)).toEqual(["first", "later"]);
  });

  it("retains an explicitly supplied activity type without changing derivation", () => {
    expect(deriveActivity("run", route, "running")).toMatchObject({
      id: "run",
      type: "running",
      distance: expect.any(Number),
      duration: 120
    });
  });

  it("completes an activity without places", () => {
    expect(deriveActivityResult(deriveActivity("ride", route), [])).toEqual({ events: [], collectibles: [] });
  });

  it("counts a place as visited only inside its radius, not when it is merely near", () => {
    const passing = [-0.001, 0, 0.001].map((longitude, index) => ({
      latitude: metersToDegrees(97), longitude, timestampMs: 1_000 * (index + 1)
    }));
    const result = deriveActivityResult(deriveActivity("radius-check", passing), [
      { id: "within-100m", name: "Inside", type: "landmark", latitude: 0, longitude: 0, radiusMeters: 100 },
      { id: "at-150m", name: "Near", type: "landmark", latitude: metersToDegrees(247), longitude: 0, radiusMeters: 100 }
    ]);
    expect(result.events.map((event) => event.sourceId)).toEqual(["within-100m"]);
    expect(result.collectibles.map((place) => place.id)).toEqual(["within-100m"]);
  });
});
