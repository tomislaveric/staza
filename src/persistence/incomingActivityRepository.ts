import type { Pool } from "pg";
import type { ActivitySource, ActivityType } from "../domain.js";

/** What the source already says about an activity before its file is fetched. */
export interface IncomingDetails { title?: string; activityType?: ActivityType }
export interface IncomingActivity { playerId: string; externalId: string; details: IncomingDetails; attempts: number }

const SOURCE: ActivitySource = "garmin";
/** The wait after the first, second, … failure. One more failure is final. */
const RETRY_MINUTES = [5, 30, 120, 720];

/** The inbox: activities that were heard of. A known id is never added again, whatever became of it. */
export class IncomingActivityRepository {
  constructor(private readonly pool: Pool) {}

  async hasAny(playerId: string): Promise<boolean> {
    const result = await this.pool.query(
      "SELECT 1 FROM incoming_activities WHERE player_id = $1 AND source_type = $2 LIMIT 1",
      [playerId, SOURCE]
    );
    return result.rowCount === 1;
  }

  async add(
    playerId: string,
    items: { externalId: string; details: IncomingDetails; status: "waiting" | "skipped" }[]
  ): Promise<void> {
    await this.pool.query(
      `INSERT INTO incoming_activities (player_id, source_type, external_id, details, status)
       SELECT $1, $2, * FROM unnest($3::text[], $4::jsonb[], $5::text[])
       ON CONFLICT DO NOTHING`,
      [playerId, SOURCE, items.map((item) => item.externalId), items.map((item) => JSON.stringify(item.details)), items.map((item) => item.status)]
    );
  }

  /** Garmin's ids are growing numbers: the older of two activities comes first, as highlights depend on the order. */
  async due(limit: number): Promise<IncomingActivity[]> {
    const result = await this.pool.query<{ player_id: string; external_id: string; details: IncomingDetails; attempts: number }>(
      `SELECT player_id, external_id, details, attempts FROM incoming_activities
       WHERE source_type = $1 AND status = 'waiting' AND next_attempt_at <= now()
       ORDER BY next_attempt_at, length(external_id), external_id LIMIT $2`,
      [SOURCE, limit]
    );
    return result.rows.map((row) => ({
      playerId: row.player_id, externalId: row.external_id, details: row.details, attempts: row.attempts
    }));
  }

  async imported(item: IncomingActivity, activityId: string): Promise<void> {
    await this.updateWaiting(item, "status = 'imported', activity_id = $4", [activityId]);
  }

  async skipped(item: IncomingActivity): Promise<void> {
    await this.updateWaiting(item, "status = 'skipped'");
  }

  async retryLater(item: IncomingActivity): Promise<void> {
    const attempts = item.attempts + 1;
    const minutes = RETRY_MINUTES[item.attempts];
    if (minutes === undefined) await this.updateWaiting(item, "status = 'failed', attempts = $4", [attempts]);
    else await this.updateWaiting(item, "attempts = $4, next_attempt_at = now() + make_interval(mins => $5)", [attempts, minutes]);
  }

  /** Marks before anything is sent, so that no activity is ever announced twice. */
  async claimAnnouncements(): Promise<{ playerId: string; activityId: string }[]> {
    const result = await this.pool.query<{ player_id: string; activity_id: string }>(
      `UPDATE incoming_activities SET announced_at = now()
       WHERE status = 'imported' AND announced_at IS NULL AND activity_id IS NOT NULL
       RETURNING player_id, activity_id`
    );
    return result.rows.map((row) => ({ playerId: row.player_id, activityId: row.activity_id }));
  }

  /** Only waiting rows: during a deployment two servers can work on the same item, and the first result counts. */
  private async updateWaiting(item: IncomingActivity, assignments: string, values: unknown[] = []): Promise<void> {
    await this.pool.query(
      `UPDATE incoming_activities SET ${assignments}
       WHERE player_id = $1 AND source_type = $2 AND external_id = $3 AND status = 'waiting'`,
      [item.playerId, SOURCE, item.externalId, ...values]
    );
  }
}
