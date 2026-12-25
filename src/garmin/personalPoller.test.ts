import { afterEach, beforeEach, describe, expect, it, vi } from "vitest";
import type { IncomingDetails } from "../persistence/incomingActivityRepository.js";
import { GarminError } from "./errors.js";
import type { GarminActivity } from "./personalClient.js";
import { pollGarmin, ProblemLog, startGarminLoop } from "./personalPoller.js";

// Also keeps a local .env out of this test.
vi.mock("../config.js", () => ({ config: { maxUploadBytes: 1_000 } }));

const MINUTE = 60_000;
const INTERVAL = 5 * MINUTE;

const activity = (id: string, hasRoute = true): GarminActivity => ({ id, name: `Ride ${id}`, typeKey: "road_biking", hasRoute });
let log: ReturnType<typeof vi.spyOn>;

beforeEach(() => { log = vi.spyOn(console, "error").mockImplementation(() => {}); });
afterEach(() => vi.restoreAllMocks());

const setup = () => {
  const rows = new Map<string, { status: string; details: IncomingDetails }>();
  const client = { newest: vi.fn(async (_limit: number): Promise<GarminActivity[]> => []) };
  const inbox = {
    hasAny: vi.fn(async (_playerId: string) => rows.size > 0),
    add: vi.fn(async (_playerId: string, items: { externalId: string; details: IncomingDetails; status: string }[]) => {
      for (const { externalId, ...row } of items) if (!rows.has(externalId)) rows.set(externalId, row);
    })
  };
  const findPlayerId = vi.fn(async (): Promise<string | undefined> => "player-1");
  const dependencies = { client, inbox, findPlayerId, intervalMs: INTERVAL, problems: new ProblemLog() };
  const statuses = () => Object.fromEntries([...rows].map(([id, { status }]) => [id, status]));
  return { dependencies, client, inbox, findPlayerId, rows, statuses };
};

describe("pollGarmin", () => {
  it("lets only the newest activity with a route in at first contact", async () => {
    const { dependencies, client, inbox, rows, statuses } = setup();
    client.newest.mockResolvedValue([activity("4", false), activity("3"), activity("2"), activity("1", false)]);
    expect(await pollGarmin(dependencies)).toBe(INTERVAL);
    expect(inbox.add).toHaveBeenCalledWith("player-1", expect.anything());
    expect(statuses()).toEqual({ 4: "skipped", 3: "waiting", 2: "skipped", 1: "skipped" });
    expect(rows.get("3")!.details).toEqual({ title: "Ride 3", activityType: "cycling" });
    // Never used, so not kept.
    for (const id of ["4", "2", "1"]) expect(rows.get(id)!.details).toEqual({});
  });

  it("lets every new activity with a route in later", async () => {
    const { dependencies, client, statuses } = setup();
    client.newest.mockResolvedValueOnce([activity("1")]);
    await pollGarmin(dependencies);
    client.newest.mockResolvedValueOnce([activity("4"), activity("3", false), activity("2"), activity("1")]);
    await pollGarmin(dependencies);
    expect(statuses()).toEqual({ 1: "waiting", 2: "waiting", 3: "skipped", 4: "waiting" });
  });

  it("looks further back at first contact, so that a deletion does not bring up an older one as new", async () => {
    const { dependencies, client } = setup();
    client.newest.mockResolvedValue([activity("1")]);
    await pollGarmin(dependencies);
    await pollGarmin(dependencies);
    expect(client.newest.mock.calls).toEqual([[100], [20]]);
  });

  it("still has its first contact ahead after an empty account", async () => {
    const { dependencies, client, statuses } = setup();
    await pollGarmin(dependencies);
    client.newest.mockResolvedValueOnce([activity("2"), activity("1")]);
    await pollGarmin(dependencies);
    expect(statuses()).toEqual({ 2: "waiting", 1: "skipped" });
  });

  it.each([
    ["the wait Garmin asks for", new GarminError("rate_limited", "Slow down.", 7 * MINUTE), 7 * MINUTE],
    ["30 minutes for a 429 without a wait", new GarminError("rate_limited", "Slow down."), 30 * MINUTE],
    ["an hour for a rejected key", new GarminError("key_rejected", "No."), 60 * MINUTE],
    ["the interval for anything else", new GarminError("unexpected", "What?"), INTERVAL]
  ])("waits %s", async (_what, error, wait) => {
    const { dependencies, client, inbox } = setup();
    client.newest.mockRejectedValue(error);
    expect(await pollGarmin(dependencies)).toBe(wait);
    expect(inbox.add).not.toHaveBeenCalled();
  });

  it("logs the same problem once until it is solved", async () => {
    const { dependencies, client } = setup();
    const rejected = new GarminError("key_rejected", "Garmin rejected the key.");
    client.newest.mockRejectedValue(rejected);
    await pollGarmin(dependencies);
    await pollGarmin(dependencies);
    expect(log.mock.calls).toEqual([[expect.stringContaining("Garmin rejected the key.")]]);

    client.newest.mockRejectedValueOnce(new GarminError("unexpected", "Something else."));
    await pollGarmin(dependencies);
    expect(log).toHaveBeenCalledTimes(2);

    client.newest.mockResolvedValueOnce([]);
    await pollGarmin(dependencies);
    await pollGarmin(dependencies);
    expect(log).toHaveBeenCalledTimes(3);
  });

  it("says once that no account has the email, and asks Garmin nothing", async () => {
    const { dependencies, client, findPlayerId } = setup();
    findPlayerId.mockResolvedValue(undefined);
    expect(await pollGarmin(dependencies)).toBe(INTERVAL);
    await pollGarmin(dependencies);
    expect(client.newest).not.toHaveBeenCalled();
    expect(log.mock.calls).toEqual([[expect.stringContaining("GARMIN_PERSONAL_PLAYER_EMAIL")]]);
  });

  it("passes on a problem of the database", async () => {
    const { dependencies, inbox } = setup();
    inbox.hasAny.mockRejectedValue(new Error("database"));
    await expect(pollGarmin(dependencies)).rejects.toThrow("database");
  });
});

