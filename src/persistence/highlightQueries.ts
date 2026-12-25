import type { PoolClient } from "pg";
import type { Activity, ActivityType, CollectibleCategory } from "../domain.js";
import { findHighlights, highlightGroup, type HighlightHistory, type StoredHighlights } from "../highlights.js";

/** Activities whose highlights are already stored are what Staza knew before `activityId`. */
const readHistory = async (client: PoolClient, playerId: string, activityId: string, type: ActivityType): Promise<HighlightHistory> => {
  const group = highlightGroup(type);
  const types = group === "bike" ? ["cycling"] : group === "foot" ? ["running", "hiking", "walking"] : [];
  const totals = await client.query<{ activity_count: number; group_meters: number; longest_meters: number; fastest_km_s: number | null; highest_m: number | null }>(
    `SELECT count(*)::int AS activity_count,
            COALESCE(sum(distance_meters) FILTER (WHERE activity_type = ANY($3::text[])), 0)::float8 AS group_meters,
            COALESCE(max(distance_meters) FILTER (WHERE activity_type = ANY($3::text[])), 0)::float8 AS longest_meters,
            min((highlights->'facts'->>'fastestKmS')::float8) FILTER (WHERE activity_type = $4) AS fastest_km_s,
            max((highlights->'facts'->>'highestM')::float8) AS highest_m
     FROM activities WHERE player_id = $1 AND id <> $2 AND highlights IS NOT NULL`,
    [playerId, activityId, types, type]
  );
  const visited = await client.query<{ category: string }>(
    `SELECT DISTINCT COALESCE(events.collectible_category, events.collectible_type) AS category
     FROM activity_events AS events INNER JOIN activities ON activities.id = events.activity_id
     WHERE activities.player_id = $1 AND activities.id <> $2 AND activities.highlights IS NOT NULL`,
    [playerId, activityId]
  );
  const row = totals.rows[0]!;
  return {
    activityCount: row.activity_count,
    groupMeters: row.group_meters,
    longestMeters: row.longest_meters,
    ...(row.fastest_km_s === null ? {} : { fastestKmS: row.fastest_km_s }),
    ...(row.highest_m === null ? {} : { highestM: row.highest_m }),
    visitedCategories: new Set(visited.rows.map(({ category }) => category))
  };
};

/** Finds and stores the highlights of an activity whose events are already stored. */
export const storeHighlights = async (
  client: PoolClient, playerId: string, activityId: string, activity: Pick<Activity, "type" | "route" | "distance">
): Promise<StoredHighlights> => {
  const finds = await client.query<{ category: CollectibleCategory; activity_timestamp: string | number; repeat: boolean }>(
    `SELECT COALESCE(collectible_category, collectible_type) AS category, activity_timestamp, repeat
     FROM activity_events WHERE activity_id = $1 ORDER BY activity_timestamp, id`,
    [activityId]
  );
  const stored = findHighlights({
    type: activity.type,
    route: activity.route,
    ...(activity.distance === undefined ? {} : { distance: activity.distance }),
    finds: finds.rows.map((find) => ({ category: find.category, timestampMs: Number(find.activity_timestamp), repeat: find.repeat }))
  }, await readHistory(client, playerId, activityId, activity.type));
  await client.query("UPDATE activities SET highlights = $2 WHERE id = $1", [activityId, JSON.stringify(stored)]);
  return stored;
};

/** Highlights of activities from before they existed, oldest first, as if each had just been imported. */
export const backfillHighlights = async (client: PoolClient): Promise<void> => {
  const open = await client.query<{ id: string; player_id: string }>(
    "SELECT id, player_id FROM activities WHERE highlights IS NULL ORDER BY player_id, started_at, id"
  );
  // Snapshots are large, so one at a time.
  for (const { id, player_id: playerId } of open.rows) {
    const row = (await client.query<{ activity_type: ActivityType; distance_meters: number | null; route: Activity["route"] | null }>(
      "SELECT activity_type, distance_meters, replay_snapshot->'activity'->'route' AS route FROM activities WHERE id = $1", [id]
    )).rows[0]!;
    await storeHighlights(client, playerId, id, {
      type: row.activity_type,
      route: Array.isArray(row.route) ? row.route : [],
      ...(row.distance_meters === null ? {} : { distance: row.distance_meters })
    });
  }
};
