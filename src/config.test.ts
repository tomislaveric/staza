import { generateKeyPairSync } from "node:crypto";
import { afterEach, describe, expect, it, vi } from "vitest";

afterEach(() => {
  vi.unstubAllEnvs();
  vi.resetModules();
});

describe("Strava configuration", () => {
  it("uses the default activity limit when the optional environment value is blank", async () => {
    vi.stubEnv("NODE_ENV", "development");
    vi.stubEnv("STRAVA_CLIENT_ID", "12345");
    vi.stubEnv("STRAVA_CLIENT_SECRET", "secret");
    vi.stubEnv("STRAVA_REDIRECT_URI", "https://example.test/api/integrations/strava/callback");
    vi.stubEnv("STRAVA_TOKEN_ENCRYPTION_KEY", Buffer.alloc(32, 1).toString("base64"));
    vi.stubEnv("STRAVA_RECENT_ACTIVITY_LIMIT", "");

    const { config } = await import("./config.js");

    expect(config.strava?.recentActivityLimit).toBe(3);
  });
});

describe("APNs configuration", () => {
  const pem = generateKeyPairSync("ec", { namedCurve: "P-256" }).privateKey.export({ type: "pkcs8", format: "pem" }).toString();

  /**
   * Blank values also keep a local .env out of the test. Only `apns` is handed out, so that a failing
   * assertion cannot print the rest of the settings.
   */
  const load = async (keyId: string, teamId: string, key: string) => {
    vi.stubEnv("NODE_ENV", "development");
    vi.stubEnv("APNS_KEY_ID", keyId);
    vi.stubEnv("APNS_TEAM_ID", teamId);
    vi.stubEnv("APNS_PRIVATE_KEY_BASE64", key);
    return (await import("./config.js")).config.apns;
  };
  const encoded = (value: string): string => Buffer.from(value, "utf8").toString("base64");

  it("reads the key file from base64", async () => {
    expect(await load("KEY123", "TEAM456", encoded(pem))).toEqual({ keyId: "KEY123", teamId: "TEAM456", privateKey: pem });
  });

  it("is off without any value, without a warning about it", async () => {
    const warn = vi.spyOn(console, "warn").mockImplementation(() => {});
    expect(await load("", "", "")).toBeUndefined();
    expect(warn).not.toHaveBeenCalledWith(expect.stringContaining("APNS"));
    warn.mockRestore();
  });

  it("is off with a warning when a value is missing", async () => {
    const warn = vi.spyOn(console, "warn").mockImplementation(() => {});
    expect(await load("KEY123", "", encoded(pem))).toBeUndefined();
    expect(warn).toHaveBeenCalledWith(expect.stringContaining("APNS_TEAM_ID"));
    warn.mockRestore();
  });

  it("refuses to start with something that is not a private key", async () => {
    await expect(load("KEY123", "TEAM456", encoded("not a key"))).rejects.toThrow("APNS_PRIVATE_KEY_BASE64");
  });
});
