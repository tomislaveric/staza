import type { Pool } from "pg";
import type { ApnsEnvironment } from "../push/apns.js";
import type { PushLocale } from "../push/message.js";

/** A device that wants notifications. The environment is unknown until a delivery has worked. */
export interface PushDevice { token: string; bundleId: string; locale: PushLocale; environment?: ApnsEnvironment }

interface DeviceRow {
  token: string;
  bundle_id: string;
  locale: PushLocale;
  environment: ApnsEnvironment | null;
}

export class PushDeviceRepository {
  constructor(private readonly pool: Pool) {}

  /** A token belongs to whoever registered it last: the phone may have changed to another account. */
  async register(user: { playerId: string; sessionId: string }, device: Omit<PushDevice, "environment">): Promise<void> {
    await this.pool.query(
      `INSERT INTO push_devices (token, player_id, session_id, bundle_id, locale)
       VALUES ($1, $2, $3, $4, $5)
       ON CONFLICT (token) DO UPDATE SET
         player_id = EXCLUDED.player_id, session_id = EXCLUDED.session_id,
         bundle_id = EXCLUDED.bundle_id, locale = EXCLUDED.locale, updated_at = now()`,
      [device.token, user.playerId, user.sessionId, device.bundleId, device.locale]
    );
  }

  /**
   * Only devices whose session still lasts, so that signing out ends the notifications even if the app could not
   * say so. The short-lived access token (`expires_at`) does not matter.
   */
  async listForPlayer(playerId: string): Promise<PushDevice[]> {
    const result = await this.pool.query<DeviceRow>(
      `SELECT push_devices.token, push_devices.bundle_id, push_devices.locale, push_devices.environment
       FROM push_devices INNER JOIN sessions ON sessions.id = push_devices.session_id
       WHERE push_devices.player_id = $1 AND sessions.revoked_at IS NULL AND sessions.absolute_expires_at > now()
       ORDER BY push_devices.token`,
      [playerId]
    );
    return result.rows.map((row) => ({
      token: row.token,
      bundleId: row.bundle_id,
      locale: row.locale,
      ...(row.environment ? { environment: row.environment } : {})
    }));
  }

  async rememberEnvironment(token: string, environment: ApnsEnvironment): Promise<void> {
    await this.pool.query("UPDATE push_devices SET environment = $2 WHERE token = $1", [token, environment]);
  }

  async remove(token: string): Promise<void> {
    await this.pool.query("DELETE FROM push_devices WHERE token = $1", [token]);
  }
}
