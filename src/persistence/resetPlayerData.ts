import type { Pool } from "pg";

/** Deletes a player's activities and inbox; the account, passkeys and sessions stay. */
export const resetPlayerData = async (pool: Pool, playerId: string): Promise<{ activities: number }> => {
  await pool.query("DELETE FROM incoming_activities WHERE player_id = $1", [playerId]);
  const deleted = await pool.query("DELETE FROM activities WHERE player_id = $1", [playerId]);
  return { activities: deleted.rowCount ?? 0 };
};
