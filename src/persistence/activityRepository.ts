import { randomUUID } from "node:crypto";
import type { Pool, PoolClient } from "pg";
import { activityTypeLabel } from "../activity.js";
import type {
  Activity,
  ActivityHistoryItem,
  ActivityImportResult,
  ActivityResult,
  ActivitySource,
  ActivityType,
  CollectibleCategory,
  PersistedActivity,
  PlayerProfile,
  ReplaySnapshot
} from "../domain.js";
import { STRAVA_ONBOARDING_IMPORT_LIMIT } from "../domain.js";
import {
  createActivityFingerprint,
  FINGERPRINT_CANDIDATE_WINDOW_MS,
  isHighConfidenceDuplicate,
  type ActivityFingerprint
} from "../activityFingerprint.js";
import { ActivityImportRejectedError } from "../errors.js";
import type { StoredHighlights } from "../highlights.js";
import { litLines, type LightStyle, type LitActivity } from "../litWorld.js";
import { storeHighlights } from "./highlightQueries.js";

interface ActivityRow {
  id: string;
  activity_type: ActivityType;
  started_at: Date;
  distance_meters: number | null;
  duration_seconds: number | null;
  collected_count: number;
  title: string | null;
  light_style: LightStyle;
  noticed_at: Date | null;
  opened_at: Date | null;
}

interface ActivityDetailRow extends ActivityRow {
  replay_snapshot: ReplaySnapshot;
  highlights: StoredHighlights | null;
}

/** Everything but the heavy replay snapshot. */
const ACTIVITY_COLUMNS = `
  id, activity_type, started_at, distance_meters, duration_seconds, collected_count, light_style,
  noticed_at, opened_at, replay_snapshot->'activity'->>'title' AS title`;

const mapActivity = (row: ActivityRow): ActivityHistoryItem => ({
  id: row.id,
  type: row.activity_type,
  title: row.title?.trim() || activityTypeLabel(row.activity_type),
  startedAt: row.started_at.toISOString(),
  ...(row.distance_meters === null ? {} : { distanceMeters: row.distance_meters }),
  ...(row.duration_seconds === null ? {} : { durationSeconds: row.duration_seconds }),
  collectedCount: row.collected_count,
  lightStyle: row.light_style,
  isNoticed: row.noticed_at !== null,
  isOpened: row.opened_at !== null
});

/** Marks places the player had already visited in an earlier import. */
const markRepeats = (result: ActivityResult, visited: ReadonlySet<string>): ActivityResult => ({
  ...result,
  events: result.events.map((event) => ({ ...event, repeat: visited.has(event.sourceId) }))
});

export class ActivityRepository {
  /** `skipJourneyCutoff` is for dev stages only: activities from Strava and Garmin may predate the account. */
  constructor(private readonly pool: Pool, private readonly skipJourneyCutoff = false) {}

