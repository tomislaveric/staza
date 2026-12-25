import { describe, expect, it } from "vitest";
import { encodePolyline, isLightStyle, litLines } from "./litWorld.js";

const point = (latitude: number, longitude: number, timestampMs: number) => ({ latitude, longitude, timestampMs });

describe("lit world", () => {
  it("encodes Google's example polyline", () => {
    expect(encodePolyline([
      { latitude: 38.5, longitude: -120.2 }, { latitude: 40.7, longitude: -120.95 }, { latitude: 43.252, longitude: -126.453 }
    ])).toBe("_p~iF~ps|U_ulLnnqC_mqNvxq`@");
  });

  it("keeps bends and both ends, and drops points on a straight road", () => {
    const straight = Array.from({ length: 50 }, (_, index) => point(49 + index * 0.0001, 8.4, index));
    const bend = Array.from({ length: 50 }, (_, index) => point(49.0049, 8.4 + (index + 1) * 0.0001, 50 + index));
    expect(litLines([...straight, ...bend])).toEqual([encodePolyline([straight[0]!, straight[49]!, bend[49]!])]);
  });

  it("does not take a straight road of several kilometres for a hole", () => {
    const road = Array.from({ length: 500 }, (_, index) => point(49 + index * 0.0001, 8.4, index));
    expect(litLines(road)).toHaveLength(1);
  });

  it("leaves a hole in the recording dark", () => {
    const lines = litLines([point(49, 8.4, 0), point(49.001, 8.4, 1), point(49.1, 8.4, 2), point(49.101, 8.4, 3)]);
    expect(lines).toHaveLength(2);
  });

  it("copes with missing and broken points", () => {
    expect(litLines([])).toEqual([]);
    expect(litLines([point(49, 8.4, 0)])).toEqual([]);
    expect(litLines([point(NaN, 8.4, 0), point(49, 8.4, 1), point(91, 8.4, 2), point(49.001, 8.4, 3)])).toHaveLength(1);
  });

  it("knows the four styles", () => {
    expect(["sodium", "neon", "aurora", "ember"].every(isLightStyle)).toBe(true);
    expect([undefined, "gold", 1, ["neon"]].some(isLightStyle)).toBe(false);
  });
});
