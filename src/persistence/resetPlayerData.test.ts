import { randomUUID } from "node:crypto";
import { afterAll, beforeEach, describe, expect, it } from "vitest";
import { createDatabasePool } from "./database.js";
import { migrate } from "./migrate.js";
import { resetPlayerData } from "./resetPlayerData.js";

const databaseUrl = process.env.TEST_DATABASE_URL;
const describeReset = databaseUrl ? describe : describe.skip;
const pool = databaseUrl ? createDatabasePool(databaseUrl) : undefined;

const seed = async (email: string): Promise<{ userId: string; playerId: string }> => {
  const userId = randomUUID();
  const playerId = randomUUID();
  await pool!.query("INSERT INTO users (id, email, email_verified_at) VALUES ($1, $2, now())", [userId, email]);
  await pool!.query("INSERT INTO players (id, user_id, display_name) VALUES ($1, $2, $3)", [playerId, userId, email]);
  await pool!.query(
    `INSERT INTO activities (id, player_id, source_type, activity_type, started_at, collected_count, lit_lines, replay_snapshot)
     VALUES ($1, $2, 'fit', 'cycling', now(), 0, '{}', '{}')`,
    [`activity-${playerId}`, playerId]
  );
  await pool!.query(
    `INSERT INTO incoming_activities (player_id, source_type, external_id, status, activity_id)
     VALUES ($1, 'garmin', '1001', 'imported', $2), ($1, 'garmin', '1002', 'skipped', NULL)`,
    [playerId, `activity-${playerId}`]
  );
  return { userId, playerId };
};

describeReset("resetPlayerData", () => {
  beforeEach(async () => {
    await migrate(pool!);
    await pool!.query("TRUNCATE security_events, players, users CASCADE");
  });
  afterAll(async () => { await pool?.end(); });

  it("deletes the player's activities and inbox but keeps the login and other players", async () => {
    const mine = await seed("mine@example.test");
    const other = await seed("other@example.test");

    const result = await resetPlayerData(pool!, mine.playerId);

    expect(result.activities).toBe(1);
    expect((await pool!.query("SELECT 1 FROM activities WHERE player_id = $1", [mine.playerId])).rowCount).toBe(0);
    expect((await pool!.query("SELECT 1 FROM activities WHERE player_id = $1", [other.playerId])).rowCount).toBe(1);
    expect((await pool!.query("SELECT DISTINCT player_id FROM incoming_activities")).rows).toEqual([{ player_id: other.playerId }]);
    expect((await pool!.query("SELECT 1 FROM users WHERE id = $1", [mine.userId])).rowCount).toBe(1);
  });
});
