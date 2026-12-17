import { describe, expect, it } from "vitest";
import {
  RUN_APPROACH_SECONDS,
  RUN_RESULT_SECONDS,
  actionBlend,
  activeFlowlineRun,
  bearingAlongLine,
  createRunStats,
  elevationGain,
  flowlineRuns,
  formatGap,
  lineUpTo,
  pointAlongLine,
  runEaseOutMs,
  runPlaySeconds,
  runStartWindow,
  runPresence,
  runVerdict
} from "./replay-flowline.js";
import { routeDistanceAt } from "./replay-hud.js";

// Due north at 0.0009° latitude (~100 m) per minute, climbing 10 m per minute.
const route = Array.from({ length: 11 }, (_, i) => ({
  latitude: 48 + i * 0.0009, longitude: 8, timestampMs: i * 60_000, elevationM: 300 + i * 10
}));
const geometry = { type: "LineString", coordinates: [[8, 48.0009], [8, 48.0045]] };
const completion = (overrides = {}) => ({
  fartlekId: "k20",
  fartlekName: "K 20",
  fartlekGeometry: geometry,
  completedAtTimestampMs: 5 * 60_000,
  elapsedTimeS: 240,
  averageSpeedMps: 400 / 240,
  traversalDirection: "a_to_b",
  fartlekLengthMSnapshot: 400,
  ...overrides
});

describe("flowlineRuns", () => {
  it("turns completions into runs with their window in ride time", () => {
    const [run] = flowlineRuns({ fartlekCompletions: [completion({ previousBestElapsedTimeS: 250, hiddenFound: true })] });
    expect(run).toMatchObject({
      id: "k20:0", name: "K 20", startMs: 60_000, endMs: 300_000, lengthMeters: 400,
      previousBestS: 250, hiddenFound: true, playSeconds: 4
    });
  });

  it("orients the geometry the way it was ridden and skips completions without a time", () => {
    const runs = flowlineRuns({ fartlekCompletions: [
      completion({ traversalDirection: "b_to_a" }),
      completion({ fartlekId: "bad", elapsedTimeS: 0 })
    ] });
    expect(runs).toHaveLength(1);
    expect(runs[0].coordinates[0]).toEqual([8, 48.0045]);
  });

  it("slows down over the first stretch of the run", () => {
    const [run] = flowlineRuns({ fartlekCompletions: [completion()] });
    expect(runStartWindow(run)).toEqual({ startMs: 58_000, endMs: 79_200 });
    const [short] = flowlineRuns({ fartlekCompletions: [completion({ elapsedTimeS: 60 })] });
    expect(runStartWindow(short).endMs - short.startMs).toBe(10_000);
  });

  it("eases back to normal speed over 1.5 to 4 minutes of riding after the finish", () => {
    expect(runEaseOutMs({ elapsedS: 60 })).toBe(90_000);
    expect(runEaseOutMs({ elapsedS: 150 })).toBe(150_000);
    expect(runEaseOutMs({ elapsedS: 900 })).toBe(240_000);
  });

  it("plays longer Flowlines for longer, within 4 to 8 seconds", () => {
    expect(runPlaySeconds(500)).toBe(4);
    expect(runPlaySeconds(3_000)).toBeCloseTo(6.5);
    expect(runPlaySeconds(20_000)).toBe(8);
  });
});

describe("activeFlowlineRun", () => {
  const runs = flowlineRuns({ fartlekCompletions: [completion()] });
  // 1 wall second per 10 s of ride time.
  const at = (timestampMs) => activeFlowlineRun(runs, timestampMs, (moment) => (timestampMs - moment) / 10_000);

  it("goes approach → run → result and is gone outside its window", () => {
    expect(at(60_000 - (RUN_APPROACH_SECONDS + 0.1) * 10_000)).toBeUndefined();
    expect(at(55_000)?.phase).toBe("approach");
    expect(at(120_000)?.phase).toBe("run");
    expect(at(310_000)?.phase).toBe("result");
    expect(at(300_000 + (RUN_RESULT_SECONDS + 0.1) * 10_000)).toBeUndefined();
  });

  it("eases the camera into action mode around the start and keeps it still with reduced motion", () => {
    expect(actionBlend(at(50_000))).toBe(0);
    expect(actionBlend(at(120_000))).toBe(1);
    expect(actionBlend(at(120_000), { reduceMotion: true })).toBe(0);
    expect(runPresence(at(120_000))).toBe(1);
    expect(actionBlend(undefined)).toBe(0);
  });
});

