import { describe, expect, it, vi } from "vitest";
import {
  flowlineStateAt,
  mountReplayTab,
  ReplayResultBar,
  replayRewardItems,
  replayRewardStateAt,
  replayRewardWindowMs,
  resultFactsLine,
  RideCollectionSection,
  rideCollectibleRows,
  rowStateAt
} from "./replay-tab.js";

const flowline = (index, extra = {}) => ({
  fartlekId: `fartlek-${index}`,
  fartlekName: `Flowline ${index}`,
  completedAtTimestampMs: 2_000 + index,
  fartlekLengthMSnapshot: 3_000,
  elapsedTimeS: 600,
  averageSpeedMps: 5,
  ...extra
});

const pass = {
  id: "col-pigeonnier",
  name: "Col du Pigeonnier",
  primaryCategory: "mountain_pass",
  elevationMeters: 432.4,
  latitude: 49.05,
  longitude: 7.9,
  wikidataDescriptions: { en: "mountain pass in the Vosges" }
};

const replayWith = ({ events = [], collectibles = [], fartlekCompletions = [] } = {}) => ({
  activity: { route: [], startedAt: 0, endedAt: 10_000 },
  activityResult: { collectibles, events, nearMisses: [], fartlekCompletions }
});

describe("RideCollectionSection", () => {
  it("shows one muted line and no header when the ride has neither collectibles nor Flowlines", () => {
    const markup = RideCollectionSection(replayWith());
    expect(markup).toContain("No collectibles or Flowlines on this ride.");
    expect(markup).not.toContain("On this ride</h2>");
  });

  it("lists collectibles first with category, elevation, description and XP", () => {
    const markup = RideCollectionSection(replayWith({
      collectibles: [pass],
      events: [{ sourceId: "col-pigeonnier", activityTimestamp: 4_000, value: 100 }],
      fartlekCompletions: [flowline(1)]
    }));
    expect(markup).toContain("On this ride");
    expect(markup).toContain("Col du Pigeonnier");
    expect(markup).toContain("<span>Mountain pass</span> \u00b7 432 m");
    expect(markup).toContain("mountain pass in the Vosges");
    expect(markup).toContain("+100 XP");
    expect(markup).toContain("/assets/collectible-mountain-pass.svg");
    expect(markup).toContain('data-reach-ms="4000"');
    expect(markup).not.toContain("Unvisited");
    expect(markup.indexOf("Col du Pigeonnier")).toBeLessThan(markup.indexOf("Flowline 1"));
  });

  it("shows revisits muted, without XP", () => {
    const markup = RideCollectionSection(replayWith({
      collectibles: [pass],
      events: [{ sourceId: "col-pigeonnier", activityTimestamp: 4_000, value: 0, repeat: true }]
    }));
    expect(markup).toContain("Revisited");
    expect(markup).toContain("is-revisit");
    expect(markup).toContain("/assets/collectible-mountain-pass-muted.svg");
    expect(markup).not.toContain("XP</strong>");
  });

  it("shows the first three Flowlines compactly and the rest behind Show all", () => {
    const markup = RideCollectionSection(replayWith({
      fartlekCompletions: [1, 2, 3, 4, 5].map((index) => flowline(index, index === 2 ? { hiddenFound: true } : {}))
    }));
    expect(markup).toContain("3.0 km \u00b7 10:00 \u00b7 18.0 km/h");
    expect(markup.match(/data-flowline-extra hidden/g)).toHaveLength(2);
    expect(markup).toContain("Show all 5");
    expect(markup).toContain("data-flowline-hidden-found");
    expect(markup).toContain('class="fartlek-swatch is-unvisited"');
  });

  it("needs no Show all for three Flowlines or fewer", () => {
    const markup = RideCollectionSection(replayWith({ fartlekCompletions: [flowline(1), flowline(2), flowline(3)] }));
    expect(markup).not.toContain("data-flowlines-more");
    expect(markup).not.toContain("data-flowline-extra");
  });
});

describe("rideCollectibleRows / rowStateAt", () => {
  it("joins events to their collectibles in collection order", () => {
    const rows = rideCollectibleRows(replayWith({
      collectibles: [pass],
      events: [{ sourceId: "col-pigeonnier", activityTimestamp: 4_000, value: 100 }]
    }).activityResult);
    expect(rows).toEqual([expect.objectContaining({
      name: "Col du Pigeonnier",
      categoryLabel: "Mountain pass",
      reachMs: 4_000,
      xp: 100,
      repeat: false
    })]);
    expect(rowStateAt(rows[0], 3_999)).toBe("ahead");
    expect(rowStateAt(rows[0], 4_000)).toBe("collected");
  });

  it("keeps each flowline swatch grey until its completion timestamp, then marks it completed", () => {
    const completion = { completedAtTimestampMs: 2_000 };
    expect(flowlineStateAt(completion, 1_999)).toBe("unvisited");
    expect(flowlineStateAt(completion, 2_000)).toBe("completed");
    expect(flowlineStateAt({}, 0)).toBe("completed");
  });
});

