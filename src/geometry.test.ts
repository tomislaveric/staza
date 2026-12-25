import { describe, expect, it } from "vitest";
import { detectCollectiblePassage, detectFirstCollectiblePassages } from "./geometry.js";

describe("detectCollectiblePassage", () => {
  const longitudeAtEquator = (meters: number): number => meters / 111_195;
  const place = { id: "place", name: "Place", type: "landmark" as const, latitude: 0, longitude: 0, radiusMeters: 10 };

  it("reports a crossing exactly on a FIT sample", () => {
    expect(detectCollectiblePassage(
      [
        { latitude: 0, longitude: longitudeAtEquator(20), timestampMs: 1_000 },
        { latitude: 0, longitude: longitudeAtEquator(10), timestampMs: 2_000 }
      ],
      place
    )).toBeCloseTo(2_000, 2);
  });

  it("interpolates a crossing between sparse FIT samples", () => {
    expect(detectCollectiblePassage(
      [
        { latitude: 0, longitude: longitudeAtEquator(30), timestampMs: 1_000 },
        { latitude: 0, longitude: 0, timestampMs: 5_000 }
      ],
      place
    )).toBeCloseTo(3_666.667, 2);
  });

  it("does not report tracks that remain outside or begin inside without re-entry", () => {
    expect(detectCollectiblePassage(
      [
        { latitude: 0, longitude: longitudeAtEquator(30), timestampMs: 1_000 },
        { latitude: 0, longitude: longitudeAtEquator(20), timestampMs: 2_000 }
      ],
      place
    )).toBeUndefined();
    expect(detectCollectiblePassage(
      [
        { latitude: 0, longitude: 0, timestampMs: 1_000 },
        { latitude: 0, longitude: longitudeAtEquator(20), timestampMs: 2_000 }
      ],
      place
    )).toBeUndefined();
  });

  it("ignores the exit after the first entry", () => {
    expect(detectCollectiblePassage(
      [
        { latitude: 0, longitude: longitudeAtEquator(20), timestampMs: 1_000 },
        { latitude: 0, longitude: 0, timestampMs: 2_000 },
        { latitude: 0, longitude: longitudeAtEquator(20), timestampMs: 3_000 }
      ],
      place
    )).toBeCloseTo(1_500, 2);
  });

  it("interpolates an outside-to-inside passage", () => {
    const passage = detectCollectiblePassage(
      [
        { latitude: 48, longitude: 11.0005, timestampMs: 1_000 },
        { latitude: 48, longitude: 11.0001, timestampMs: 2_000 }
      ],
      { id: "place", name: "Place", type: "landmark", latitude: 48, longitude: 11.0001, radiusMeters: 20 }
    );
    expect(passage).toBeGreaterThan(1_000);
    expect(passage).toBeLessThan(2_000);
  });

  it("keeps only the first passage for each place and orders passages by time", () => {
    const passages = detectFirstCollectiblePassages(
      [
        { latitude: 48, longitude: 11.0005, timestampMs: 1_000 },
        { latitude: 48, longitude: 11.0001, timestampMs: 2_000 },
        { latitude: 48, longitude: 11.0005, timestampMs: 3_000 },
        { latitude: 48, longitude: 11.0015, timestampMs: 4_000 },
        { latitude: 48, longitude: 11.0011, timestampMs: 5_000 },
        { latitude: 48, longitude: 11.0015, timestampMs: 6_000 }
      ],
      [
        { id: "second", name: "Second", type: "landmark", latitude: 48, longitude: 11.0011, radiusMeters: 20 },
        { id: "first", name: "First", type: "landmark", latitude: 48, longitude: 11.0001, radiusMeters: 20 }
      ]
    );

    expect(passages.map((passage) => passage.collectible.id)).toEqual(["first", "second"]);
    expect(passages[0].timestampMs).toBeLessThan(passages[1].timestampMs);
  });

  it("uses the first entry crossing rather than an exit crossing", () => {
    const passage = detectCollectiblePassage(
      [
        { latitude: 48, longitude: 11.0001, timestampMs: 1_000 },
        { latitude: 48, longitude: 11.0005, timestampMs: 2_000 },
        { latitude: 48, longitude: 11.0001, timestampMs: 3_000 }
      ],
      { id: "place", name: "Place", type: "landmark", latitude: 48, longitude: 11.0001, radiusMeters: 20 }
    );

    expect(passage).toBeGreaterThan(2_000);
    expect(passage).toBeLessThan(3_000);
  });
});
