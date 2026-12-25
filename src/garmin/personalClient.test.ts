import { afterEach, describe, expect, it, vi } from "vitest";
import { UserInputError } from "../errors.js";
import { GarminError } from "./errors.js";
import { garminActivityType, GarminPersonalClient } from "./personalClient.js";
import { testZip } from "./testZip.js";

// Also keeps a local .env out of this test.
vi.mock("../config.js", () => ({ config: { maxUploadBytes: 1_000 } }));

const KEY = "invented-key";
const BASE = "https://personal.connectapi.garmin.com";
const TOKEN_URL = `${BASE}/personalapitoken-service/personal-api/personal-api-key/token`;
const LIST_URL = `${BASE}/activitylist-service/activities/search/activities?start=0&limit=20`;
const HOUR = 3_600_000;

const json = (body: unknown, status = 200, headers: Record<string, string> = {}): Response =>
  new Response(JSON.stringify(body), { status, headers });
// Garmin answers with the bare token as text.
const jwt = (number: number): string => `invented-header.payload_${number}.signature`;
// Invented: a place in the open North Sea.
const ride = { activityId: 1001, activityName: "Ride", activityType: { typeKey: "road_biking" }, startLatitude: 56.25, startLongitude: 3.75 };

/** Garmin with a new token for every token request; `answer` serves everything else. */
const setup = (answer: (url: string) => Response | Promise<Response> = () => json([]), token?: () => Response) => {
  let tokens = 0;
  const clock = { now: 0 };
  const fetchLike = vi.fn(async (url: string, _init?: RequestInit) =>
    url === TOKEN_URL ? token?.() ?? new Response(jwt(++tokens)) : answer(url));
  const authorizations = () => fetchLike.mock.calls.map(([, init]) => new Headers(init?.headers).get("Authorization"));
  return { client: new GarminPersonalClient(KEY, fetchLike, () => clock.now), fetchLike, authorizations, clock };
};

const failure = async (work: Promise<unknown>): Promise<GarminError> => {
  const error = await work.then(() => undefined, (caught: unknown) => caught);
  expect(error).toBeInstanceOf(GarminError);
  expect(`${(error as Error).stack} ${JSON.stringify(error)} ${(error as Error).cause}`).not.toContain(KEY);
  return error as GarminError;
};

afterEach(() => vi.restoreAllMocks());