describe("createRunStats", () => {
  const [run] = flowlineRuns({ fartlekCompletions: [completion({ previousBestElapsedTimeS: 200 })] });
  const stats = createRunStats(route, run, routeDistanceAt(route, 1_000));

  it("reports distance along the segment, speed and elapsed time", () => {
    const middle = stats.statsAt(180_000);
    expect(middle.elapsedS).toBe(120);
    expect(middle.distanceMeters).toBeCloseTo(200, 0);
    expect(middle.fraction).toBeCloseTo(0.5, 2);
    expect(middle.speedMps).toBeCloseTo(100 / 60, 1);
  });

  it("reports elevation and the climb so far", () => {
    expect(stats.statsAt(180_000).elevationM).toBeCloseTo(330, 5);
    expect(stats.statsAt(180_000).gainM).toBeCloseTo(20, 5);
    expect(stats.profile.at(-1)).toMatchObject({ fraction: 1, gainM: 40 });
  });

  it("compares with the previous best on a linear pace and moves the ghost", () => {
    const middle = stats.statsAt(180_000);
    expect(middle.gapS).toBeCloseTo(120 - 200 * 0.5, 0);
    expect(middle.ghostFraction).toBeCloseTo(0.6);
    const done = stats.statsAt(400_000);
    expect(done).toMatchObject({ finished: true, elapsedS: 240, distanceMeters: 400, gapS: 40, ghostFraction: 1 });
  });

  it("leaves elevation and the gap out when the track or the history has none", () => {
    const flat = route.map(({ elevationM, ...point }) => point);
    const [first] = flowlineRuns({ fartlekCompletions: [completion()] });
    const plain = createRunStats(flat, first, routeDistanceAt(flat, 1_000));
    expect(plain.profile).toBeUndefined();
    expect(plain.statsAt(180_000)).toMatchObject({ elevationM: undefined, gainM: undefined, gapS: undefined, ghostFraction: undefined });
  });
});

describe("elevationGain", () => {
  it("ignores GPS wobble below the threshold", () => {
    expect(elevationGain([100, 102, 101, 103, 100, 110, 108, 115]).at(-1)).toBe(17);
  });
});

describe("line helpers", () => {
  const line = [[8, 48], [8, 48.001], [8.001, 48.001]];

  it("finds points and partial lines by share of length", () => {
    expect(pointAlongLine(line, 0)).toEqual([8, 48]);
    expect(pointAlongLine(line, 1)).toEqual([8.001, 48.001]);
    const half = lineUpTo(line, 0.25);
    expect(half).toHaveLength(2);
    expect(half[1][1]).toBeGreaterThan(48);
    expect(lineUpTo(line, 0)).toEqual([]);
  });

  it("gives the heading of the segment ahead", () => {
    expect(bearingAlongLine(line, 0, 50)).toBeCloseTo(0, 0);
    expect(bearingAlongLine(line, 1, 50)).toBeCloseTo(90, 0);
  });
});

describe("result wording", () => {
  it("formats gaps and the verdict", () => {
    expect(formatGap(-8.2)).toBe("−0:08");
    expect(formatGap(65)).toBe("+1:05");
    expect(formatGap(0.2)).toBe("±0:00");
    expect(runVerdict({ elapsedS: 240 })).toEqual({ kind: "first", label: "First run" });
    expect(runVerdict({ elapsedS: 240, previousBestS: 248 })).toEqual({ kind: "best", label: "New best −0:08" });
    expect(runVerdict({ elapsedS: 240, previousBestS: 235 })).toEqual({ kind: "slower", label: "+0:05 vs best" });
  });
});
