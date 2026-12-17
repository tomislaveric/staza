import { describe, expect, it } from "vitest";
import {
  ANTICIPATION_SECONDS,
  COLLECT_SECONDS,
  SETTLE_SECONDS,
  activeCollectibleMoment,
  collectibleMoments,
  momentDescription,
  momentLabel,
  momentVisuals
} from "./replay-moment.js";

const activityResult = {
  collectibles: [
    { id: "pigeonnier", name: "Col du Pigeonnier", primaryCategory: "mountain_pass", elevationMeters: 432.4, longitude: 7.9, latitude: 49.0 }
  ],
  events: [
    { sourceId: "pigeonnier", activityTimestamp: 10_000, value: 100, longitude: 7.91, latitude: 49.01, collectible: { name: "Pigeonnier", type: "landmark" } },
    { sourceId: "unknown", activityTimestamp: 20_000, value: 0, repeat: true, longitude: 8, latitude: 48, collectible: { name: "Old Coin", type: "coin" } },
    { sourceId: "broken", activityTimestamp: Number.NaN, value: 10, longitude: 8, latitude: 48 }
  ]
};

describe("collectibleMoments", () => {
  it("joins each event with its collectible and prefers the collectible's own position", () => {
    const [pass, revisit] = collectibleMoments(activityResult);
    expect(pass).toMatchObject({
      timestampMs: 10_000,
      coordinates: [7.9, 49.0],
      name: "Col du Pigeonnier",
      category: "mountain_pass",
      elevationMeters: 432.4,
      xp: 100,
      repeat: false
    });
    expect(revisit).toMatchObject({ coordinates: [8, 48], name: "Old Coin", category: "coin", repeat: true });
  });

  it("skips events without a valid timestamp", () => {
    expect(collectibleMoments(activityResult)).toHaveLength(2);
  });
});

describe("momentDescription", () => {
  it("prefers the app locale, then English, then German", () => {
    const descriptions = { en: "mountain pass in the Vosges", de: "Pass in den Vogesen" };
    expect(momentDescription(descriptions, "de")).toBe("Pass in den Vogesen");
    expect(momentDescription(descriptions, "en")).toBe("mountain pass in the Vosges");
    expect(momentDescription({ de: " Residenz " }, "en")).toBe("Residenz");
    expect(momentDescription(undefined, "en")).toBeUndefined();
    expect(momentDescription({ en: "  " }, "en")).toBeUndefined();
  });

  it("is carried on the moment from the collectible's Wikidata descriptions", () => {
    const withCard = {
      ...activityResult,
      collectibles: [{ ...activityResult.collectibles[0], wikidataDescriptions: { en: "pass", de: "Pass" } }]
    };
    expect(collectibleMoments(withCard, { locale: "de" })[0].description).toBe("Pass");
    expect(collectibleMoments(activityResult)[0].description).toBeUndefined();
  });
});

describe("momentLabel", () => {
  it("adds the rounded elevation when it is known", () => {
    expect(momentLabel("Col du Pigeonnier", 432.4)).toBe("Col du Pigeonnier · 432 m");
    expect(momentLabel("Castle", undefined)).toBe("Castle");
  });
});

describe("activeCollectibleMoment", () => {
  const moments = collectibleMoments(activityResult);
  // One activity second per playback second, centred on "now".
  const at = (now) => (timestampMs) => (now - timestampMs) / 1000;

  it("is anticipation before, collect right after and settle later", () => {
    expect(activeCollectibleMoment(moments, at(8_000))).toMatchObject({ phase: "anticipation", seconds: -2 });
    expect(activeCollectibleMoment(moments, at(10_500))).toMatchObject({ phase: "collect", seconds: 0.5 });
    expect(activeCollectibleMoment(moments, at(10_000 + (COLLECT_SECONDS + 0.5) * 1000)).phase).toBe("settle");
  });

  it("is undefined outside every window", () => {
    expect(activeCollectibleMoment(moments, at(10_000 - (ANTICIPATION_SECONDS + 0.1) * 1000))).toBeUndefined();
    expect(activeCollectibleMoment(moments, at(10_000 + (COLLECT_SECONDS + SETTLE_SECONDS + 0.1) * 1000))).toBeUndefined();
  });

  it("picks the moment nearest its collection when windows overlap", () => {
    const close = [moments[0], { ...moments[1], timestampMs: 12_000 }];
    expect(activeCollectibleMoment(close, at(11_500)).moment.timestampMs).toBe(12_000);
    expect(activeCollectibleMoment(close, at(10_400)).moment.timestampMs).toBe(10_000);
  });
});

describe("momentVisuals", () => {
  it("shows the place card line only during the collect beat", () => {
    expect(momentVisuals({ seconds: -0.3 }).descriptionOpacity).toBe(0);
    expect(momentVisuals({ seconds: 0.05 }).descriptionOpacity).toBe(0);
    expect(momentVisuals({ seconds: 1.0 }).descriptionOpacity).toBeGreaterThan(0.9);
    expect(momentVisuals({ seconds: COLLECT_SECONDS + SETTLE_SECONDS }).descriptionOpacity).toBe(0);
  });

  it("grows the icon while approaching, in the uncollected state", () => {
    const early = momentVisuals({ seconds: -2.5 });
    const late = momentVisuals({ seconds: -0.2 });
    expect(early.collected).toBe(false);
    expect(late.iconScale).toBeGreaterThan(early.iconScale);
    expect(late.xpOpacity).toBe(0);
  });

  it("collects as a medallion with label and rising XP, then settles back to the marker", () => {
    const collect = momentVisuals({ seconds: 0.6 });
    expect(collect.collected).toBe(true);
    expect(collect.iconScale).toBeGreaterThan(1.9);
    expect(collect.labelOpacity).toBeGreaterThan(0.9);
    expect(collect.xpOpacity).toBeGreaterThan(0.9);
    expect(collect.xpRise).toBeGreaterThan(0.5);

    const settled = momentVisuals({ seconds: COLLECT_SECONDS + SETTLE_SECONDS });
    expect(settled.iconScale).toBeCloseTo(1);
    expect(settled.labelOpacity).toBe(0);
    expect(settled.presence).toBe(0);
  });

  it("bursts the ring outward once and fades it out", () => {
    const start = momentVisuals({ seconds: 0.05 });
    const end = momentVisuals({ seconds: 0.95 });
    expect(end.ringScale).toBeGreaterThan(start.ringScale);
    expect(end.ringOpacity).toBe(0);
  });

  it("holds a steady ring and no rise animation with reduced motion", () => {
    const a = momentVisuals({ seconds: -1.0 }, { reduceMotion: true });
    const b = momentVisuals({ seconds: -0.5 }, { reduceMotion: true });
    expect(a.ringScale).toBe(b.ringScale);
    expect(momentVisuals({ seconds: 0.3 }, { reduceMotion: true }).iconScale).toBeCloseTo(2.1);
  });
});
