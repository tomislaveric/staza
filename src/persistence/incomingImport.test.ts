import { afterAll, beforeEach, describe, expect, it, vi } from "vitest";
import type { PersistedActivity } from "../domain.js";
import { deriveActivity } from "../activity.js";
import { processIncoming } from "../incomingActivities.js";
import { ActivityRepository } from "./activityRepository.js";
import { createDatabasePool } from "./database.js";
import { IncomingActivityRepository } from "./incomingActivityRepository.js";
import { migrate } from "./migrate.js";

const databaseUrl = process.env.TEST_DATABASE_URL;
const describePersistence = databaseUrl ? describe : describe.skip;
const pool = databaseUrl ? createDatabasePool(databaseUrl) : undefined;
const inbox = pool ? new IncomingActivityRepository(pool) : undefined;
const activities = pool ? new ActivityRepository(pool) : undefined;
const playerId = "00000000-0000-4000-8000-000000000203";

// Invented: a straight line across the open North Sea.
const start = Date.parse("2026-05-10T08:00:00Z");
const route = Array.from({ length: 30 }, (_, index) => ({
  latitude: 56 + index * 0.001, longitude: 3, timestampMs: start + index * 10_000
}));
const gpx = Buffer.from(`<gpx><trk><name>Sea</name><type>cycling</type><trkseg>${route.map((point) =>
  `<trkpt lat="${point.latitude}" lon="${point.longitude}"><time>${new Date(point.timestampMs).toISOString()}</time></trkpt>`
).join("")}</trkseg></trk></gpx>`);

const announcer = () => ({ announce: vi.fn(async (_playerId: string, _activity: PersistedActivity) => {}) });
const dependencies = () => ({
  inbox: inbox!,
  activities: activities!,
  processActivity: async () => ({ collectibles: [], events: [] }),
  fetchFile: async () => gpx
});
const add = (externalId = "1001") => inbox!.add(playerId, [{ externalId, details: {}, status: "waiting" }]);
const activityCount = async () => (await pool!.query("SELECT id FROM activities")).rowCount;
const status = async () => (await pool!.query("SELECT status FROM incoming_activities")).rows.map((row) => row.status);

describePersistence("processIncoming with the database", () => {
  beforeEach(async () => {
    await migrate(pool!);
    await pool!.query("TRUNCATE incoming_activities, activity_events, activities, players, users CASCADE");
    await pool!.query("INSERT INTO players (id, display_name, created_at) VALUES ($1, 'Rider', '2026-05-01')", [playerId]);
  });

  afterAll(async () => {
    await pool?.end();
  });

  it("stores the activity under its Garmin id and announces it once", async () => {
    await add();
    const push = announcer();
    await processIncoming({ ...dependencies(), announcer: push });
    await processIncoming({ ...dependencies(), announcer: push });

    const stored = await activities!.getActivityByImportKey(playerId, "1001", "garmin");
    expect(stored).toMatchObject({ type: "cycling", title: "Sea" });
    expect(push.announce.mock.calls).toEqual([[playerId, stored]]);
    expect(await status()).toEqual(["imported"]);
  });

  it("continues after a crash between storing the activity and marking it as imported", async () => {
    await add();
    await activities!.persistCompletedActivity(
      playerId, deriveActivity("earlier", route, "cycling", {}, "garmin"), { collectibles: [], events: [] }, "1001"
    );
    const push = announcer();
    await processIncoming({ ...dependencies(), announcer: push });

    expect(await activityCount()).toBe(1);
    expect(push.announce.mock.calls.map(([player, activity]) => [player, activity.id])).toEqual([[playerId, "earlier"]]);
    expect(await status()).toEqual(["imported"]);
  });

  it("announces after a crash between import and announcement", async () => {
    await add();
    const crash = Object.assign(Object.create(inbox!) as IncomingActivityRepository, {
      claimAnnouncements: async () => { throw new Error("crash"); }
    });
    await expect(processIncoming({ ...dependencies(), inbox: crash })).rejects.toThrow("crash");
    const push = announcer();
    await processIncoming({ ...dependencies(), announcer: push });

    expect(push.announce).toHaveBeenCalledTimes(1);
  });

  it("announces nothing old when push is switched on later", async () => {
    await add();
    await processIncoming(dependencies());
    const push = announcer();
    await processIncoming({ ...dependencies(), announcer: push });

    expect(await status()).toEqual(["imported"]);
    expect(push.announce).not.toHaveBeenCalled();
  });

  it.each(["fit", "strava"])("skips a ride that is already there from %s, without a notification", async (source) => {
    await activities!.persistCompletedActivity(
      playerId, deriveActivity("earlier", route, "cycling", {}, "fit"), { collectibles: [], events: [] }, "other-key"
    );
    // Activities from the time of the Strava import are still there.
    await pool!.query("UPDATE activities SET source_type = $1", [source]);
    await add();
    const push = announcer();
    await processIncoming({ ...dependencies(), announcer: push });

    expect(await activityCount()).toBe(1);
    expect(await status()).toEqual(["skipped"]);
    expect(push.announce).not.toHaveBeenCalled();
  });

  it("takes activities older than the account only on dev stages", async () => {
    await pool!.query("UPDATE players SET created_at = '2026-06-01'");
    await add("1001");
    await processIncoming(dependencies());
    expect(await status()).toEqual(["skipped"]);

    await pool!.query("DELETE FROM incoming_activities");
    await add("1001");
    await processIncoming({ ...dependencies(), activities: new ActivityRepository(pool!, true) });
    expect(await status()).toEqual(["imported"]);
  });
});
