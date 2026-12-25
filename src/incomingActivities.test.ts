import { mkdtemp, readdir, rm } from "node:fs/promises";
import { tmpdir } from "node:os";
import path from "node:path";
import { afterEach, beforeEach, describe, expect, it, vi } from "vitest";
import type { Activity, ActivityImportResult, ActivityResult, PersistedActivity } from "./domain.js";
import { ActivityImportRejectedError, UserInputError } from "./errors.js";
import { GarminError } from "./garmin/errors.js";
import { processIncoming, type IncomingDependencies } from "./incomingActivities.js";
import type { IncomingActivity } from "./persistence/incomingActivityRepository.js";

// Invented: a short line across the open North Sea.
const gpx = ({ name = "", type = "", points = 3 } = {}): Buffer => Buffer.from(`<gpx><trk>${name && `<name>${name}</name>`}${
  type && `<type>${type}</type>`}<trkseg>${Array.from({ length: points }, (_, index) =>
  `<trkpt lat="${56 + index / 1000}" lon="3"><time>2026-05-10T08:0${index}:00Z</time></trkpt>`).join("")}</trkseg></trk></gpx>`);

const item = (externalId: string, details: IncomingActivity["details"] = {}): IncomingActivity =>
  ({ playerId: "player-1", externalId, details, attempts: 0 });
const result: ActivityResult = { collectibles: [], events: [] };

/** An inbox and an activity store in memory. */
const setup = (items: IncomingActivity[], file: (item: IncomingActivity) => Buffer = () => gpx()) => {
  const stored = new Map<string, PersistedActivity>();
  const claims: { playerId: string; activityId: string }[] = [];
  const inbox = {
    due: vi.fn(async (_limit: number) => items),
    imported: vi.fn(async ({ playerId }: IncomingActivity, activityId: string) => { claims.push({ playerId, activityId }); }),
    skipped: vi.fn(async (_item: IncomingActivity) => {}),
    retryLater: vi.fn(async (_item: IncomingActivity) => {}),
    claimAnnouncements: vi.fn(async () => claims.splice(0))
  };
  const activities = {
    getActivityByImportKey: vi.fn(async (_playerId: string, key: string) => stored.get(key)),
    persistCompletedActivity: vi.fn(
      async (_playerId: string, activity: Activity, _result: ActivityResult, key?: string): Promise<ActivityImportResult> => {
        const persisted = { id: activity.id } as PersistedActivity;
        stored.set(key!, persisted);
        return { activity: persisted, inserted: true };
      }
    ),
    getActivity: vi.fn(async (_playerId: string, id: string) => [...stored.values()].find((activity) => activity.id === id))
  };
  const announcer = { announce: vi.fn(async (_playerId: string, _activity: PersistedActivity) => {}) };
  const dependencies = {
    inbox, activities, announcer,
    processActivity: vi.fn(async (_activity: Activity) => result),
    fetchFile: vi.fn(async (wanted: IncomingActivity) => file(wanted))
  } satisfies IncomingDependencies;
  return { dependencies, inbox, activities, announcer, stored };
};

