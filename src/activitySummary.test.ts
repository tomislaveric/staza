import { describe, expect, it } from "vitest";
import { summarizeActivities } from "./activitySummary.js";
import type { ActivityHistoryItem } from "./domain.js";

const activity = (overrides: Partial<ActivityHistoryItem>): ActivityHistoryItem => ({
  id: "a", type: "cycling", title: "Ride", startedAt: "2026-01-01T00:00:00.000Z", collectedCount: 0, lightStyle: "sodium",
  isNoticed: false, isOpened: false, ...overrides
});

describe("activity summary", () => {
  it("totals history and treats missing distance as zero", () => {
    expect(summarizeActivities([
      activity({ distanceMeters: 5_400, collectedCount: 2 }),
      activity({ collectedCount: 1 })
    ])).toEqual({ count: 2, distanceMeters: 5_400, collected: 3 });
    expect(summarizeActivities([])).toEqual({ count: 0, distanceMeters: 0, collected: 0 });
  });
});
