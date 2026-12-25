import { describe, expect, it } from "vitest";
import type { ActivityType, TrackPoint } from "./domain.js";
import { findHighlights, type HighlightHistory, type HighlightInput } from "./highlights.js";

const start = Date.parse("2026-01-02T08:00:00Z");
const some: HighlightHistory = { activityCount: 5, groupMeters: 0, longestMeters: 0, visitedCategories: new Set() };

/** Legs to the north, a point every second. */
const track = (legs: { meters?: number; speed?: number; rest?: number; climb?: number }[], height?: number): TrackPoint[] => {
  const route: TrackPoint[] = [];
  let meters = 0, seconds = 0, elevation = height ?? 0;
  const add = () => route.push({
    latitude: 49 + meters / 111_194.93, longitude: 8.4, timestampMs: start + seconds * 1_000, ...(height === undefined ? {} : { elevationM: elevation })
  });
  add();
  for (const { meters: length = 0, speed = 8, rest = 0, climb = 0 } of legs) {
    const steps = rest || Math.round(length / speed);
    for (let step = 0; step < steps; step += 1) {
      seconds += 1;
      meters += rest ? 0 : length / steps;
      elevation += climb / steps;
      add();
    }
  }
  return route;
};
const find = (route: TrackPoint[], history: Partial<HighlightHistory> = {}, type: ActivityType = "cycling", rest: Partial<HighlightInput> = {}) =>
  findHighlights({ type, route, finds: [], ...rest }, { ...some, ...history });
const kinds = (result: ReturnType<typeof find>) => result.items.map((item) => item.kind);
const minute = (ms: number | undefined) => ((ms ?? Number.NaN) - start) / 60_000;

