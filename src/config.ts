import { createPrivateKey } from "node:crypto";
import { existsSync } from "node:fs";
import path from "node:path";
import { DEFAULT_OSM_SNAPSHOT_FILE } from "./osm/snapshot.js";
import type { ApnsConfig } from "./push/apns.js";

const envFile = path.resolve(".env");
if (existsSync(envFile)) process.loadEnvFile(envFile);

const integerEnv = (name: string, fallback: number): number => {
  const value = process.env[name];
  if (value === undefined) return fallback;
  const parsed = Number.parseInt(value, 10);
  if (!Number.isSafeInteger(parsed) || parsed <= 0) {
    throw new Error(`${name} must be a positive integer.`);
  }
  return parsed;
};

const nonNegativeIntegerEnv = (name: string, fallback: number): number => {
  const value = process.env[name];
  if (value === undefined) return fallback;
  const parsed = Number.parseInt(value, 10);
  if (!Number.isSafeInteger(parsed) || parsed < 0) {
    throw new Error(`${name} must be a non-negative integer.`);
  }
  return parsed;
};

const decimalEnv = (name: string, fallback: number): number => {
  const value = process.env[name];
  if (value === undefined) return fallback;
  const parsed = Number(value);
  if (!Number.isFinite(parsed) || parsed <= 0) throw new Error(`${name} must be a positive number.`);
  return parsed;
};

const booleanEnv = (name: string, fallback: boolean): boolean => {
  const value = process.env[name];
  if (value === undefined) return fallback;
  if (value === "true") return true;
  if (value === "false") return false;
  throw new Error(`${name} must be true or false.`);
};

const optionalUrlEnv = (name: string): string | undefined => {
  const value = process.env[name]?.trim();
  if (!value) return undefined;
  try {
    return new URL(value).origin;
  } catch {
    throw new Error(`${name} must be a valid origin URL.`);
  }
};

const httpsUrlEnv = (name: string, fallback: string): string => {
  const value = process.env[name]?.trim() || fallback;
  let parsed: URL;
  try {
    parsed = new URL(value);
  } catch {
    throw new Error(`${name} must be a valid URL.`);
  }
  if (parsed.protocol !== "https:") throw new Error(`${name} must use https.`);
  return parsed.toString();
};

const smtpPasswordEnv = (): string | undefined => {
  const encoded = process.env.SMTP_PASSWORD_BASE64?.trim();
  if (encoded) {
    const decoded = Buffer.from(encoded, "base64").toString("utf8");
    if (Buffer.from(decoded, "utf8").toString("base64") !== encoded) {
      throw new Error("SMTP_PASSWORD_BASE64 must be valid base64.");
    }
    return decoded;
  }
  return process.env.SMTP_PASSWORD || undefined;
};

export interface StravaConfig {
  clientId: string;
  clientSecret: string;
  redirectUri: string;
  tokenEncryptionKey: Buffer;
  recentActivityLimit: number;
}

