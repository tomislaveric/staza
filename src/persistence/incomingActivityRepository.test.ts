import { afterAll, beforeEach, describe, expect, it } from "vitest";
import { createDatabasePool } from "./database.js";
import { IncomingActivityRepository } from "./incomingActivityRepository.js";
import { migrate } from "./migrate.js";

const databaseUrl = process.env.TEST_DATABASE_URL;
const describePersistence = databaseUrl ? describe : describe.skip;
const pool = databaseUrl ? createDatabasePool(databaseUrl) : undefined;
const inbox = pool ? new IncomingActivityRepository(pool) : undefined;
const playerId = "00000000-0000-4000-8000-000000000201";
const otherId = "00000000-0000-4000-8000-000000000202";

const waiting = (externalId: string) => ({ externalId, details: {}, status: "waiting" as const });
const row = async (externalId: string) => (await pool!.query(
  `SELECT status, attempts, activity_id, announced_at,
          round(extract(epoch FROM next_attempt_at - now()) / 60)::int AS minutes
   FROM incoming_activities WHERE player_id = $1 AND external_id = $2`,
  [playerId, externalId]
)).rows[0];
const storeActivity = (id: string, player = playerId) => pool!.query(
  `INSERT INTO activities (id, player_id, source_type, activity_type, started_at, collected_count, lit_lines, replay_snapshot)
   VALUES ($1, $2, 'garmin', 'cycling', now(), 0, '{}', '{}')`,
  [id, player]
);

describePersistence("IncomingActivityRepository", () => {
  beforeEach(async () => {
    await migrate(pool!);
    await pool!.query("TRUNCATE incoming_activities, activities, players, users CASCADE");
    await pool!.query("INSERT INTO players (id, display_name) VALUES ($1, 'Rider'), ($2, 'Other')", [playerId, otherId]);
  });

  afterAll(async () => {
    await pool?.end();
  });

  it("knows whether a player has ever had something in the inbox", async () => {
    await inbox!.add(playerId, []);
    expect(await inbox!.hasAny(playerId)).toBe(false);
    await inbox!.add(playerId, [{ ...waiting("1001"), status: "skipped" }]);

    expect(await inbox!.hasAny(playerId)).toBe(true);
    expect(await inbox!.hasAny(otherId)).toBe(false);
  });

  it("hands out waiting activities with their details, the oldest Garmin id first", async () => {
    const details = { title: 'Lunch "Ride" \\ {1,2}', activityType: "cycling" as const };
    await inbox!.add(playerId, [waiting("1000"), { ...waiting("999"), details }, { ...waiting("998"), status: "skipped" }]);

    expect(await inbox!.due(10)).toEqual([
      { playerId, externalId: "999", details, attempts: 0 },
      { playerId, externalId: "1000", details: {}, attempts: 0 }
    ]);
    expect((await inbox!.due(1)).map((item) => item.externalId)).toEqual(["999"]);
  });

  it("adds a repeated id once and keeps its status", async () => {
    await inbox!.add(playerId, [{ ...waiting("1001"), status: "skipped" }]);
    await inbox!.add(playerId, [{ ...waiting("1001"), details: { title: "Again" } }, waiting("1002"), waiting("1002")]);

    expect((await pool!.query("SELECT external_id, status, details FROM incoming_activities ORDER BY external_id")).rows).toEqual([
      { external_id: "1001", status: "skipped", details: {} },
      { external_id: "1002", status: "waiting", details: {} }
    ]);
  });

  it("waits longer after every failure and gives up after the fifth", async () => {
    await inbox!.add(playerId, [waiting("1001")]);
    for (const [index, minutes] of [5, 30, 120, 720].entries()) {
      const [item] = await inbox!.due(10);
      expect(item!.attempts).toBe(index);
      await inbox!.retryLater(item!);
      expect(await row("1001")).toMatchObject({ status: "waiting", attempts: index + 1, minutes });
      expect(await inbox!.due(10)).toEqual([]);
      await pool!.query("UPDATE incoming_activities SET next_attempt_at = now()");
    }
    await inbox!.retryLater((await inbox!.due(10))[0]!);

    expect(await row("1001")).toMatchObject({ status: "failed", attempts: 5 });
    await pool!.query("UPDATE incoming_activities SET next_attempt_at = now()");
    expect(await inbox!.due(10)).toEqual([]);
  });

  it("claims an imported activity once, also when asked twice at the same time", async () => {
    await inbox!.add(playerId, [waiting("1001"), waiting("1002"), waiting("1003")]);
    const [first, second] = await inbox!.due(10);
    await storeActivity("activity-1");
    await inbox!.imported(first!, "activity-1");
    await inbox!.skipped(second!);
    const claims = await Promise.all([inbox!.claimAnnouncements(), inbox!.claimAnnouncements()]);

    expect(claims.flat()).toEqual([{ playerId, activityId: "activity-1" }]);
    expect((await row("1001")).announced_at).not.toBeNull();
    expect(await inbox!.claimAnnouncements()).toEqual([]);
    expect((await inbox!.due(10)).map((item) => item.externalId)).toEqual(["1003"]);
  });

  it("does not claim an activity that was deleted meanwhile", async () => {
    await inbox!.add(playerId, [waiting("1001")]);
    await storeActivity("activity-1");
    await inbox!.imported((await inbox!.due(1))[0]!, "activity-1");
    await pool!.query("DELETE FROM activities");

    expect(await inbox!.claimAnnouncements()).toEqual([]);
  });

  it("leaves a finished item alone when a second server is late", async () => {
    await inbox!.add(playerId, [waiting("1001")]);
    const [item] = await inbox!.due(1);
    await storeActivity("activity-1");
    await inbox!.imported(item!, "activity-1");
    await inbox!.retryLater({ ...item!, attempts: 4 });
    await inbox!.skipped(item!);

    expect(await row("1001")).toMatchObject({ status: "imported", attempts: 0, activity_id: "activity-1" });
  });
});
