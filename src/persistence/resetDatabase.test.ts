import { afterAll, describe, expect, it } from "vitest";
import { createDatabasePool } from "./database.js";
import { migrate } from "./migrate.js";
import { resetDatabase } from "./resetDatabase.js";

const databaseUrl = process.env.TEST_DATABASE_URL;
const describePersistence = databaseUrl ? describe : describe.skip;
const pool = databaseUrl ? createDatabasePool(databaseUrl) : undefined;

describePersistence("resetDatabase", () => {
  afterAll(async () => { await pool?.end(); });

  it("replaces a database of the former game and keeps only the imported places", async () => {
    await pool!.query(`
      DROP SCHEMA public CASCADE; CREATE SCHEMA public;
      CREATE TABLE schema_migrations (id TEXT PRIMARY KEY, applied_at TIMESTAMPTZ NOT NULL DEFAULT now());
      INSERT INTO schema_migrations (id) VALUES ('001_initial_player_activities');
      CREATE TABLE players (id UUID PRIMARY KEY, total_xp INTEGER);
      INSERT INTO players VALUES ('00000000-0000-4000-8000-000000000001', 500);
      CREATE TABLE collectibles (
        id TEXT PRIMARY KEY, name TEXT, collectible_type TEXT, primary_category TEXT, latitude DOUBLE PRECISION, longitude DOUBLE PRECISION,
        radius_meters DOUBLE PRECISION, value INTEGER, elevation_m DOUBLE PRECISION, description TEXT, status TEXT, tags TEXT[],
        source_type TEXT, source_external_id TEXT, source_url TEXT, source_attribution TEXT, wikidata_qid TEXT, wikipedia_reference TEXT,
        enrichment_metadata JSONB, created_at TIMESTAMPTZ DEFAULT now(), updated_at TIMESTAMPTZ DEFAULT now());
      INSERT INTO collectibles (id, name, collectible_type, primary_category, latitude, longitude, radius_meters, value, status, tags) VALUES
        ('pass', 'Pass', 'mountain_pass', 'mountain_pass', 47, 11, 100, 300, 'published', '{alps}'),
        ('coin', 'Coin', 'coin', NULL, 47, 11, 100, 10, 'published', '{}');
    `);
    await expect(migrate(pool!)).rejects.toThrow("npm run reset:database");
    expect((await pool!.query("SELECT 1 FROM players")).rowCount).toBe(1);

    expect(await resetDatabase(pool!)).toBe(1);

    expect((await pool!.query("SELECT id, tags FROM collectibles")).rows).toEqual([{ id: "pass", tags: ["alps"] }]);
    expect((await pool!.query("SELECT 1 FROM players")).rowCount).toBe(0);
    await migrate(pool!);
  });
});