const stravaEnv = (): StravaConfig | undefined => {
  const clientId = process.env.STRAVA_CLIENT_ID?.trim() || undefined;
  const clientSecret = process.env.STRAVA_CLIENT_SECRET?.trim() || undefined;
  const redirectUri = process.env.STRAVA_REDIRECT_URI?.trim() || undefined;
  const encodedKey = process.env.STRAVA_TOKEN_ENCRYPTION_KEY?.trim() || undefined;
  const values = [clientId, clientSecret, redirectUri, encodedKey];
  if (values.every((value) => value === undefined)) return undefined;
  if (!clientId || !clientSecret || !redirectUri || !encodedKey) {
    console.warn(
      "Strava integration is disabled: STRAVA_CLIENT_ID, STRAVA_CLIENT_SECRET, STRAVA_REDIRECT_URI, and STRAVA_TOKEN_ENCRYPTION_KEY are all required."
    );
    return undefined;
  }
  if (!/^\d+$/.test(clientId)) throw new Error("STRAVA_CLIENT_ID must be numeric.");
  let redirect: URL;
  try {
    redirect = new URL(redirectUri);
  } catch {
    throw new Error("STRAVA_REDIRECT_URI must be a valid URL.");
  }
  const localHttp = redirect.protocol === "http:" && ["localhost", "127.0.0.1"].includes(redirect.hostname);
  if (redirect.protocol !== "https:" && !localHttp) throw new Error("STRAVA_REDIRECT_URI must use https.");
  if (redirect.pathname !== "/api/integrations/strava/callback" || redirect.search || redirect.hash) {
    throw new Error("STRAVA_REDIRECT_URI must point to /api/integrations/strava/callback without query or fragment.");
  }
  const tokenEncryptionKey = Buffer.from(encodedKey, "base64");
  if (tokenEncryptionKey.length !== 32 || tokenEncryptionKey.toString("base64") !== encodedKey) {
    throw new Error("STRAVA_TOKEN_ENCRYPTION_KEY must be 32 random bytes encoded as base64.");
  }
  const recentActivityLimit = process.env.STRAVA_RECENT_ACTIVITY_LIMIT?.trim()
    ? integerEnv("STRAVA_RECENT_ACTIVITY_LIMIT", 3)
    : 3;
  if (recentActivityLimit > 30) throw new Error("STRAVA_RECENT_ACTIVITY_LIMIT must not exceed 30.");
  return { clientId, clientSecret, redirectUri: redirect.toString(), tokenEncryptionKey, recentActivityLimit };
};

const apnsEnv = (): ApnsConfig | undefined => {
  const keyId = process.env.APNS_KEY_ID?.trim() || undefined;
  const teamId = process.env.APNS_TEAM_ID?.trim() || undefined;
  const encodedKey = process.env.APNS_PRIVATE_KEY_BASE64?.trim() || undefined;
  if ([keyId, teamId, encodedKey].every((value) => value === undefined)) return undefined;
  if (!keyId || !teamId || !encodedKey) {
    console.warn("Push notifications are disabled: APNS_KEY_ID, APNS_TEAM_ID, and APNS_PRIVATE_KEY_BASE64 are all required.");
    return undefined;
  }
  const privateKey = Buffer.from(encodedKey, "base64").toString("utf8");
  let keyType: string | undefined;
  try {
    keyType = createPrivateKey(privateKey).asymmetricKeyType;
  } catch {
    keyType = undefined;
  }
  if (keyType !== "ec") throw new Error("APNS_PRIVATE_KEY_BASE64 must be the .p8 key file encoded as base64.");
  return { keyId, teamId, privateKey };
};

/** The own Garmin account of one player, for development only. */
export interface GarminPersonalConfig { apiKey: string; playerEmail: string; pollSeconds: number }

const garminPersonalEnv = (): GarminPersonalConfig | undefined => {
  const apiKey = process.env.GARMIN_PERSONAL_API_KEY?.trim() || undefined;
  const playerEmail = process.env.GARMIN_PERSONAL_PLAYER_EMAIL?.trim().toLowerCase() || undefined;
  if (!apiKey && !playerEmail) return undefined;
  if (process.env.NODE_ENV === "production") {
    console.warn("The GARMIN_PERSONAL_* settings are ignored: a personal key is not allowed in production.");
    return undefined;
  }
  if (!apiKey || !playerEmail) {
    console.warn("The own Garmin account is not fetched: GARMIN_PERSONAL_API_KEY and GARMIN_PERSONAL_PLAYER_EMAIL are both required.");
    return undefined;
  }
  const pollSeconds = process.env.GARMIN_PERSONAL_POLL_SECONDS?.trim() ? integerEnv("GARMIN_PERSONAL_POLL_SECONDS", 300) : 300;
  if (pollSeconds < 60) throw new Error("GARMIN_PERSONAL_POLL_SECONDS must be at least 60.");
  return { apiKey, playerEmail, pollSeconds };
};

