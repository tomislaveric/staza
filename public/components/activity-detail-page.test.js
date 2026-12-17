import { describe, expect, it } from "vitest";
import { ActivityDetailPage, nearMissInputs, replayInputs } from "./activity-detail-page.js";
import { activityDistanceLabel, activityDurationLabel } from "./activity-summary.js";

const replay = (nearMisses = []) => ({
  version: 1,
  activity: { source: "fit", route: [{}, {}] },
  activityResult: { collectibles: [], events: [], nearMisses }
});

describe("Activity detail data transformation", () => {
  it("uses only a complete versioned replay snapshot", () => {
    const snapshot = replay();
    expect(replayInputs({ replay: snapshot })).toBe(snapshot);
    expect(replayInputs({})).toBeUndefined();
    expect(replayInputs({ replay: { version: 2 } })).toBeUndefined();
    expect(replayInputs({ replay: { ...snapshot, activity: { source: "fit", route: [] } } })).toBeUndefined();
    const strava = { ...snapshot, activity: { source: "strava", route: [{}, {}] } };
    expect(replayInputs({ replay: strava })).toBe(strava);
    expect(replayInputs({ replay: { ...snapshot, activity: { source: "gpx", route: [{}, {}] } } })).toBeUndefined();
    const invalidNearMiss = replay([{
      collectibleId: "bad", name: "Bad", value: 1, minimumDistanceMeters: Number.POSITIVE_INFINITY
    }]);
    expect(replayInputs({ replay: invalidNearMiss })).toBe(invalidNearMiss);
    expect(nearMissInputs({ replay: invalidNearMiss })).toBeUndefined();
  });

  it("formats canonical summary values while making missing values explicit", () => {
    expect(activityDistanceLabel(6_680)).toBe("6.7 KM");
    expect(activityDistanceLabel(undefined)).toBe("DISTANCE UNAVAILABLE");
    expect(activityDurationLabel(9_180)).toBe("2h 33m");
    expect(activityDurationLabel(undefined)).toBe("DURATION UNAVAILABLE");
  });

  it("keeps the collected events and near misses available for the replay overlay snapshot", () => {
    const snapshot = replay([
      { collectibleId: "historic-target", name: "Historic Target", value: 100, minimumDistanceMeters: 42.4 }
    ]);
    expect(replayInputs({ replay: snapshot })).toBe(snapshot);
    expect(nearMissInputs({ replay: snapshot })).toBe(snapshot);
  });

  it("keeps the Replay and Video tabs in markup while hiding their tablist", () => {
    const page = ActivityDetailPage({
      id: "activity-1", distanceMeters: 1_000, durationSeconds: 600, xpEarned: 25, collectedCount: 1,
      replay: replay()
    }, { level: 1, currentLevelXp: 0, nextLevelXp: 100, progressToNextLevel: 0 }, "replay");
    expect(page).toContain('data-activity-tab="replay"');
    expect(page).toContain('data-activity-tab="video"');
    expect(page).toContain('class="activity-tabs" role="tablist" aria-label="Activity detail sections" hidden');
    expect(page).not.toContain('data-activity-tab="collected"');
    expect(page).not.toContain('data-activity-tab="near-misses"');
    expect(page).not.toContain("data-replay-panel");
    expect(page).toContain("data-ride-collection");
    expect(page).toContain('data-activity-xp="25"');
    expect(page).toContain("+25 XP");
    expect(page).not.toContain("activity-progress-card");
    expect(page).toContain('class="activity-detail-page has-replay-layout"');
  });

  it("shows quest results only as the chip in the result bar", () => {
    const outcome = {
      progression: {
        previousTotalXp: 0,
        levels: [{ level: 1, totalXpRequired: 0 }, { level: 2, totalXpRequired: 100 }],
        newLevel: 1,
        previousLevel: 1,
        levelsGained: 0,
        skillPointsEarned: 0,
        unspentSkillPoints: 0
      },
      xp: { total: 0, collectibles: 0, flowlines: 0, distance: 0, quests: 0 },
      collectibles: { newCount: 0, revisitCount: 0 },
      flowlines: { completedCount: 0 },
      unlockableNodes: [],
      quests: [{ result: "completed", title: "Warm up", difficulty: "easy", xp: 10 }]
    };
    const page = ActivityDetailPage({
      id: "activity-1", distanceMeters: 1_000, durationSeconds: 600, xpEarned: 0, collectedCount: 0,
      replay: { ...replay(), outcome }
    }, { level: 1, currentLevelXp: 0, nextLevelXp: 100, progressToNextLevel: 0 }, "replay");
    expect(page).not.toContain("data-activity-outcome");
    expect(page).not.toContain("Quest completed: ");
    expect(page).toContain("data-quest-completed");
    expect(page.indexOf("data-replay-map")).toBeLessThan(page.indexOf("data-ride-collection"));
  });

  it("shows the fixed sport as an icon before the title", () => {
    const page = ActivityDetailPage({
      id: "activity-1", type: "running", distanceMeters: 1_000, durationSeconds: 600, xpEarned: 25, collectedCount: 1, replay: replay()
    }, { level: 1, currentLevelXp: 0, nextLevelXp: 100, progressToNextLevel: 0 }, "replay");
    expect(page).not.toContain("data-activity-sport");
    expect(page).toContain("🏃");
    expect(page).toContain("RUN COMPLETE");
    expect(page).not.toContain('value="unknown"');
  });

  it("keeps the Video tab functional for a valid FIT-only activity", () => {
    const page = ActivityDetailPage({
      id: "activity-1", distanceMeters: 1_000, durationSeconds: 600, xpEarned: 25, collectedCount: 1
    }, { level: 1, currentLevelXp: 0, nextLevelXp: 100, progressToNextLevel: 0 }, "video");
    expect(page).toContain('data-activity-tab="video"');
    expect(page).toContain('aria-selected="true"');
    expect(page).toContain("NO VIDEO ATTACHED");
    expect(page).toContain("ATTACH VIDEO");
    expect(page).toContain('data-upload-dropzone');
    expect(page).toContain("activity-progress-card");
    expect(page).not.toContain("data-ride-collection");
    expect(page).toContain('name="video"');
  });

  it("uses only persisted video values in the completed Video tab", () => {
    const page = ActivityDetailPage({
      id: "activity-1", distanceMeters: 1_000, durationSeconds: 600, xpEarned: 25, collectedCount: 1,
      video: {
        state: "succeeded", previewUrl: "/preview", downloadUrl: "/download",
        render: { outputDurationSeconds: 24 }, events: [{
          sourceId: "historic-coin", videoSecond: 6, collectible: { name: "Historic Coin" }
        }]
      }
    }, { level: 1, currentLevelXp: 0, nextLevelXp: 100, progressToNextLevel: 0 }, "video");
    expect(page).toContain("Auto-Generated Highlights");
    expect(page).toContain("Historic Coin");
    expect(page).toContain("/download");
    expect(page).not.toContain("Castle Gate");
  });

  it("renders immediate analysis, selectable highlights, and no-highlight dismissal states", () => {
    const progress = { level: 1, currentLevelXp: 0, nextLevelXp: 100, progressToNextLevel: 0 };
    const base = { id: "activity-1", distanceMeters: 1_000, durationSeconds: 600, xpEarned: 25, collectedCount: 1 };
    const analysing = ActivityDetailPage({ ...base, video: { state: "uploading" } }, progress, "video");
    const selection = ActivityDetailPage({
      ...base,
      video: {
        state: "awaiting_selection",
        events: [{ sourceId: "coin-a", collectible: { name: "Coin A", type: "coin" }, value: 100 }]
      }
    }, progress, "video");
    const noHighlights = ActivityDetailPage({ ...base, video: { state: "no_highlights" } }, progress, "video");

    expect(analysing).toContain("Analysing Video");
    expect(analysing).toContain("Reading Video");
    expect(selection).toContain("1 Collectibles Found");
    expect(selection).toContain("Select All");
    expect(selection).toContain("GENERATE HIGHLIGHTS");
    expect(selection).toContain("disabled");
    expect(noHighlights).toContain("NO HIGHLIGHTS FOUND");
    expect(noHighlights).toContain("data-no-highlights-close");
  });

  it("lets an unavailable source video return to the initial upload state", () => {
    const page = ActivityDetailPage({
      id: "activity-1", distanceMeters: 1_000, durationSeconds: 600, xpEarned: 25, collectedCount: 1,
      video: { state: "sync_failed", error: "The FIT activity and video do not overlap in time." }
    }, { level: 1, currentLevelXp: 0, nextLevelXp: 100, progressToNextLevel: 0 }, "video");
    expect(page).toContain("NO HIGHLIGHTS FOUND");
    expect(page).toContain("TRY AGAIN");
    expect(page).toContain("data-video-retry");
    expect(page).not.toContain("The FIT activity and video do not overlap in time.");
  });

  it("does not offer the retired activity-to-quest authoring workflow", () => {
    const page = ActivityDetailPage({
      id: "activity-1", distanceMeters: 1_000, durationSeconds: 600, xpEarned: 25, collectedCount: 1,
      replay: replay()
    }, { level: 1, currentLevelXp: 0, nextLevelXp: 100, progressToNextLevel: 0 }, "replay");
    expect(page).not.toContain("data-create-quest");
    expect(page).not.toContain("data-quest-editor");
  });
});