describe("personal highlights", () => {
  it("celebrates a round total where it is reached", () => {
    const result = find(track([{ meters: 10_000, speed: 3 }]), { groupMeters: 95_000 }, "running");
    expect(result.items[0]).toMatchObject({ kind: "milestone_distance", value: 100_000, group: "foot" });
    // Five kilometres at 3 m/s.
    expect(minute(result.items[0]!.fromMs)).toBeCloseTo(5_000 / 3 / 60, 0);
  });

  it("celebrates only the largest of several totals, and none twice", () => {
    const long = track([{ meters: 60_000 }]);
    expect(find(long, { groupMeters: 95_000 }).items[0]).toMatchObject({ kind: "milestone_distance", value: 100_000 });
    expect(find(track([{ meters: 60_000, speed: 3 }]), {}, "hiking").items[0]).toMatchObject({ value: 50_000 });
    expect(kinds(find(long, { groupMeters: 100_000 }))).not.toContain("milestone_distance");
    expect(find(long, { groupMeters: 9_950_000 }).items[0]).toMatchObject({ value: 10_000_000 });
  });

  it("names the first activity, first places and round counts", () => {
    const route = track([{ meters: 8_000 }]);
    const finds = [
      { category: "castle" as const, timestampMs: start + 60_000, repeat: false }, { category: "mountain_pass" as const, timestampMs: start + 90_000, repeat: false }
    ];
    const first = find(route, { activityCount: 0 }, "cycling", { finds });
    expect(first.items[0]).toEqual({ kind: "first_activity", value: 1, group: "bike" });
    expect(first.items[1]).toEqual({ kind: "first_place", value: 1, category: "mountain_pass", fromMs: start + 90_000 });
    expect(first.items.filter((item) => item.kind === "first_place")).toHaveLength(1);
    expect(kinds(find(route, { visitedCategories: new Set(["mountain_pass", "castle"]) }, "cycling", { finds }))).not.toContain("first_place");
    expect(find(route, { activityCount: 49 }).items[0]).toEqual({ kind: "milestone_count", value: 50 });
    expect(kinds(find(route, { activityCount: 50 }))).not.toContain("milestone_count");
  });

  it("celebrates a longest activity where the old record is passed", () => {
    const route = track([{ meters: 12_000 }]);
    const item = find(route, { longestMeters: 9_000 }).items[0]!;
    expect(item).toMatchObject({ kind: "record_distance", group: "bike" });
    expect(item.value).toBeCloseTo(12_000, -1);
    expect(minute(item.fromMs)).toBeCloseTo(9_000 / 8 / 60, 1);
    expect(kinds(find(route, { longestMeters: 12_000 }))).not.toContain("record_distance");
    expect(kinds(find(route))).not.toContain("record_distance");
  });

  it("finds the fastest kilometre and says when it is a record", () => {
    const route = track([{ meters: 4_000, speed: 6 }, { meters: 1_200, speed: 12 }, { meters: 4_000, speed: 6 }]);
    const own = find(route).items.find((item) => item.kind === "fastest_km")!;
    expect(own.value).toBeCloseTo(1_000 / 12, 0);
    expect(minute(own.fromMs)).toBeGreaterThan(4_000 / 6 / 60 - 0.1);
    expect(find(route, { fastestKmS: 90 }).items[0]!.kind).toBe("record_fastest_km");
    expect(kinds(find(route, { fastestKmS: 90 }))).not.toContain("fastest_km");
    expect(kinds(find(route, { fastestKmS: 80 }))).toContain("fastest_km");
  });

  it("is not fooled by jumps and holes in the recording", () => {
    const route = track([{ meters: 8_000, speed: 5 }]);
    const jumping = route.map((point, index) => (index % 200 === 100 ? { ...point, longitude: 8.42 } : point));
    expect(find(jumping).facts.fastestKmS).toBeCloseTo(200, 0);
    // Two kilometres by train in 80 seconds.
    const hole = track([{ meters: 4_000, speed: 5 }, { meters: 2_000, speed: 25 }, { meters: 4_000, speed: 5 }])
      .filter((point) => point.timestampMs <= start + 800_000 || point.timestampMs >= start + 880_000);
    expect(find(hole).facts.fastestKmS).toBeCloseTo(200, 0);
  });

  it("measures the longest stretch without a stop", () => {
    const route = track([{ meters: 6_000 }, { rest: 60 }, { meters: 9_000 }, { rest: 40 }, { meters: 5_500 }]);
    // While resting, the receiver wanders a few metres.
    const wandering = route.map((point, index) => ({ ...point, longitude: point.longitude + (index % 7) * 0.000004 }));
    const item = find(wandering).items.find(({ kind }) => kind === "nonstop")!;
    expect(item.value / 1_000).toBeCloseTo(9, 0);
    expect(minute(item.fromMs)).toBeCloseTo((6_000 / 8 + 60) / 60, 0);
    expect(minute(item.toMs)).toBeCloseTo((15_000 / 8 + 60) / 60, 0);
  });

  it("finds the longest climb through a short dip, and the best descent", () => {
    const route = track([
      { meters: 2_000 }, { meters: 3_000, speed: 4, climb: 150 }, { meters: 200, climb: -8 }, { meters: 3_000, speed: 4, climb: 170 }, { meters: 5_000, speed: 12, climb: -260 }
    ], 200);
    const { items, facts } = find(route);
    expect(items[0]!.kind).toBe("climb");
    expect(items[0]!.value).toBeGreaterThan(295);
    expect(items[0]!.value).toBeLessThan(320);
    // The flat road before it is left out; the exact start of a climb is a matter of taste.
    expect(minute(items[0]!.fromMs)).toBeGreaterThan(2_000 / 8 / 60 - 0.2);
    expect(minute(items[0]!.fromMs)).toBeLessThan(2_000 / 8 / 60 + 1);
    expect(items.find((item) => item.kind === "descent")!.value).toBeGreaterThan(245);
    expect(facts.highestM).toBeGreaterThan(500);
    expect(find(route, { highestM: 400 }).items[0]!.kind).toBe("record_elevation");
    expect(kinds(find(route, { highestM: 490 }))).not.toContain("record_elevation");
  });

  it("works without height, and one wrong height is no mountain", () => {
    expect(kinds(find(track([{ meters: 8_000 }])))).toEqual(["fastest_km", "nonstop"]);
    const spike = track([{ meters: 8_000 }], 100).map((point, index) => (index === 500 ? { ...point, elevationM: 900 } : point));
    expect(kinds(find(spike))).not.toContain("climb");
  });

  it("gives a short walk a highlight and an empty track none", () => {
    expect(find(track([{ meters: 1_300, speed: 1.4 }]), {}, "walking").items[0]!.kind).toBe("fastest_km");
    expect(find([]).items).toEqual([]);
    expect(find(track([{ meters: 100 }]), {}, "unknown").items).toEqual([]);
  });

  it("keeps at most four and always gives the same answer", () => {
    const route = track([{ meters: 6_000, speed: 4, climb: 300 }, { meters: 6_000, speed: 12, climb: -300 }], 100);
    const history = { activityCount: 9, groupMeters: 95_000, longestMeters: 8_000, highestM: 150, fastestKmS: 200 };
    const result = find(route, history);
    expect(kinds(result)).toEqual(["milestone_distance", "milestone_count", "record_distance", "record_elevation"]);
    expect(find([...route].reverse(), history)).toEqual(result);
  });
});
