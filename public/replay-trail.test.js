import { describe, expect, it } from "vitest";
import { createTrail, indexAtOrBefore, smoothedRiderPosition } from "./replay-trail.js";

const route = Array.from({ length: 1_000 }, (_, i) => ({ longitude: i * 0.001, latitude: 48, timestampMs: i * 1_000 }));

describe("indexAtOrBefore", () => {
  it("finds the last point at or before the moment", () => {
    expect(indexAtOrBefore(route, -1)).toBe(-1);
    expect(indexAtOrBefore(route, 0)).toBe(0);
    expect(indexAtOrBefore(route, 4_500)).toBe(4);
    expect(indexAtOrBefore(route, 5_000)).toBe(5);
    expect(indexAtOrBefore(route, 9e9)).toBe(999);
  });
});

describe("smoothedRiderPosition", () => {
  it("stays on a straight, evenly ridden route and evens out a GPS jerk", () => {
    expect(smoothedRiderPosition(route, 10_500)[0]).toBeCloseTo(0.0105, 6);
    const jerky = route.map((point, i) => (i === 10 ? { ...point, latitude: 48.0005 } : point));
    expect(smoothedRiderPosition(jerky, 10_000)[1] - 48).toBeLessThan(0.0005 * 0.6);
  });

  it("stays within the route at its ends", () => {
    expect(smoothedRiderPosition(route, 0)[0]).toBeGreaterThanOrEqual(0);
    expect(smoothedRiderPosition(route, 999_000)[0]).toBeCloseTo(0.999, 3);
  });
});

describe("createTrail", () => {
  it("sends the long body only now and then, and a short tail up to the rider every frame", () => {
    const trail = createTrail(route, { chunkPoints: 100 });
    const first = trail.update(50_500, [0.0505, 48]);
    expect(first.body).toHaveLength(51);
    expect(first.tail).toEqual([[0.05, 48], [0.0505, 48]]);

    const next = trail.update(120_500, [0.1205, 48]);
    expect(next.body).toBeUndefined();
    expect(next.tail[0]).toEqual([0.05, 48]);
    expect(next.tail.at(-1)).toEqual([0.1205, 48]);

    // Body and tail always meet, so the trail has no gap.
    const later = trail.update(200_500, [0.2005, 48]);
    expect(later.body.at(-1)).toEqual(later.tail[0]);
  });

  it("rebuilds after a jump backwards and is empty before the start", () => {
    const trail = createTrail(route);
    trail.update(500_000, [0.5, 48]);
    expect(trail.update(20_000, [0.02, 48]).body).toHaveLength(21);
    expect(trail.update(-5, undefined)).toEqual({ body: [], tail: [] });
  });
});