describe("processIncoming", () => {
  let folder: string;
  let log: ReturnType<typeof vi.spyOn>;

  beforeEach(async () => {
    folder = await mkdtemp(path.join(tmpdir(), "staza-incoming-test-"));
    vi.stubEnv("TMPDIR", folder);
    log = vi.spyOn(console, "error").mockImplementation(() => {});
  });

  afterEach(async () => {
    vi.unstubAllEnvs();
    vi.restoreAllMocks();
    await rm(folder, { recursive: true, force: true });
  });

  it("imports the file as an activity from Garmin and announces it", async () => {
    const { dependencies, inbox, activities, announcer, stored } = setup([item("1001")]);
    await processIncoming(dependencies);

    expect(inbox.due).toHaveBeenCalledWith(10);
    const [playerId, activity, places, key] = activities.persistCompletedActivity.mock.calls[0]!;
    expect([playerId, places, key]).toEqual(["player-1", result, "1001"]);
    expect(activity).toMatchObject({ source: "garmin", startedAt: Date.parse("2026-05-10T08:00:00Z") });
    expect(activity.route).toHaveLength(3);
    expect(inbox.imported).toHaveBeenCalledWith(item("1001"), activity.id);
    expect(announcer.announce.mock.calls).toEqual([["player-1", stored.get("1001")]]);
    expect(log).not.toHaveBeenCalled();
  });

  it.each([
    ["the file", "running", { activityType: "cycling" as const }, "running"],
    ["Garmin's list when the file does not say", "", { activityType: "walking" as const }, "walking"],
    ["nowhere", "", {}, "unknown"]
  ])("takes the sport from %s", async (_from, type, details, expected) => {
    const { dependencies, activities } = setup([item("1001", details)], () => gpx({ type }));
    await processIncoming(dependencies);

    expect(activities.persistCompletedActivity.mock.calls[0]![1].type).toBe(expected);
  });

  it.each([
    ["Garmin's list", { title: "Evening lap" }, "Evening lap"],
    ["the file when the list has none", {}, "From the file"],
    ["the file when the list has a blank one", { title: " " }, "From the file"]
  ])("takes the title from %s", async (_from, details, expected) => {
    const { dependencies, activities } = setup([item("1001", details)], () => gpx({ name: "From the file" }));
    await processIncoming(dependencies);

    expect(activities.persistCompletedActivity.mock.calls[0]![1].title).toBe(expected);
  });

  it("skips an activity without a route and one that is not accepted, without a notification", async () => {
    const { dependencies, inbox, activities, announcer } = setup(
      [item("1001"), item("1002")],
      ({ externalId }) => gpx({ points: externalId === "1001" ? 0 : 3 })
    );
    activities.persistCompletedActivity.mockRejectedValue(new ActivityImportRejectedError("duplicate_activity", "Already there."));
    await processIncoming(dependencies);

    expect(inbox.skipped.mock.calls).toEqual([[item("1001")], [item("1002")]]);
    expect(inbox.retryLater).not.toHaveBeenCalled();
    expect(inbox.imported).not.toHaveBeenCalled();
    expect(announcer.announce).not.toHaveBeenCalled();
    expect(log.mock.calls).toEqual([
      ["Garmin activity 1001 is skipped for good: no usable track file."],
      ["Garmin activity 1002 is skipped for good: duplicate_activity."]
    ]);
  });

  it("tries again later after any other error, goes on with the next, and logs no message", async () => {
    const { dependencies, inbox } = setup([item("1001"), item("1002")], ({ externalId }) => {
      if (externalId === "1001") throw Object.assign(new Error("secret content"), { code: "ECONNRESET" });
      return gpx();
    });
    await processIncoming(dependencies);

    expect(inbox.retryLater.mock.calls).toEqual([[item("1001")]]);
    expect(inbox.imported.mock.calls.map(([done]) => done.externalId)).toEqual(["1002"]);
    expect(log.mock.calls).toEqual([["Importing Garmin activity 1001 failed: ECONNRESET"]]);
  });

  it("logs why Garmin did not deliver a file", async () => {
    const { dependencies, inbox } = setup([item("1001")], () => { throw new GarminError("unexpected", "Garmin answered with status 404."); });
    await processIncoming(dependencies);

    expect(inbox.retryLater).toHaveBeenCalledTimes(1);
    expect(log.mock.calls).toEqual([["Importing Garmin activity 1001 failed: Garmin answered with status 404."]]);
  });

  it("logs that a file is skipped for good, without the message of the parser", async () => {
    const { dependencies, inbox } = setup([item("1001")], () => { throw new UserInputError("secret content"); });
    await processIncoming(dependencies);

    expect(inbox.skipped).toHaveBeenCalledTimes(1);
    expect(log.mock.calls).toEqual([["Garmin activity 1001 is skipped for good: no usable track file."]]);
  });

  it("goes on when the inbox cannot note a result", async () => {
    const { dependencies, inbox } = setup([item("1001"), item("1002")], ({ externalId }) => {
      if (externalId === "1001") throw new UserInputError("no route");
      return gpx();
    });
    inbox.skipped.mockRejectedValue(new Error("database gone"));
    await processIncoming(dependencies);

    expect(inbox.imported.mock.calls.map(([done]) => done.externalId)).toEqual(["1002"]);
    expect(log.mock.calls).toEqual([["Updating Garmin activity 1001 failed: Error"]]);
  });

  it("does not fetch an activity again that an earlier run has stored, and announces it", async () => {
    const { dependencies, activities, announcer, stored } = setup([item("1001")]);
    stored.set("1001", { id: "earlier" } as PersistedActivity);
    await processIncoming(dependencies);

    expect(activities.getActivityByImportKey).toHaveBeenCalledWith("player-1", "1001", "garmin");
    expect(dependencies.fetchFile).not.toHaveBeenCalled();
    expect(activities.persistCompletedActivity).not.toHaveBeenCalled();
    expect(announcer.announce.mock.calls).toEqual([["player-1", { id: "earlier" }]]);
  });

  it("imports without an announcer and drops the announcements", async () => {
    const { dependencies, inbox } = setup([item("1001")]);
    await processIncoming({ ...dependencies, announcer: undefined });

    expect(inbox.imported).toHaveBeenCalledTimes(1);
    expect(inbox.claimAnnouncements).toHaveBeenCalledTimes(1);
  });

  it("announces the others when one announcement fails", async () => {
    const { dependencies, announcer } = setup([item("1001"), item("1002")]);
    announcer.announce.mockRejectedValueOnce(new Error("secret content"));
    await expect(processIncoming(dependencies)).resolves.toBeUndefined();

    expect(announcer.announce).toHaveBeenCalledTimes(2);
    expect(log.mock.calls).toEqual([["Announcing an activity failed: Error"]]);
  });

  it("leaves no file behind, whether the import works or not", async () => {
    const seen: string[][] = [];
    const { dependencies, inbox } = setup([item("1001"), item("1002")], ({ externalId }) => gpx({ points: externalId === "1001" ? 0 : 3 }));
    dependencies.processActivity.mockImplementation(async () => { seen.push(await readdir(folder)); return result; });
    await processIncoming(dependencies);

    expect([inbox.skipped.mock.calls.length, inbox.imported.mock.calls.length]).toEqual([1, 1]);
    expect(seen).toEqual([[]]);
    expect(await readdir(folder)).toEqual([]);
  });
});