  async persistCompletedActivity(
    playerId: string,
    activity: Activity,
    submittedResult: ActivityResult,
    importKey?: string
  ): Promise<ActivityImportResult> {
    const client = await this.pool.connect();
    try {
      await client.query("BEGIN");
      // The player row lock serializes every acceptance decision for this player: exact identity,
      // cross-source duplicates, and the journey boundary are evaluated against committed state.
      const player = await client.query<{ created_at: Date }>(
        "SELECT created_at FROM players WHERE id = $1 FOR UPDATE",
        [playerId]
      );
      if (player.rowCount !== 1) throw new Error("Player does not exist.");
      const activityCount = await client.query<{ activity_count: number }>(
        "SELECT count(*)::int AS activity_count FROM activities WHERE player_id = $1",
        [playerId]
      );

      const existingId = importKey
        ? await this.findActivityIdByImportKeyWithClient(client, playerId, activity.source, importKey)
        : await this.findOwnedActivityIdWithClient(client, playerId, activity.id);
      if (existingId) {
        const persisted = await this.getActivityWithClient(client, playerId, existingId);
        await client.query("COMMIT");
        return { activity: persisted, inserted: false };
      }

      const fingerprint = createActivityFingerprint(activity);
      if (fingerprint) {
        const duplicateId = await this.findCrossSourceDuplicateWithClient(client, playerId, activity.source, fingerprint);
        if (duplicateId) {
          throw new ActivityImportRejectedError(
            "duplicate_activity",
            "This activity is already in Staza from another import.",
            { existingActivityId: duplicateId }
          );
        }
      }

      // Allow Strava imports among the first three accepted activities to seed the journey.
      const journeyStartedAt = player.rows[0].created_at;
      const isStravaOnboardingImport = activity.source === "strava"
        && activityCount.rows[0].activity_count < STRAVA_ONBOARDING_IMPORT_LIMIT;
      const skipsCutoff = isStravaOnboardingImport || (this.skipJourneyCutoff && activity.source !== "fit");
      if (activity.startedAt < journeyStartedAt.getTime() && !skipsCutoff) {
        throw new ActivityImportRejectedError(
          "before_journey_start",
          "This activity happened before your Staza account was created.",
          { journeyStartedAt: journeyStartedAt.toISOString() }
        );
      }

      const submittedSourceIds = [...new Set(submittedResult.events.map((event) => event.sourceId))];
      const visited = await client.query<{ source_id: string }>(
        `SELECT DISTINCT events.source_id FROM activity_events AS events
         INNER JOIN activities ON activities.id = events.activity_id
         WHERE activities.player_id = $1 AND events.source_id = ANY($2::text[])`,
        [playerId, submittedSourceIds]
      );
      const result = markRepeats(submittedResult, new Set(visited.rows.map((row) => row.source_id)));
      const snapshot: ReplaySnapshot = { version: 1, activity, activityResult: result };

      const inserted = await client.query(
        `INSERT INTO activities (
          id, player_id, source_type, activity_type, started_at, distance_meters, duration_seconds, collected_count,
          replay_snapshot, source_external_id, fingerprint_version, fingerprint_started_at, fingerprint, elevation_gain_m,
          lit_lines, light_style
        ) VALUES ($1, $2, $3, $4, $5, $6, $7, $8, $9, $10, $11, $12, $13, $14, $15,
          -- A new activity starts in the style the player chose last.
          COALESCE((SELECT light_style FROM activities WHERE player_id = $2 AND light_style_chosen_at IS NOT NULL
                    ORDER BY light_style_chosen_at DESC LIMIT 1), 'sodium'))
        ON CONFLICT DO NOTHING
        RETURNING id`,
        [
          activity.id,
          playerId,
          activity.source,
          activity.type,
          new Date(activity.startedAt),
          activity.distance ?? null,
          activity.duration ?? null,
          result.events.filter((event) => !event.repeat).length,
          JSON.stringify(snapshot),
          importKey ?? null,
          fingerprint?.version ?? null,
          fingerprint ? new Date(fingerprint.startedAtMs) : null,
          fingerprint ? JSON.stringify(fingerprint) : null,
          activity.elevationGainM ?? null,
          litLines(activity.route)
        ]
      );
      if (inserted.rowCount === 0) throw new Error("Activity identity conflict.");

      const categories = new Map<string, CollectibleCategory | undefined>(
        result.collectibles.map((collectible) => [collectible.id, collectible.primaryCategory])
      );
      for (const event of result.events) {
        await client.query(
          `INSERT INTO activity_events (
            id, activity_id, source_id, event_type, activity_timestamp, latitude, longitude,
            collectible_name, collectible_type, collectible_category, repeat
          ) VALUES ($1, $2, $3, $4, $5, $6, $7, $8, $9, $10, $11)`,
          [
            randomUUID(),
            activity.id,
            event.sourceId,
            event.type,
            event.activityTimestamp,
            event.latitude,
            event.longitude,
            event.collectible.name,
            event.collectible.type,
            categories.get(event.sourceId) ?? null,
            event.repeat === true
          ]
        );
      }
      await storeHighlights(client, playerId, activity.id, activity);
      const persisted = await this.getActivityWithClient(client, playerId, activity.id);
      await client.query("COMMIT");
      return { activity: persisted, inserted: true };
    } catch (error) {
      await client.query("ROLLBACK");
      throw error;
    } finally {
      client.release();
    }
  }

