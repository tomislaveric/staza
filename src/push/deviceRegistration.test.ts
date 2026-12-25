import { describe, expect, it } from "vitest";
import { parseDeviceRegistration } from "./deviceRegistration.js";

const valid = { token: "0f".repeat(32), bundleId: "world.staza.app", locale: "de" };

describe("parseDeviceRegistration", () => {
  it("accepts both apps, both languages and tokens of 64 to 200 characters", () => {
    expect(parseDeviceRegistration(valid)).toEqual(valid);
    const other = { token: "a".repeat(200), bundleId: "world.staza.app.dev", locale: "en" };
    expect(parseDeviceRegistration(other)).toEqual(other);
  });

  it("keeps only the three fields", () => {
    expect(parseDeviceRegistration({ ...valid, environment: "production" })).toEqual(valid);
  });

  it.each([
    ["no body", undefined],
    ["null", null],
    ["a string", "token"],
    ["a short token", { ...valid, token: "a".repeat(63) }],
    ["a long token", { ...valid, token: "a".repeat(201) }],
    ["capital letters", { ...valid, token: "A".repeat(64) }],
    ["a path", { ...valid, token: `${"a".repeat(64)}/../x` }],
    ["a query", { ...valid, token: `${"a".repeat(64)}?x=1` }],
    ["a trailing line break", { ...valid, token: `${"a".repeat(64)}\n` }],
    ["a token in a list", { ...valid, token: ["a".repeat(64)] }],
    ["another app", { ...valid, bundleId: "world.staza.app.other" }],
    ["another language", { ...valid, locale: "fr" }],
    ["no language", { token: valid.token, bundleId: valid.bundleId }]
  ])("refuses %s", (_name, body) => {
    expect(parseDeviceRegistration(body)).toBeUndefined();
  });
});
