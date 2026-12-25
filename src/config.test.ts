import { generateKeyPairSync } from "node:crypto";
import { afterEach, beforeEach, describe, expect, it, vi } from "vitest";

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

describe("Garmin configuration", () => {
  /** As above: blank values keep a local .env out, and only the part under test is handed out. */
  const load = async (key: string, email: string, seconds = "", nodeEnv = "development") => {
    vi.stubEnv("NODE_ENV", nodeEnv);
    vi.stubEnv("GARMIN_PERSONAL_API_KEY", key);
    vi.stubEnv("GARMIN_PERSONAL_PLAYER_EMAIL", email);
    vi.stubEnv("GARMIN_PERSONAL_POLL_SECONDS", seconds);
    if (nodeEnv === "production") {
      const required = {
        WEBAUTHN_RP_ID: "staza.test", WEBAUTHN_RP_NAME: "Staza", WEBAUTHN_ORIGIN: "https://staza.test",
        SMTP_HOST: "smtp.staza.test", SMTP_USER: "user", SMTP_PASSWORD: "password", SMTP_PASSWORD_BASE64: "", MAIL_FROM: "a@staza.test"
      };
      for (const [name, value] of Object.entries(required)) vi.stubEnv(name, value);
    }
    return (await import("./config.js")).config.garminPersonal;
  };
  let warn: ReturnType<typeof vi.spyOn>;
  beforeEach(() => { warn = vi.spyOn(console, "warn").mockImplementation(() => {}); });
  afterEach(() => { warn.mockRestore(); });
  const garminWarnings = (): string[] => warn.mock.calls.map(([line]) => String(line)).filter((line) => /garmin/i.test(line));

  it("reads the settings, with 300 seconds by default", async () => {
    expect(await load("key-1", " Rider@Example.test ")).toEqual({ apiKey: "key-1", playerEmail: "rider@example.test", pollSeconds: 300 });
    vi.resetModules();
    expect((await load("key-1", "rider@example.test", "60"))?.pollSeconds).toBe(60);
    expect(garminWarnings()).toEqual([]);
  });

  it("refuses to ask more often than every minute", async () => {
    await expect(load("key-1", "rider@example.test", "59")).rejects.toThrow("GARMIN_PERSONAL_POLL_SECONDS");
  });

  it("is off without any value, without a warning about it", async () => {
    expect(await load("", "")).toBeUndefined();
    expect(garminWarnings()).toEqual([]);
  });

  it("is off with a warning when a value is missing", async () => {
    expect(await load("key-1", "")).toBeUndefined();
    expect(garminWarnings()).toEqual([expect.stringContaining("GARMIN_PERSONAL_PLAYER_EMAIL")]);
    expect(garminWarnings().join()).not.toContain("key-1");
  });

  it("is ignored in production, with a warning that does not repeat the values", async () => {
    expect(await load("key-1", "rider@example.test", "5", "production")).toBeUndefined();
    expect(garminWarnings()).toHaveLength(1);
    expect(garminWarnings()[0]).not.toMatch(/key-1|rider@/);
  });

  it("says nothing in production when it is not set", async () => {
    expect(await load("", "", "", "production")).toBeUndefined();
    expect(garminWarnings()).toEqual([]);
  });
});