  async getActivityByImportKey(
    playerId: string,
    importKey: string,
    source: ActivitySource = "fit"
  ): Promise<PersistedActivity | undefined> {
    const result = await this.pool.query<{ id: string }>(
      `SELECT id FROM activities
       WHERE player_id = $1 AND source_type = $2 AND source_external_id = $3`,
      [playerId, source, importKey]
    );
    if (result.rowCount !== 1) return undefined;
    return this.getActivity(playerId, result.rows[0].id);
  }

  /** Maps already-imported provider identities to their Staza activity IDs for one player and source. */
  async listActivityIdsByImportKeys(
    playerId: string,
    source: ActivitySource,
    importKeys: string[]
  ): Promise<Map<string, string>> {
    if (importKeys.length === 0) return new Map();
    const result = await this.pool.query<{ id: string; source_external_id: string }>(
      `SELECT id, source_external_id FROM activities
       WHERE player_id = $1 AND source_type = $2 AND source_external_id = ANY($3::text[])`,
      [playerId, source, importKeys]
    );
    return new Map(result.rows.map((row) => [row.source_external_id, row.id]));
  }

  /** The journey starts at account creation; earlier activities are never importable. */
  async getJourneyStartedAt(playerId: string): Promise<Date> {
    const result = await this.pool.query<{ created_at: Date }>(
      "SELECT created_at FROM players WHERE id = $1",
      [playerId]
    );
    if (result.rowCount !== 1) throw new Error("Player does not exist.");
    return result.rows[0].created_at;
  }

  async getActivityCount(playerId: string): Promise<number> {
    const result = await this.pool.query<{ activity_count: number }>(
      "SELECT count(*)::int AS activity_count FROM activities WHERE player_id = $1",
      [playerId]
    );
    return result.rows[0].activity_count;
  }

  async listActivities(playerId: string): Promise<ActivityHistoryItem[]> {
    const result = await this.pool.query<ActivityRow>(
      `SELECT ${ACTIVITY_COLUMNS}
       FROM activities WHERE player_id = $1 ORDER BY started_at DESC, id DESC`,
      [playerId]
    );
    return result.rows.map(mapActivity);
  }

  async getActivity(playerId: string, id: string): Promise<PersistedActivity | undefined> {
    const client = await this.pool.connect();
    try {
      return await this.getActivityWithClient(client, playerId, id);
    } catch (error) {
      if (error instanceof Error && error.message === "Activity not found.") return undefined;
      throw error;
    } finally {
      client.release();
    }
  }

  async getProfile(playerId: string): Promise<PlayerProfile> {
    const result = await this.pool.query<{ display_name: string; distance_meters: number; activity_count: number; collected_count: number }>(
      `SELECT display_name,
              (SELECT COALESCE(sum(distance_meters), 0)::float8 FROM activities WHERE player_id = players.id) AS distance_meters,
              (SELECT count(*)::int FROM activities WHERE player_id = players.id) AS activity_count,
              (SELECT count(DISTINCT events.source_id)::int FROM activity_events AS events
               INNER JOIN activities ON activities.id = events.activity_id
               WHERE activities.player_id = players.id) AS collected_count
       FROM players WHERE id = $1`,
      [playerId]
    );
    const row = result.rows[0];
    if (!row) throw new Error("Player does not exist.");
    return {
      displayName: row.display_name,
      distanceMeters: row.distance_meters,
      activityCount: row.activity_count,
      collectedCount: row.collected_count
    };
  }

  /** Everything the player has lit, oldest first, so the newest is drawn last and decides the colour. */
  async listLitActivities(playerId: string): Promise<LitActivity[]> {
    const [activities, places] = await Promise.all([
      this.pool.query<{ id: string; started_at: Date; light_style: LightStyle; lit_lines: string[] }>(
        `SELECT id, started_at, light_style, lit_lines FROM activities
         WHERE player_id = $1 AND cardinality(lit_lines) > 0 ORDER BY started_at, id`,
        [playerId]
      ),
      this.pool.query<{ activity_id: string; latitude: number; longitude: number }>(
        `SELECT DISTINCT ON (e.source_id) e.activity_id, e.latitude, e.longitude
         FROM activity_events e JOIN activities a ON a.id = e.activity_id
         WHERE a.player_id = $1 AND e.event_type = 'collectible_collected'
         ORDER BY e.source_id, a.started_at DESC, a.id DESC`,
        [playerId]
      )
    ]);
    const placesByActivity = new Map<string, [number, number][]>();
    for (const row of places.rows) {
      const own = placesByActivity.get(row.activity_id) ?? [];
      own.push([row.latitude, row.longitude]);
      placesByActivity.set(row.activity_id, own);
    }
    return activities.rows.map((row) => ({
      id: row.id,
      startedAt: row.started_at.toISOString(),
      lightStyle: row.light_style,
      lines: row.lit_lines,
      places: placesByActivity.get(row.id) ?? []
    }));
  }

