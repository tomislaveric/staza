import type { Pool } from "pg";
import { config } from "../config.js";
import { createDatabasePool } from "./database.js";
import { applyMigrations } from "./migrate.js";

const PLACE_COLUMNS =
  "id, name, collectible_type, primary_category, latitude, longitude, radius_meters, elevation_m, description, status, tags, " +
  "source_type, source_external_id, source_url, source_attribution, wikidata_qid, wikipedia_reference, enrichment_metadata, " +
  "created_at, updated_at";

/**
 * Starts the database over: every account and activity is gone. Only the imported places stay,
 * because importing them again takes hours. Returns how many.
 */
export const resetDatabase = async (pool: Pool): Promise<number> => {
  const client = await pool.connect();
  try {
    await client.query("BEGIN");
    const hasPlaces = (await client.query("SELECT to_regclass('public.collectibles') IS NOT NULL AS found")).rows[0].found as boolean;
    if (hasPlaces) {
      await client.query(
        `CREATE TEMP TABLE kept_places ON COMMIT DROP AS
         SELECT ${PLACE_COLUMNS} FROM public.collectibles WHERE collectible_type IN ('landmark', 'mountain_pass')`
      );
    }
    await client.query("DROP SCHEMA public CASCADE; CREATE SCHEMA public");
    await applyMigrations(client);
    const kept = hasPlaces
      ? (await client.query(`INSERT INTO collectibles (${PLACE_COLUMNS}) SELECT ${PLACE_COLUMNS} FROM kept_places`)).rowCount ?? 0
      : 0;
    await client.query("COMMIT");
    return kept;
  } catch (error) {
    await client.query("ROLLBACK");
    throw error;
  } finally {
    client.release();
  }
};

if (process.argv[1]?.includes("resetDatabase.")) {
  if (!config.databaseUrl) throw new Error("DATABASE_URL is required.");
  const target = new URL(config.databaseUrl);
  if (!process.argv.includes("--delete-everything")) {
    console.error(
      `This deletes every account and activity in ${target.host}${target.pathname}; only the imported places stay. ` +
      "Run it again with --delete-everything to continue."
    );
    process.exit(1);
  }
  const pool = createDatabasePool(config.databaseUrl);
  try {
    console.log(`Database reset; ${await resetDatabase(pool)} places kept.`);
  } finally {
    await pool.end();
  }
}
