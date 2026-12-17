import { describe, expect, it } from "vitest";
import { dockFitPadding, momentSeekProgress, rowStateAt } from "./replay-tab.js";

describe("rowStateAt", () => {
  it("keeps a collectible ahead until the replay reaches it, then collected", () => {
    const row = { reachMs: 1_500, repeat: false };
    expect(rowStateAt(row, 1_000)).toBe("ahead");
    expect(rowStateAt(row, 1_500)).toBe("collected");
    expect(rowStateAt(row, 2_000)).toBe("collected");
  });

  it("marks revisits as revisited once reached", () => {
    expect(rowStateAt({ reachMs: 1_500, repeat: true }, 2_000)).toBe("revisited");
  });

  it("stays ahead when a reach time is unknown", () => {
    expect(rowStateAt({ reachMs: undefined }, 9_999)).toBe("ahead");
  });
});

describe("momentSeekProgress", () => {
  it("lands a few seconds of playback before the moment", () => {
    // 3.5 s of a 100 s replay is 0.035 of its progress.
    expect(momentSeekProgress(0.5, 100)).toBeCloseTo(0.465);
    expect(momentSeekProgress(0.5, 100, 10)).toBeCloseTo(0.4);
  });

  it("never seeks before the start or past the end", () => {
    expect(momentSeekProgress(0.01, 100)).toBe(0);
    expect(momentSeekProgress(1.2, 100, 0)).toBe(1);
  });

  it("falls back to the moment itself without a playback length, and to 0 without a moment", () => {
    expect(momentSeekProgress(0.5, undefined)).toBe(0.5);
    expect(momentSeekProgress(Number.NaN, 100)).toBe(0);
  });
});

describe("dockFitPadding", () => {
  it("keeps the route above the dock", () => {
    expect(dockFitPadding(120)).toEqual({ top: 48, left: 48, right: 48, bottom: 136 });
  });

  it("never pads less than the base padding", () => {
    expect(dockFitPadding(0).bottom).toBe(48);
    expect(dockFitPadding(undefined).bottom).toBe(48);
  });
});