describe("startGarminLoop", () => {
  beforeEach(() => { vi.useFakeTimers(); });
  afterEach(() => {
    vi.clearAllTimers();
    vi.useRealTimers();
  });

  it("asks when it is time and works through the inbox every minute", async () => {
    const order: string[] = [];
    const poll = vi.fn(async () => { order.push("poll"); return 60 * MINUTE; });
    const work = vi.fn(async () => { order.push("work"); });
    startGarminLoop(poll, work);
    await vi.advanceTimersByTimeAsync(0);
    expect(order).toEqual(["poll", "work"]);
    await vi.advanceTimersByTimeAsync(59 * MINUTE);
    expect(poll).toHaveBeenCalledTimes(1);
    expect(work).toHaveBeenCalledTimes(60);
    await vi.advanceTimersByTimeAsync(MINUTE);
    expect(poll).toHaveBeenCalledTimes(2);
  });

  it("starts the next round only after the last has ended", async () => {
    let finish = () => {};
    const work = vi.fn(() => new Promise<void>((resolve) => { finish = resolve; }));
    startGarminLoop(async () => MINUTE, work);
    await vi.advanceTimersByTimeAsync(10 * MINUTE);
    expect(work).toHaveBeenCalledTimes(1);
    finish();
    await vi.advanceTimersByTimeAsync(MINUTE);
    expect(work).toHaveBeenCalledTimes(2);
  });

  it("carries on after failures and logs only their code or name", async () => {
    const poll = vi.fn(async (): Promise<number> => { throw Object.assign(new Error("secret"), { code: "ECONNREFUSED" }); });
    const work = vi.fn(async () => { throw new TypeError("secret"); });
    startGarminLoop(poll, work);
    await vi.advanceTimersByTimeAsync(MINUTE);
    expect(poll).toHaveBeenCalledTimes(2);
    expect(work).toHaveBeenCalledTimes(2);
    const lines = log.mock.calls.flat().join("\n");
    expect(lines).toContain("ECONNREFUSED");
    expect(lines).toContain("TypeError");
    expect(lines).not.toContain("secret");
  });

  it("does not keep the process alive", async () => {
    vi.useRealTimers();
    const timer = vi.spyOn(globalThis, "setTimeout");
    startGarminLoop(async () => MINUTE, async () => {});
    await vi.waitFor(() => expect(timer.mock.results.some(({ value }) => !(value as NodeJS.Timeout).hasRef())).toBe(true));
  });
});
