import { randomUUID } from "node:crypto";
import { afterAll, beforeEach, describe, expect, it } from "vitest";
import { deriveActivity } from "../activity.js";
import type { ActivityResult, ActivitySource, TrackPoint } from "../domain.js";
import { ActivityRepository } from "./activityRepository.js";
import { createDatabasePool } from "./database.js";
import { migrate } from "./migrate.js";

const databaseUrl = process.env.TEST_DATABASE_URL;
const describePersistence = databaseUrl ? describe : describe.skip;
const pool = databaseUrl ? createDatabasePool(databaseUrl) : undefined;
const activities = pool ? new ActivityRepository(pool) : undefined;
const playerId = "00000000-0000-4000-8000-000000000123";
const userId = "00000000-0000-4000-8000-000000000124";

const track = (startIso: string, latitudeShift = 0): TrackPoint[] => Array.from({ length: 60 }, (_, index) => ({
  latitude: 48.2 + index * 0.0005 + latitudeShift,
  longitude: 16.37 + index * 0.0003,
  timestampMs: Date.parse(startIso) + index * 10_000
}));
const activity = (startIso: string, source: ActivitySource = "fit", latitudeShift = 0) =>
  deriveActivity(randomUUID(), track(startIso, latitudeShift), source === "garmin" ? "cycling" : "unknown", {}, source);
const result = (): ActivityResult => ({ collectibles: [], events: [] });
const persist = (item: ReturnType<typeof activity>, key?: string) =>
  activities!.persistCompletedActivity(playerId, item, result(), key);
const activityCount = async (): Promise<number> =>
  (await pool!.query<{ count: number }>("SELECT count(*)::int AS count FROM activities WHERE player_id = $1", [playerId])).rows[0].count;

if (pool) {
  beforeEach(async () => {
    await migrate(pool!);
    await pool!.query("TRUNCATE activity_events, activities, sessions, players, users CASCADE");
    await pool!.query("INSERT INTO users (id, email) VALUES ($1, 'import@example.com')", [userId]);
    await pool!.query("INSERT INTO players (id, display_name, user_id, created_at) VALUES ($1, 'Import player', $2, '2026-05-08T00:00:00Z')", [playerId, userId]);
  });

  afterAll(async () => {
    await pool?.end();
  });
}

describePersistence("Activity import persistence", () => {
  it("rejects activities from before the account", async () => {
    for (const source of ["fit", "garmin"] as const) {
      await expect(persist(activity("2026-05-07T08:00:00Z", source), "2001"))
        .rejects.toMatchObject({ code: "before_journey_start", details: { journeyStartedAt: "2026-05-08T00:00:00.000Z" } });
    }
    await persist(activity("2026-05-10T08:00:00Z"));
    expect(await activityCount()).toBe(1);
  });

  it("skips the account cutoff for Garmin (not FIT) when the dev option is on", async () => {
    const dev = new ActivityRepository(pool!, true);
    for (let index = 0; index < 5; index += 1) {
      const item = activity(`2026-05-0${index + 1}T08:00:00Z`, "garmin", index * 0.05);
      await dev.persistCompletedActivity(playerId, item, result(), `300${index}`);
    }
    expect(await activityCount()).toBe(5);
    const fit = activity("2026-04-01T08:00:00Z");
    await expect(dev.persistCompletedActivity(playerId, fit, result()))
      .rejects.toMatchObject({ code: "before_journey_start" });
  });

  it("persists mountain-pass collectible events from Garmin", async () => {
    const item = activity("2026-05-10T08:00:00Z", "garmin");
    const submitted = result();
    const passId = "quaeldich:michaelsberg-kraichgau";
    submitted.collectibles = [{
      id: passId,
      name: "Michaelsberg (Kraichgau)",
      type: "mountain_pass",
      latitude: 49.08786,
      longitude: 8.56167,
      radiusMeters: 100
    }];
    submitted.events = [{
      sourceId: passId,
      type: "collectible_collected",
      collectible: { name: "Michaelsberg (Kraichgau)", type: "mountain_pass" },
      latitude: 49.08786,
      longitude: 8.56167,
      activityTimestamp: item.startedAt + 30_000
    }];

    await activities!.persistCompletedActivity(playerId, item, submitted, "5001");

    expect(await pool!.query(
      "SELECT collectible_type FROM activity_events WHERE source_id = $1",
      [passId]
    )).toMatchObject({ rows: [{ collectible_type: "mountain_pass" }] });
  });

  it("rejects a high-confidence cross-source duplicate and points to the existing activity", async () => {
    const fit = await persist(activity("2026-05-10T08:00:00Z"));
    await expect(persist(activity("2026-05-10T08:00:30Z", "garmin"), "3001"))
      .rejects.toMatchObject({ code: "duplicate_activity", details: { existingActivityId: fit.activity.id } });
    expect(await activityCount()).toBe(1);
  });

  it("returns the same Garmin activity once even when imported concurrently", async () => {
    const results = await Promise.all([
      persist(activity("2026-05-10T08:00:00Z", "garmin"), "4001"),
      persist(activity("2026-05-10T08:00:00Z", "garmin"), "4001")
    ]);
    expect(results.map((item) => item.inserted).sort()).toEqual([false, true]);
    expect(results[0].activity.id).toBe(results[1].activity.id);
    expect(await activityCount()).toBe(1);
    expect((await activities!.getActivityByImportKey(playerId, "4001", "garmin"))?.id).toBe(results[0].activity.id);
    expect(await activities!.getActivityByImportKey(playerId, "4001", "fit")).toBeUndefined();
  });
});