  /** False when the player has no such activity. */
  async setLightStyle(playerId: string, id: string, style: LightStyle): Promise<boolean> {
    const result = await this.pool.query(
      "UPDATE activities SET light_style = $3, light_style_chosen_at = clock_timestamp() WHERE id = $1 AND player_id = $2",
      [id, playerId, style]
    );
    return result.rowCount === 1;
  }

  /** Opening also settles the card. The first times stay. False when the player has no such activity. */
  async markOpened(playerId: string, id: string): Promise<boolean> {
    const result = await this.pool.query(
      `UPDATE activities SET opened_at = COALESCE(opened_at, now()), noticed_at = COALESCE(noticed_at, now())
       WHERE id = $1 AND player_id = $2`,
      [id, playerId]
    );
    return result.rowCount === 1;
  }

  /** Only the given activities, so one that arrived meanwhile stays new. Unknown and foreign ids are ignored. */
  async markNoticed(playerId: string, ids: string[]): Promise<void> {
    await this.pool.query(
      "UPDATE activities SET noticed_at = now() WHERE player_id = $1 AND id = ANY($2::text[]) AND noticed_at IS NULL",
      [playerId, ids]
    );
  }

  private async findActivityIdByImportKeyWithClient(
    client: PoolClient,
    playerId: string,
    source: ActivitySource,
    importKey: string
  ): Promise<string | undefined> {
    const result = await client.query<{ id: string }>(
      `SELECT id FROM activities
       WHERE player_id = $1 AND source_type = $2 AND source_external_id = $3`,
      [playerId, source, importKey]
    );
    return result.rows[0]?.id;
  }

  private async findOwnedActivityIdWithClient(client: PoolClient, playerId: string, id: string): Promise<string | undefined> {
    const result = await client.query<{ id: string }>(
      "SELECT id FROM activities WHERE id = $1 AND player_id = $2",
      [id, playerId]
    );
    return result.rows[0]?.id;
  }

  private async findCrossSourceDuplicateWithClient(
    client: PoolClient,
    playerId: string,
    source: ActivitySource,
    fingerprint: ActivityFingerprint
  ): Promise<string | undefined> {
    const candidates = await client.query<{ id: string; fingerprint: ActivityFingerprint }>(
      `SELECT id, fingerprint FROM activities
       WHERE player_id = $1 AND source_type <> $2 AND fingerprint_version = $3
         AND fingerprint_started_at BETWEEN $4 AND $5
       ORDER BY created_at, id`,
      [
        playerId,
        source,
        fingerprint.version,
        new Date(fingerprint.startedAtMs - FINGERPRINT_CANDIDATE_WINDOW_MS),
        new Date(fingerprint.startedAtMs + FINGERPRINT_CANDIDATE_WINDOW_MS)
      ]
    );
    return candidates.rows.find((candidate) => isHighConfidenceDuplicate(fingerprint, candidate.fingerprint))?.id;
  }

  private async getActivityWithClient(client: PoolClient, playerId: string, id: string): Promise<PersistedActivity> {
    const result = await client.query<ActivityDetailRow>(
      `SELECT ${ACTIVITY_COLUMNS}, replay_snapshot, highlights
       FROM activities WHERE id = $1 AND player_id = $2`,
      [id, playerId]
    );
    const row = result.rows[0];
    if (!row) throw new Error("Activity not found.");
    return { ...mapActivity(row), highlights: row.highlights?.items ?? [], replay: row.replay_snapshot };
  }
}