describe("ReplayResultBar", () => {
  const outcome = {
    progression: {
      previousTotalXp: 0,
      levels: [
        { level: 1, totalXpRequired: 0, skillPointsAwarded: 0 },
        { level: 2, totalXpRequired: 100, skillPointsAwarded: 1 },
        { level: 3, totalXpRequired: 300, skillPointsAwarded: 1 }
      ],
      newLevel: 2,
      previousLevel: 1,
      levelsGained: 1,
      skillPointsEarned: 1,
      unspentSkillPoints: 1
    },
    xp: { total: 1_075, collectibles: 200, flowlines: 0, distance: 0, quests: 0 },
    collectibles: { newCount: 2, revisitCount: 0 },
    flowlines: { completedCount: 11 },
    unlockableNodes: [],
    quests: []
  };

  it("shows XP, level change, Skill Point chip, one facts line and the actions", () => {
    const markup = ReplayResultBar({ distanceMeters: 137_200, replay: { outcome } }, undefined, { hasCollection: true });
    expect(markup).toContain('data-activity-xp="1075"');
    expect(markup).toContain("+1,075 XP");
    expect(markup).toContain('Level 1 \u2192 <b class="level-up-to">');
    expect(markup).toContain("+1 Skill Point");
    expect(markup).toContain("data-outcome-open-atlas");
    expect(markup).toContain("2 collectibles \u00b7 11 Flowlines \u00b7 137 km");
    expect(markup).toContain("data-replay-see-collection");
    expect(markup).toContain("data-replay-end-close");
    expect(markup).not.toContain("XP EARNED");
  });

  it("leaves out the collection link when there is nothing to list, and falls back to current progress", () => {
    const markup = ReplayResultBar({ xpEarned: 25, collectedCount: 0, replay: {} }, { level: 3, progressToNextLevel: 0.5 });
    expect(markup).toContain("+25 XP");
    expect(markup).toContain("Level 3");
    expect(markup).not.toContain("data-replay-see-collection");
    expect(markup).not.toContain("data-skill-point-earned");
  });

  it("builds the facts line from what the ride has", () => {
    expect(resultFactsLine({ collected: 1, revisits: 2, flowlines: 1, distanceMeters: 8_400 })).toBe("1 collectible \u00b7 2 revisited \u00b7 1 Flowline \u00b7 8.4 km");
    expect(resultFactsLine({})).toBe("");
  });
});

