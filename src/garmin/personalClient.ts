import { config } from "../config.js";
import type { ActivityType } from "../domain.js";
import { UserInputError } from "../errors.js";
import { GarminError } from "./errors.js";
import { firstTrackFile } from "./zip.js";

/** Garmin's Personal API: one's own data, with a key that everybody creates for themselves. */

const BASE_URL = "https://personal.connectapi.garmin.com";
const TOKEN_PATH = "/personalapitoken-service/personal-api/personal-api-key/token";
const REQUEST_TIMEOUT_MS = 15_000;
/** Garmin's tokens last 24 hours. */
const TOKEN_LIFETIME_MS = 23 * 3_600_000;

type FetchLike = (input: string, init?: RequestInit) => Promise<Response>;

export interface GarminActivity { id: string; name?: string; typeKey?: string; hasRoute: boolean }

/** Garmin has a key for every kind of a sport, such as `gravel_cycling` or `trail_running`. */
export const garminActivityType = (typeKey?: string): ActivityType => {
  const sport = typeKey?.split("_").at(-1);
  if (sport === "cycling" || sport === "biking") return "cycling";
  return sport === "running" || sport === "hiking" || sport === "walking" ? sport : "unknown";
};

/** Not the error's message: it can repeat a header with the key or the token. */
const connectionFailed = (error: unknown): GarminError => {
  const { name, cause } = error as { name?: string; cause?: { code?: string } };
  return new GarminError("unexpected", `The connection to Garmin failed: ${cause?.code ?? name}.`);
};

const readText = async (response: Response): Promise<string> => {
  try {
    return await response.text();
  } catch (error) {
    throw connectionFailed(error);
  }
};

const readJson = async (response: Response): Promise<unknown> => {
  const text = await readText(response);
  try {
    return JSON.parse(text);
  } catch {
    // Not the error's message: it repeats the text.
    throw new GarminError("unexpected", "Garmin's answer is not JSON.");
  }
};

const readLimited = async (response: Response): Promise<Buffer> => {
  const chunks: Uint8Array[] = [];
  let size = 0;
  try {
    for await (const chunk of response.body ?? []) {
      size += chunk.length;
      if (size > config.maxUploadBytes) break;
      chunks.push(chunk);
    }
  } catch (error) {
    throw connectionFailed(error);
  }
  if (size > config.maxUploadBytes) throw new UserInputError("The download is too large.");
  return Buffer.concat(chunks);
};

/** Only an activity with a route has a start. The position itself is not kept. */
const toActivity = (item: unknown): GarminActivity => {
  const { activityId, activityName, activityType, startLatitude, startLongitude } = (item ?? {}) as Record<string, unknown>;
  const id = String(activityId);
  if (!/^\d+$/.test(id)) throw new GarminError("unexpected", "Garmin's list has an activity without a usable activityId.");
  const typeKey = (activityType as { typeKey?: unknown } | null | undefined)?.typeKey;
  return {
    id,
    ...(typeof activityName === "string" ? { name: activityName } : {}),
    ...(typeof typeKey === "string" ? { typeKey } : {}),
    hasRoute: typeof startLatitude === "number" && typeof startLongitude === "number"
  };
};

export class GarminPersonalClient {
  private token?: { value: string; fetchedAt: number };

  constructor(
    private readonly apiKey: string,
    private readonly fetchLike: FetchLike = (input, init) => fetch(input, init),
    private readonly now: () => number = Date.now
  ) {}

  /** The newest activity comes first. */
  async newest(limit: number): Promise<GarminActivity[]> {
    const list = await readJson(await this.request(`/activitylist-service/activities/search/activities?start=0&limit=${limit}`));
    if (!Array.isArray(list)) throw new GarminError("unexpected", "Garmin's answer is not a list of activities.");
    const activities = list.map(toActivity);
    // Otherwise a renamed field would look like activities without a route, and those are skipped for good.
    const missing = ["startLatitude", "startLongitude"].find((field) => list.every((item) => item[field] === undefined));
    if (list.length > 0 && missing) {
      throw new GarminError("unexpected", `No activity in Garmin's list has a ${missing}. Either all are indoors, or the field has a new name.`);
    }
    return activities;
  }

  /** The unpacked file. */
  async download(id: string): Promise<Buffer> {
    return firstTrackFile(await readLimited(await this.request(`/download-service/files/activity/${encodeURIComponent(id)}`)));
  }

  private async request(path: string): Promise<Response> {
    let response = await this.send(path, { headers: { Authorization: `Bearer ${await this.accessToken()}` } });
    if (response.status === 401) {
      this.token = undefined;
      response = await this.send(path, { headers: { Authorization: `Bearer ${await this.accessToken()}` } });
    }
    return this.successful(response, "a request");
  }

  private async accessToken(): Promise<string> {
    const time = this.now();
    if (this.token && time - this.token.fetchedAt < TOKEN_LIFETIME_MS) return this.token.value;
    const response = await this.send(TOKEN_PATH, { method: "POST", headers: { Authorization: `ApiKey ${this.apiKey}` } });
    if (response.status === 401 || response.status === 403) {
      throw new GarminError("key_rejected", "Garmin rejected GARMIN_PERSONAL_API_KEY. It may have expired.");
    }
    // The answer is the bare token as text: a JSON Web Token.
    const value = (await readText(this.successful(response, "the request for a token"))).trim();
    if (!/^[\w-]+\.[\w-]+\.[\w-]+$/.test(value)) {
      throw new GarminError("unexpected", "Garmin's answer to the request for a token is not a token.");
    }
    this.token = { value, fetchedAt: time };
    return value;
  }

  private successful(response: Response, what: string): Response {
    if (response.ok) return response;
    if (response.status === 429) {
      throw new GarminError("rate_limited", "Garmin asks for fewer requests.", this.retryAfterMs(response));
    }
    throw new GarminError("unexpected", `Garmin answered ${what} with status ${response.status}.`);
  }

  /** `Retry-After` holds seconds or a date. */
  private retryAfterMs(response: Response): number | undefined {
    const value = response.headers.get("Retry-After");
    if (!value) return undefined;
    const wait = /^\d+$/.test(value) ? Number(value) * 1_000 : Date.parse(value) - this.now();
    return wait > 0 ? wait : undefined;
  }

  private async send(path: string, init: RequestInit): Promise<Response> {
    try {
      return await this.fetchLike(`${BASE_URL}${path}`, { ...init, signal: AbortSignal.timeout(REQUEST_TIMEOUT_MS) });
    } catch (error) {
      throw connectionFailed(error);
    }
  }
}
