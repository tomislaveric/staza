import { describe, expect, it } from "vitest";
import { isLocalDevRequest } from "./devSignIn.js";

const local = { remoteAddress: "127.0.0.1", host: "localhost:3000", headers: {} };

describe("isLocalDevRequest", () => {
  it("accepts a direct request from this computer", () => {
    expect(isLocalDevRequest(local)).toBe(true);
    expect(isLocalDevRequest({ ...local, remoteAddress: "::1", host: "[::1]:3000" })).toBe(true);
    expect(isLocalDevRequest({ ...local, remoteAddress: "::ffff:127.0.0.1", host: "127.0.0.1:3000" })).toBe(true);
  });

  it("refuses requests from other machines", () => {
    expect(isLocalDevRequest({ ...local, remoteAddress: "192.168.1.20" })).toBe(false);
    expect(isLocalDevRequest({ ...local, remoteAddress: "172.18.0.4" })).toBe(false);
    expect(isLocalDevRequest({ ...local, remoteAddress: undefined })).toBe(false);
  });

  it("refuses requests that came through a proxy", () => {
    expect(isLocalDevRequest({ ...local, headers: { "x-forwarded-for": "203.0.113.9" } })).toBe(false);
    expect(isLocalDevRequest({ ...local, headers: { forwarded: "for=203.0.113.9" } })).toBe(false);
    expect(isLocalDevRequest({ ...local, headers: { "x-real-ip": "203.0.113.9" } })).toBe(false);
  });

  it("refuses requests for a public host name", () => {
    expect(isLocalDevRequest({ ...local, host: "dev.play.staza.world" })).toBe(false);
    expect(isLocalDevRequest({ ...local, host: undefined })).toBe(false);
  });
});