describe("replayRewardItems / replayRewardStateAt", () => {
  const replay = {
    activityResult: {
      totalPoints: 110,
      events: [
        { sourceId: "peak", activityTimestamp: 3_000, value: 40, collectible: { name: "Peak", type: "landmark" } },
        { sourceId: "coin", activityTimestamp: 1_000, value: 20, collectible: { name: "Park Coin", type: "coin" } }
      ],
      fartlekCompletions: [{
        fartlekId: "flowline-1",
        fartlekName: "Harbour Straight",
        completedAtTimestampMs: 2_000
      }]
    }
  };

  it("orders collectible and Flowline rewards chronologically using persisted XP for Flowlines", () => {
    const items = replayRewardItems(replay, 110);

    expect(items.map(({ kind, name, xpGain }) => ({ kind, name, xpGain }))).toEqual([
      { kind: "collectible", name: "Park Coin", xpGain: 20 },
      { kind: "flowline", name: "Harbour Straight", xpGain: 50 },
      { kind: "collectible", name: "Peak", xpGain: 40 }
    ]);
  });

  it("derives one temporary reward and cumulative XP from any replay timestamp", () => {
    const items = replayRewardItems(replay, 110);

    expect(replayRewardStateAt(items, 999)).toMatchObject({ reward: undefined, cumulativeXp: 0 });
    expect(replayRewardStateAt(items, 1_000)).toMatchObject({ reward: { name: "Park Coin" }, cumulativeXp: 20 });
    expect(replayRewardStateAt(items, 1_999).reward?.name).toBe("Park Coin");
    expect(replayRewardStateAt(items, 2_000)).toMatchObject({ reward: { name: "Harbour Straight" }, cumulativeXp: 70 });
    expect(replayRewardStateAt(items, 2_999).reward?.name).toBe("Harbour Straight");
    expect(replayRewardStateAt(items, 3_000)).toMatchObject({ reward: { name: "Peak" }, cumulativeXp: 110 });
    expect(replayRewardStateAt(items, 4_500)).toMatchObject({ reward: undefined, cumulativeXp: 110 });
    expect(replayRewardStateAt(items, 1_000)).toMatchObject({ reward: { name: "Park Coin" }, cumulativeXp: 20 });
  });

  it("adds distance milestone rewards at their crossing times without changing collectible or Flowline XP", () => {
    const activityReplay = {
      activityResult: {
        totalPoints: 140,
        distanceXp: 30,
        distanceXpRewards: [
          { distanceMeters: 10_000, xpEarned: 10, activityTimestampMs: 1_500 },
          { distanceMeters: 20_000, xpEarned: 20, activityTimestampMs: 2_500 }
        ],
        events: [
          { sourceId: "coin", activityTimestamp: 1_000, value: 20, collectible: { name: "Coin", type: "coin" } },
          { sourceId: "peak", activityTimestamp: 3_000, value: 40, collectible: { name: "Peak", type: "landmark" } }
        ],
        fartlekCompletions: [{
          fartlekId: "flowline",
          fartlekName: "Flowline",
          completedAtTimestampMs: 2_000
        }]
      }
    };
    const items = replayRewardItems(activityReplay, 140);

    expect(items.map(({ kind, xpGain, timestampMs }) => [kind, xpGain, timestampMs])).toEqual([
      ["collectible", 20, 1_000],
      ["distance", 10, 1_500],
      ["flowline", 50, 2_000],
      ["distance", 20, 2_500],
      ["collectible", 40, 3_000]
    ]);
    expect(replayRewardStateAt(items, 1_500)).toMatchObject({ reward: { name: "10 km reached" }, cumulativeXp: 30 });
    expect(replayRewardStateAt(items, 2_500)).toMatchObject({ reward: { name: "20 km reached" }, cumulativeXp: 100 });
    expect(replayRewardStateAt(items, 3_000).cumulativeXp).toBe(140);
  });

  it("reconciles base, distance, Flowline and Quest XP to the outcome total, and ignores absent legacy fields", () => {
    const full = {
      activity: { startedAt: 0, endedAt: 5_000 },
      outcome: { xp: { quests: 25, flowlines: 30 } },
      activityResult: {
        baseXp: 50,
        distanceXp: 53,
        distanceXpRewards: [{ distanceMeters: 7_500, xpEarned: 53, activityTimestampMs: 4_000 }],
        events: [{ sourceId: "coin", activityTimestamp: 1_000, value: 20, collectible: { name: "Coin", type: "coin" } }],
        fartlekCompletions: [{ fartlekId: "f", fartlekName: "F", completedAtTimestampMs: 2_000 }]
      }
    };
    const items = replayRewardItems(full, 178);
    expect(items.map((item) => item.kind)).toEqual(["base", "collectible", "flowline", "distance", "quest"]);
    expect(replayRewardStateAt(items, 5_000).cumulativeXp).toBe(178);
    expect(items.find((item) => item.kind === "distance").name).toBe("7.5 km reached");

    const noFlowline = replayRewardItems({ ...full, activityResult: { ...full.activityResult, fartlekCompletions: [] } }, 148);
    expect(replayRewardStateAt(noFlowline, 5_000).cumulativeXp).toBe(148);

    const legacy = replayRewardItems(replay, 110);
    expect(legacy.some((item) => item.kind === "base" || item.kind === "quest")).toBe(false);
    expect(replayRewardStateAt(legacy, 3_000).cumulativeXp).toBe(110);
  });

  it("uses a stable order for rewards with identical timestamps", () => {
    const items = replayRewardItems({
      activityResult: {
        events: [{ sourceId: "coin", activityTimestamp: 1_000, value: 10, collectible: { name: "Coin", type: "coin" } }],
        fartlekCompletions: [{ fartlekId: "line", fartlekName: "Line", completedAtTimestampMs: 1_000 }]
      }
    }, 60);

    expect(items.map((item) => item.kind)).toEqual(["collectible", "flowline"]);
    expect(replayRewardStateAt(items, 1_000)).toMatchObject({
      reward: { kind: "flowline" },
      cumulativeXp: 60
    });
  });

  it("maps the 1,500 ms on-screen window onto the compressed activity timeline", () => {
    // One hour plays in 30 replay units = 150 wall-clock seconds, so 1.5 s covers 36 s of activity.
    expect(replayRewardWindowMs({
      activity: { startedAt: 0, endedAt: 3_600_000 },
      activityResult: { duration: 3_600 }
    })).toBe(36_000);
  });
});

vi.mock("./activity-replay-map.js", () => ({
  mountReplayMap: () => new Promise(() => {}),
  mountReplayStill: () => new Promise(() => {})
}));

describe("mountReplayTab", () => {
  const fakeMountPoint = () => {
    const elements = {
      ".activity-replay-play": {
        classList: { toggle() {}, add() {}, remove() {} },
        dataset: {},
        setAttribute() {},
        addEventListener() {},
        removeAttribute() {},
        querySelector: () => ({ hidden: false, setAttribute() {}, getAttribute() {} })
      },
      "[data-replay-map]": {}
    };
    return { elements, querySelector: (selector) => elements[selector] ?? null, querySelectorAll: () => [] };
  };
  const emptyReplay = { activity: { route: [] }, activityResult: { collectibles: [], events: [], nearMisses: [], fartlekCompletions: [], totalPoints: 0 } };

  it("mounts without a result bar or collection section", () => {
    vi.stubGlobal("window", { matchMedia: () => ({ matches: true }), addEventListener() {}, requestAnimationFrame() {}, setTimeout() {} });
    try {
      expect(typeof mountReplayTab(fakeMountPoint(), emptyReplay, undefined, {})).toBe("function");
    } finally {
      vi.unstubAllGlobals();
    }
  });
});