describe("GarminPersonalClient", () => {
  it("fetches a token with the key, then the list with the token", async () => {
    const { client, fetchLike, authorizations } = setup(() => json([
      ride, { activityId: 1000, activityType: { typeKey: "hiit" } }, { ...ride, activityId: 999, startLongitude: null }
    ]));
    expect(await client.newest(20)).toEqual([
      { id: "1001", name: "Ride", typeKey: "road_biking", hasRoute: true },
      { id: "1000", typeKey: "hiit", hasRoute: false },
      { id: "999", name: "Ride", typeKey: "road_biking", hasRoute: false }
    ]);
    expect(fetchLike.mock.calls.map(([url, init]) => [init?.method ?? "GET", url])).toEqual([["POST", TOKEN_URL], ["GET", LIST_URL]]);
    expect(authorizations()).toEqual([`ApiKey ${KEY}`, `Bearer ${jwt(1)}`]);
  });

  it("uses a token for 23 hours", async () => {
    const { client, authorizations, clock } = setup();
    await client.newest(20);
    clock.now = 23 * HOUR - 1;
    await client.newest(20);
    clock.now = 23 * HOUR;
    await client.newest(20);
    expect(authorizations()).toEqual([`ApiKey ${KEY}`, `Bearer ${jwt(1)}`, `Bearer ${jwt(1)}`, `ApiKey ${KEY}`, `Bearer ${jwt(2)}`]);
  });

  it("fetches one new token after a 401 and tries once more", async () => {
    const answers = [json({}, 401), json([ride])];
    const { client, authorizations } = setup(() => answers.shift()!);
    expect(await client.newest(20)).toHaveLength(1);
    expect(authorizations()).toEqual([`ApiKey ${KEY}`, `Bearer ${jwt(1)}`, `ApiKey ${KEY}`, `Bearer ${jwt(2)}`]);
  });

  it("gives up after the second 401", async () => {
    const { client, fetchLike } = setup(() => json({}, 401));
    expect(await failure(client.newest(20))).toMatchObject({ code: "unexpected", message: expect.stringContaining("401") });
    expect(fetchLike).toHaveBeenCalledTimes(4);
  });

  it.each([401, 403])("reports a %i for the token as a rejected key", async (status) => {
    const { client, fetchLike } = setup(undefined, () => json({}, status));
    expect(await failure(client.newest(20))).toMatchObject({ code: "key_rejected" });
    expect(fetchLike).toHaveBeenCalledTimes(1);
  });

  it("reports a 429 with the wait that Garmin asks for", async () => {
    const limited = (value?: string) => setup(() => json({}, 429, value ? { "Retry-After": value } : {})).client.newest(20);
    expect(await failure(limited("120"))).toMatchObject({ code: "rate_limited", retryAfterMs: 120_000 });
    expect(await failure(limited("Thu, 01 Jan 1970 00:05:00 GMT"))).toMatchObject({ code: "rate_limited", retryAfterMs: 300_000 });
    expect((await failure(limited())).retryAfterMs).toBeUndefined();
    expect((await failure(limited("soon"))).retryAfterMs).toBeUndefined();
    const token = setup(undefined, () => json({}, 429, { "Retry-After": "60" })).client.newest(20);
    expect(await failure(token)).toMatchObject({ code: "rate_limited", retryAfterMs: 60_000 });
  });

  it("ignores white space around the token", async () => {
    const { client, authorizations } = setup(undefined, () => new Response(`${jwt(7)}\n`));
    await client.newest(20);
    expect(authorizations()).toEqual([`ApiKey ${KEY}`, `Bearer ${jwt(7)}`]);
  });

  it.each([
    ["a web page", "<html>hidden</html>"], ["JSON", JSON.stringify({ access_token: jwt(1) })], ["a quoted token", `"${jwt(1)}"`],
    ["two parts", "hidden.hidden"], ["four parts", "hidden.a.b.c"], ["an empty part", "hidden..a"], ["two lines", `${jwt(1)}\nhidden`], ["nothing", ""]
  ])("does not take %s for a token, nor repeat it", async (_what, body) => {
    const { client, fetchLike } = setup(undefined, () => new Response(body));
    const error = await failure(client.newest(20));
    expect(error).toMatchObject({ code: "unexpected", message: expect.stringContaining("token") });
    expect(error.message).not.toMatch(/hidden|invented/);
    expect(fetchLike).toHaveBeenCalledTimes(1);
  });

  it("reports a list that it does not understand", async () => {
    for (const body of [{ activities: [] }, [{ ...ride, activityId: undefined }], [{ ...ride, activityId: "../1" }], [null]]) {
      const error = await failure(setup(() => json(body)).client.newest(20));
      expect(error.code).toBe("unexpected");
      expect(error.message).not.toMatch(/56|3\.75|Ride/);
    }
  });

  it.each(["startLatitude", "startLongitude"])("reports a list in which no activity has a %s", async (field) => {
    const { client } = setup(() => json([{ ...ride, [field]: undefined }, { activityId: 1000 }]));
    const error = await failure(client.newest(20));
    expect(error).toMatchObject({ code: "unexpected", message: expect.stringContaining(field) });
    expect(error.message).not.toMatch(/56|3\.75|Ride/);
  });

  it("reports a failed connection without repeating what was sent", async () => {
    const { client } = setup(() => { throw new TypeError(`bad header ${KEY}`, { cause: Object.assign(new Error(KEY), { code: "ECONNRESET" }) }); });
    expect(await failure(client.newest(20))).toMatchObject({ code: "unexpected", message: expect.stringContaining("ECONNRESET") });
    expect(await failure(setup(() => json({}, 503)).client.newest(20))).toMatchObject({ code: "unexpected", message: expect.stringContaining("503") });
  });

  it("gives every request 15 seconds", async () => {
    const abort = new AbortController();
    const timeout = vi.spyOn(AbortSignal, "timeout").mockReturnValue(abort.signal);
    const { client, fetchLike } = setup(() => new Promise(() => {}));
    fetchLike.mockImplementation((_url, init) => new Promise((_resolve, reject) => {
      init!.signal!.addEventListener("abort", () => reject(init!.signal!.reason));
    }));
    const error = failure(client.newest(20));
    abort.abort(new DOMException("too slow", "TimeoutError"));
    expect(await error).toMatchObject({ code: "unexpected", message: expect.stringContaining("TimeoutError") });
    expect(timeout).toHaveBeenCalledWith(15_000);
  });

  it("downloads and unpacks a file", async () => {
    const content = Buffer.from("track");
    const { client, fetchLike } = setup(() => new Response(new Uint8Array(testZip([{ name: "1001.fit", content }]))));
    expect(await client.download("1001")).toEqual(content);
    expect(fetchLike).toHaveBeenLastCalledWith(`${BASE}/download-service/files/activity/1001`, expect.anything());
  });

  it("stops a download that is too large", async () => {
    let sent = 0;
    const endless = new ReadableStream<Uint8Array>({ pull: (controller) => { sent += 1; controller.enqueue(new Uint8Array(400)); } });
    await expect(setup(() => new Response(endless)).client.download("1001")).rejects.toBeInstanceOf(UserInputError);
    expect(sent).toBeLessThan(10);
  });

  it("reports a download that breaks off as a problem that can pass", async () => {
    const broken = new ReadableStream<Uint8Array>({ pull: (controller) => controller.error(new TypeError("terminated")) });
    expect(await failure(setup(() => new Response(broken)).client.download("1001"))).toMatchObject({ code: "unexpected" });
    expect(await failure(setup(() => json({}, 404)).client.download("1001"))).toMatchObject({ code: "unexpected" });
    expect(await failure(setup(() => new Response(null)).client.download("1001"))).toMatchObject({ code: "unexpected" });
  });
});

describe("garminActivityType", () => {
  it.each([
    ["road_biking", "cycling"], ["cycling", "cycling"], ["gravel_cycling", "cycling"], ["mountain_biking", "cycling"],
    ["trail_running", "running"], ["running", "running"], ["hiking", "hiking"], ["walking", "walking"],
    ["open_water_swimming", "unknown"], ["", "unknown"], [undefined, "unknown"]
  ])("maps %s to %s", (typeKey, type) => {
    expect(garminActivityType(typeKey)).toBe(type);
  });
});
