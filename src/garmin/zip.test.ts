import { describe, expect, it, vi } from "vitest";
import { UserInputError } from "../errors.js";
import { GarminError } from "./errors.js";
import { testZip } from "./testZip.js";
import { firstTrackFile } from "./zip.js";

// Also keeps a local .env out of this test.
vi.mock("../config.js", () => ({ config: { maxUploadBytes: 1_000 } }));

const track = Buffer.from("not a real track, but the same bytes again and again and again and again");
const text = Buffer.from("something else");

const failure = (zip: Buffer): unknown => {
  try {
    firstTrackFile(zip);
  } catch (error) {
    return error;
  }
  return undefined;
};

describe("firstTrackFile", () => {
  it("reads a stored and a deflated entry", () => {
    expect(firstTrackFile(testZip([{ name: "1.fit", content: track }]))).toEqual(track);
    expect(firstTrackFile(testZip([{ name: "1.fit", content: track, deflate: true }]))).toEqual(track);
  });

  it("reads an entry whose sizes are only in the central directory", () => {
    expect(firstTrackFile(testZip([{ name: "1.fit", content: track, deflate: true, streamed: true }]))).toEqual(track);
  });

  it("takes the first .fit or .gpx, in any case and any folder", () => {
    const zip = testZip([
      { name: "readme.txt", content: text }, { name: "a/RIDE.GPX", content: track }, { name: "2.fit", content: text }
    ], "a comment");
    expect(firstTrackFile(zip)).toEqual(track);
  });

  it("refuses a complete ZIP without a track file for good", () => {
    expect(failure(testZip([{ name: "1.tcx", content: text }]))).toBeInstanceOf(UserInputError);
    expect(failure(testZip([]))).toBeInstanceOf(UserInputError);
  });

  it("reports a truncated ZIP at any length as a problem that can pass", () => {
    const zip = testZip([{ name: "1.fit", content: track, deflate: true }], "end");
    for (let length = 0; length < zip.length; length += 1) {
      const error = failure(zip.subarray(0, length));
      expect(error, `${length} bytes`).toBeInstanceOf(GarminError);
      expect(error).toMatchObject({ code: "unexpected" });
    }
  });

  it("reports a damaged entry as a problem that can pass", () => {
    for (const deflate of [false, true]) {
      const zip = testZip([{ name: "1.fit", content: track, deflate }]);
      zip[45] ^= 0xff;
      expect(failure(zip)).toMatchObject({ code: "unexpected" });
    }
    expect(failure(Buffer.from("<html>Please wait</html>"))).toMatchObject({ code: "unexpected" });
  });

  it("accepts a file of exactly the allowed size", () => {
    const content = Buffer.alloc(1_000, 7);
    expect(firstTrackFile(testZip([{ name: "1.fit", content }]))).toEqual(content);
    expect(firstTrackFile(testZip([{ name: "1.fit", content, deflate: true }]))).toEqual(content);
  });

  it("refuses an entry that claims to be too large", () => {
    expect(failure(testZip([{ name: "1.fit", content: track, deflate: true, claimedSize: 1_001 }]))).toBeInstanceOf(UserInputError);
  });

  it("does not take the placeholder of a ZIP64 for a size", () => {
    expect(failure(testZip([{ name: "1.fit", content: track, claimedSize: 0xffffffff }]))).toMatchObject({ code: "unexpected" });
  });

  it("refuses an entry that is larger than it claims", () => {
    const content = Buffer.alloc(100_000);
    for (const deflate of [false, true]) {
      expect(failure(testZip([{ name: "1.fit", content, deflate, claimedSize: 10 }]))).toBeInstanceOf(UserInputError);
    }
  });
});