const listEnv = (name: string): string[] =>
  (process.env[name]?.trim() || "").split(",").map((value) => value.trim()).filter((value) => value !== "");

export const config = {
  port: integerEnv("PORT", 3000),
  maxUploadBytes: integerEnv("MAX_UPLOAD_BYTES", 50 * 1024 * 1024),
  worldQueryPaddingMeters: decimalEnv("WORLD_QUERY_PADDING_METERS", 500),
  basemapStyleUrl: httpsUrlEnv("BASEMAP_STYLE_URL", "https://tiles.openfreemap.org/styles/liberty"),
  quaeldichGeoJsonUrl: httpsUrlEnv(
    "QUAELDICH_GEOJSON_URL",
    "https://www.quaeldich.de/common/js/paesse_geojson.php?license=odbl"
  ),
  osmSnapshotFile: path.resolve(process.env.OSM_SNAPSHOT_FILE?.trim() || DEFAULT_OSM_SNAPSHOT_FILE),
  wikidataCacheDir: path.resolve(process.env.OSM_WIKIDATA_CACHE_DIR ?? "./data/osm-wikidata-cache"),
  wikidataBatchDelayMs: nonNegativeIntegerEnv("WIKIDATA_BATCH_DELAY_MS", 5_000),
  wikidataMaxAttempts: integerEnv("WIKIDATA_MAX_ATTEMPTS", 5),
  mountainPassDefaultRadiusMeters: decimalEnv("MOUNTAIN_PASS_DEFAULT_RADIUS_M", 100),
  databaseUrl: process.env.DATABASE_URL?.trim(),
  nodeEnv: process.env.NODE_ENV ?? "dev",
  /** Enables development tools (e.g. resetting a player's data); everything except production. */
  devTools: (process.env.NODE_ENV ?? "dev") !== "production",
  webauthnRpId: process.env.WEBAUTHN_RP_ID?.trim(),
  webauthnRpName: process.env.WEBAUTHN_RP_NAME?.trim(),
  webauthnOrigin: optionalUrlEnv("WEBAUTHN_ORIGIN"),
  /** Extra WebAuthn origins accepted for native clients, e.g. android:apk-key-hash:<base64url>. */
  webauthnExtraOrigins: listEnv("WEBAUTHN_EXTRA_ORIGINS"),
  /** Apple app IDs ("<TeamID>.<bundle id>") allowed to use Associated Domains / passkeys. */
  appleAppIds: listEnv("APPLE_APP_IDS"),
  androidPackageName: process.env.ANDROID_PACKAGE_NAME?.trim() || undefined,
  androidSha256CertFingerprints: listEnv("ANDROID_SHA256_CERT_FINGERPRINTS"),
  smtpHost: process.env.SMTP_HOST?.trim() || undefined,
  smtpPort: integerEnv("SMTP_PORT", 587),
  smtpSecure: booleanEnv("SMTP_SECURE", false),
  smtpUser: process.env.SMTP_USER?.trim() || undefined,
  smtpPassword: smtpPasswordEnv(),
  mailFrom: process.env.MAIL_FROM?.trim() || undefined,
  strava: stravaEnv(),
  apns: apnsEnv(),
  garminPersonal: garminPersonalEnv()
};

if (config.nodeEnv === "production") {
  if (!config.webauthnRpId || !config.webauthnRpName || !config.webauthnOrigin || !config.webauthnOrigin.startsWith("https://")) {
    throw new Error("Production requires HTTPS WEBAUTHN_RP_ID, WEBAUTHN_RP_NAME, and WEBAUTHN_ORIGIN.");
  }
  if (!config.smtpHost || !config.smtpUser || !config.smtpPassword || !config.mailFrom) {
    throw new Error("Production requires SMTP_HOST, SMTP_USER, SMTP_PASSWORD (or SMTP_PASSWORD_BASE64), and MAIL_FROM for email delivery.");
  }
}
