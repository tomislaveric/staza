import type { Pool } from "pg";

/** Deletes a player's activities; the account, passkeys, sessions and Strava connection stay. */
export const resetPlayerData = async (pool: Pool, playerId: string): Promise<{ activities: number }> => {
  const deleted = await pool.query("DELETE FROM activities WHERE player_id = $1", [playerId]);
  return { activities: deleted.rowCount ?? 0 };
};
