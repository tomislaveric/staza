import { describe, expect, it } from "vitest";
import type { FartlekCompletionDraft, ReplaySnapshot } from "../domain.js";
import { withPreviousFlowlineBests } from "./activityRepository.js";

const completion = (fartlekId: string): FartlekCompletionDraft => ({
  fartlekId,
  fartlekName: fartlekId,
  fartlekGeometry: { type: "LineString", coordinates: [[0, 0], [0.01, 0]] },
  completedAtTimestampMs: 1_000,
  elapsedTimeS: 240,
  averageSpeedMps: 8,
  traversalDirection: "a_to_b",
  fartlekLengthMSnapshot: 1_900,
  fartlekGeometryVersionSnapshot: 1
});

const snapshot = (completions: FartlekCompletionDraft[]) => ({
  version: 1,
  activity: { startedAt: 0, endedAt: 2_000 },
  activityResult: { fartlekCompletions: completions }
}) as unknown as ReplaySnapshot;

describe("withPreviousFlowlineBests", () => {
  it("adds the previous best to the Flowlines that have one and leaves first runs alone", () => {
    const result = withPreviousFlowlineBests(snapshot([completion("k20"), completion("k21")]), new Map([["k20", 252]]));
    expect(result.activityResult.fartlekCompletions[0].previousBestElapsedTimeS).toBe(252);
    expect("previousBestElapsedTimeS" in result.activityResult.fartlekCompletions[1]).toBe(false);
  });

  it("ignores unusable best times", () => {
    const result = withPreviousFlowlineBests(snapshot([completion("k20")]), new Map([["k20", 0]]));
    expect(result.activityResult.fartlekCompletions[0].previousBestElapsedTimeS).toBeUndefined();
  });
});
