import type { Pool, PoolClient } from "pg";
import { config } from "../config.js";
import { createDatabasePool } from "./database.js";
import { migrations } from "./migrations.js";

/** Applies every open migration inside the caller's transaction. */
export const applyMigrations = async (client: PoolClient): Promise<void> => {
  await client.query(`
    CREATE TABLE IF NOT EXISTS schema_migrations (
      id TEXT PRIMARY KEY,
      applied_at TIMESTAMPTZ NOT NULL DEFAULT now()
    )
  `);
  const applied = await client.query<{ id: string }>("SELECT id FROM schema_migrations");
  const appliedIds = new Set(applied.rows.map((row) => row.id));
  if (appliedIds.has("001_initial_player_activities")) {
    throw new Error("This database belongs to the former Staza game. Reset it once: npm run reset:database (see README).");
  }
  for (const migration of migrations) {
    if (appliedIds.has(migration.id)) continue;
    await migration.up(client);
    await client.query("INSERT INTO schema_migrations (id) VALUES ($1)", [migration.id]);
  }
};

export const migrate = async (pool: Pool): Promise<void> => {
  const client = await pool.connect();
  try {
    await client.query("BEGIN");
    await applyMigrations(client);
    await client.query("COMMIT");
  } catch (error) {
    await client.query("ROLLBACK");
    throw error;
  } finally {
    client.release();
  }
};

if (process.argv[1]?.includes("migrate.")) {
  if (!config.databaseUrl) throw new Error("DATABASE_URL is required.");
  const pool = createDatabasePool(config.databaseUrl);
  try {
    await migrate(pool);
  } finally {
    await pool.end();
  }
}
