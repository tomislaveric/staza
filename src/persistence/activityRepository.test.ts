import { afterAll, beforeEach, describe, expect, it } from "vitest";
import type { Activity, ActivityResult } from "../domain.js";
import { createDatabasePool } from "./database.js";
import { ActivityRepository } from "./activityRepository.js";
import { CollectibleRepository } from "./collectibleRepository.js";
import { backfillHighlights } from "./highlightQueries.js";
import { migrate } from "./migrate.js";

const databaseUrl = process.env.TEST_DATABASE_URL;
const describePersistence = databaseUrl ? describe : describe.skip;
const playerId = "00000000-0000-4000-8000-000000000099";
const pool = databaseUrl ? createDatabasePool(databaseUrl) : undefined;
const repository = pool ? new ActivityRepository(pool) : undefined;
const collectibles = pool ? new CollectibleRepository(pool) : undefined;

const activity = (id: string): Activity => ({
  id,
  source: "fit",
  type: "unknown",
  startedAt: Date.parse("2026-01-02T03:04:05.000Z"),
  endedAt: Date.parse("2026-01-02T03:14:05.000Z"),
  route: [
    { latitude: 55.6761, longitude: 12.5683, timestampMs: Date.parse("2026-01-02T03:04:05.000Z") },
    { latitude: 55.6771, longitude: 12.5693, timestampMs: Date.parse("2026-01-02T03:14:05.000Z") }
  ],
  distance: 12_345,
  duration: 600
});

const result = (activityId: string, value = 25): ActivityResult => ({
  activityId,
  distance: 12_345,
  duration: 600,
  collectedCount: 1,
  totalPoints: value,
  distanceXp: 0,
  distanceXpRewards: [],
  collectibles: [{
    id: "historic-coin", name: "Historic Coin", type: "coin",
    latitude: 55.6761, longitude: 12.5683, radiusMeters: 15, value
  }],
  events: [{
    id: "historic-coin",
    sourceId: "historic-coin",
    type: "collectible_collected",
    collectible: { name: "Historic Coin", type: "coin" },
    value,
    latitude: 55.6761,
    longitude: 12.5683,
    activityTimestamp: 1_790_090_187_586.4768
  }],
  nearMisses: [{
    collectibleId: "historic-near-miss",
    name: "Historic Near Miss",
    value: 10,
    minimumDistanceMeters: 73.25
  }],
  fartlekCompletions: []
});

describePersistence("ActivityRepository", () => {
  beforeEach(async () => {
    await migrate(pool!);
    await pool!.query("TRUNCATE activity_events, activities, players CASCADE");
    await pool!.query("INSERT INTO players (id, display_name, created_at) VALUES ($1, $2, '2020-01-01')", [playerId, "Persistence test player"]);
    await collectibles!.upsertMany([{
      id: "historic-coin",
      name: "Historic Coin",
      type: "coin",
      latitude: 55.6761,
      longitude: 12.5683,
      radiusMeters: 15,
      value: 25,
      primaryCategory: "peak"
    }]);
  });

  afterAll(async () => {
    await pool?.end();
  });

  it("keeps a light style per activity and starts new ones in the style chosen last", async () => {
    const [first, second, third, fourth] = ["a", "b", "c", "d"].map((letter) => letter.repeat(48)) as [string, string, string, string];
    await repository!.persistCompletedActivity(playerId, activity(first), result(first));
    await repository!.persistCompletedActivity(playerId, activity(second), result(second));
    expect((await repository!.listActivities(playerId)).map((item) => item.lightStyle)).toEqual(["sodium", "sodium"]);

    expect(await repository!.setLightStyle(playerId, second, "neon")).toBe(true);
    await repository!.persistCompletedActivity(playerId, activity(third), result(third));
    expect((await repository!.getActivity(playerId, third))?.lightStyle).toBe("neon");
    // An old activity can be changed at any time, and that counts as the last choice.
    await repository!.setLightStyle(playerId, first, "ember");
    await repository!.persistCompletedActivity(playerId, activity(fourth), result(fourth));
    expect((await repository!.getActivity(playerId, fourth))?.lightStyle).toBe("ember");
    expect((await repository!.getActivity(playerId, second))?.lightStyle).toBe("neon");
  });

  it("lists only the player's own lit activities, oldest first, each place once", async () => {
    const other = "00000000-0000-4000-8000-000000000098";
    await pool!.query("INSERT INTO players (id, display_name, created_at) VALUES ($1, 'Other', '2020-01-01')", [other]);
    const older = "a".repeat(48), newer = "b".repeat(48), foreign = "c".repeat(48);
    const later = { ...activity(newer), startedAt: Date.parse("2026-02-02T03:04:05.000Z") };
    await repository!.persistCompletedActivity(playerId, later, result(newer));
    await repository!.persistCompletedActivity(playerId, activity(older), result(older));
    await repository!.persistCompletedActivity(other, activity(foreign), result(foreign));

    const lit = await repository!.listLitActivities(playerId);
    expect(lit.map((item) => item.id)).toEqual([older, newer]);
    expect(lit.every((item) => item.lines.length === 1)).toBe(true);
    expect(lit.map((item) => item.places)).toEqual([[], [[55.6761, 12.5683]]]);
    expect(await repository!.setLightStyle(playerId, foreign, "neon")).toBe(false);
    expect((await repository!.listLitActivities(other))[0]?.lightStyle).toBe("sodium");
  });

  it("celebrates with what was known at import, and keeps it", async () => {
    const ids = ["a", "b", "c"].map((letter) => letter.repeat(48)) as [string, string, string];
    const ride = (id: string, day: number, distance: number): Activity => ({ ...activity(id), type: "cycling", startedAt: Date.parse(`2026-01-0${day}T03:04:05.000Z`), distance });
    await repository!.persistCompletedActivity(playerId, ride(ids[0], 5, 60_000), result(ids[0]));
    const second = (await repository!.persistCompletedActivity(playerId, ride(ids[1], 6, 70_000), result(ids[1]))).activity;
    expect((await repository!.getActivity(playerId, ids[0]))!.highlights).toMatchObject([
      { kind: "first_activity" }, { kind: "first_place", category: "peak" }
    ]);
    expect(second.highlights).toMatchObject([{ kind: "milestone_distance", value: 100_000, group: "bike" }, { kind: "record_distance", value: 70_000 }]);
    // An older activity that follows later changes nothing, and gets no total that was already celebrated.
    const older = (await repository!.persistCompletedActivity(playerId, ride(ids[2], 1, 50_000), result(ids[2]))).activity;
    expect(older.highlights).toEqual([]);
    expect((await repository!.getActivity(playerId, ids[1]))!.highlights).toEqual(second.highlights);
  });

  it("finds the highlights of activities from before they existed, oldest first", async () => {
    const newer = "a".repeat(48), older = "b".repeat(48);
    const ride = (id: string, day: number): Activity => ({ ...activity(id), type: "cycling", startedAt: Date.parse(`2026-01-0${day}T03:04:05.000Z`), distance: 60_000 });
    await repository!.persistCompletedActivity(playerId, ride(newer, 6), result(newer));
    await repository!.persistCompletedActivity(playerId, ride(older, 5), result(older));
    await pool!.query("UPDATE activities SET highlights = NULL");
    const client = await pool!.connect();
    try { await backfillHighlights(client); } finally { client.release(); }
    expect((await repository!.getActivity(playerId, older))!.highlights[0]).toMatchObject({ kind: "first_activity" });
    expect((await repository!.getActivity(playerId, newer))!.highlights).toMatchObject([{ kind: "milestone_distance", value: 100_000 }]);
  });

  it("persists snapshots, orders history, and only awards an activity once", async () => {
    const firstId = "a".repeat(48);
    const first = await repository!.persistCompletedActivity(playerId, activity(firstId), result(firstId));
    const repeated = await repository!.persistCompletedActivity(playerId, activity(firstId), result(firstId));
    const secondId = "b".repeat(48);
    await repository!.persistCompletedActivity(playerId, activity(secondId), result(secondId, 0));

    expect(first.inserted).toBe(true);
    expect(repeated.inserted).toBe(false);
    expect(repeated.progress.totalXp).toBe(25);
    expect(await repository!.getProgress(playerId)).toMatchObject({ totalXp: 25, level: 1 });
    expect(await repository!.listActivities(playerId)).toEqual([
      expect.objectContaining({ id: secondId, xpEarned: 0, hasVideo: false }),
      expect.objectContaining({ id: firstId, distanceMeters: 12_345, durationSeconds: 600, collectedCount: 1 })
    ]);
    expect(await repository!.getActivity(playerId, firstId)).toMatchObject({
      id: firstId,
      xpEarned: 25,
      events: [expect.objectContaining({
        sourceId: "historic-coin",
        collectible: { name: "Historic Coin", type: "coin" },
        collectibleCategory: "peak",
        value: 25,
        activityTimestamp: 1_790_090_187_586.4768
      })],
      replay: {
        version: 1,
        activity: activity(firstId),
        activityResult: result(firstId)
      }
    });

  });

  it("uses an import key to make separate submissions resolve to one activity and XP award", async () => {
    const importKey = "73fa9c8d-2c12-4c11-9bd6-4000f8104001";
    const originalId = "i".repeat(48);
    const retryId = "j".repeat(48);
    const first = await repository!.persistCompletedActivity(playerId, activity(originalId), result(originalId, 40), importKey);
    const retried = await repository!.persistCompletedActivity(playerId, activity(retryId), result(retryId, 40), importKey);

    expect(first.inserted).toBe(true);
    expect(retried.inserted).toBe(false);
    expect(retried.activity.id).toBe(originalId);
    expect(await repository!.listActivities(playerId)).toHaveLength(1);
    expect(await repository!.getProgress(playerId)).toMatchObject({ totalXp: 40 });
    expect((await repository!.getActivity(playerId, originalId))?.events).toHaveLength(1);
  });

  it("reconstructs durable state from a new repository and marks video separately", async () => {
    const id = "c".repeat(48);
    await repository!.persistCompletedActivity(playerId, activity(id), result(id, 100));
    await repository!.markActivityHasVideo(playerId, id);
    const restartedRepository = new ActivityRepository(pool!);

    expect(await restartedRepository.getProgress(playerId)).toMatchObject({
      totalXp: 100, level: 2, currentLevelXp: 0, nextLevelXp: 200, progressToNextLevel: 0
    });

    expect(await restartedRepository.getActivity(playerId, id)).toMatchObject({ hasVideo: true });
  });

  it("stores one durable source video per activity without changing activity truth", async () => {
    const id = "v".repeat(48);
    await repository!.persistCompletedActivity(playerId, activity(id), result(id, 100));
    const initialProgress = await repository!.getProgress(playerId);
    const created = await repository!.createActivityVideo(playerId, id, "00000000-0000-4000-8000-000000000123", "source.mp4", "/durable/source.mp4");
    await repository!.updateActivityVideo(playerId, id, {
      ...created,
      state: "sync_failed",
      error: "No GPS5 track was found."
    });

    await expect(repository!.createActivityVideo(playerId, id,
      "00000000-0000-4000-8000-000000000124",
      "replacement.mp4",
      "/durable/replacement.mp4"
    )).rejects.toThrow("already attached");
    const restartedRepository = new ActivityRepository(pool!);
    expect(await restartedRepository.getActivity(playerId, id)).toMatchObject({
      id,
      xpEarned: 100,
      events: [expect.objectContaining({ sourceId: "historic-coin" })],
      video: { state: "sync_failed", sourceFilename: "source.mp4", error: "No GPS5 track was found." }
    });
    expect(await restartedRepository.getProgress(playerId)).toEqual(initialProgress);
  });

  it("retains interrupted video work as an explicit durable failure after restart", async () => {
    const id = "r".repeat(48);
    await repository!.persistCompletedActivity(playerId, activity(id), result(id));
    await repository!.createActivityVideo(playerId, id, "00000000-0000-4000-8000-000000000125", "source.mp4", "/durable/source.mp4");
    await repository!.markInterruptedActivityVideos();

    expect((await repository!.getActivity(playerId, id))?.video).toMatchObject({
      state: "sync_failed",
      error: "Video processing was interrupted by a server restart."
    });
  });

  it("clears only retryable video media without changing the activity result", async () => {
    const id = "t".repeat(48);
    await repository!.persistCompletedActivity(playerId, activity(id), result(id, 55));
    const before = await repository!.getProgress(playerId);
    const created = await repository!.createActivityVideo(playerId, id,
      "00000000-0000-4000-8000-000000000126",
      "unmatched.mp4",
      "/durable/unmatched.mp4"
    );
    await repository!.updateActivityVideo(playerId, id, { ...created, state: "no_highlights", events: [] });

    await expect(repository!.removeRetryableActivityVideo(playerId, id)).resolves.toBe("/durable/unmatched.mp4");
    expect(await repository!.getActivity(playerId, id)).toMatchObject({
      id,
      xpEarned: 55,
      events: [expect.objectContaining({ sourceId: "historic-coin" })]
    });
    expect((await repository!.getActivity(playerId, id))?.video).toBeUndefined();
    expect(await repository!.getProgress(playerId)).toEqual(before);
  });

  it("returns each discovered source ID once for the current player only", async () => {
    await repository!.persistCompletedActivity(playerId, activity("e".repeat(48)), result("e".repeat(48)));
    await repository!.persistCompletedActivity(playerId, activity("f".repeat(48)), result("f".repeat(48)));
    const otherPlayerId = "00000000-0000-4000-8000-000000000098";
    const otherRepository = new ActivityRepository(pool!);
    await pool!.query("INSERT INTO players (id, display_name, created_at) VALUES ($1, $2, '2020-01-01')", [otherPlayerId, "Other player"]);
    await otherRepository.persistCompletedActivity(otherPlayerId, activity("g".repeat(48)), result("g".repeat(48)));

    expect(await repository!.listDiscoveredCollectibleSourceIds(playerId)).toEqual(["historic-coin"]);
  });

  it("builds a read-only Progress dashboard from canonical persisted aggregates", async () => {
    const first = result("a".repeat(48), 25);
    first.events[0] = {
      ...first.events[0],
      sourceId: "shared-coin",
      collectible: { name: "Shared Coin", type: "coin" }
    };
    const duplicate = result("b".repeat(48), 25);
    duplicate.events[0] = {
      ...duplicate.events[0],
      sourceId: "shared-coin",
      collectible: { name: "Shared Coin", type: "coin" }
    };
    const distinct = result("c".repeat(48), 25);
    distinct.events[0] = {
      ...distinct.events[0],
      sourceId: "historic-landmark",
      collectible: { name: "Historic Landmark", type: "landmark" }
    };
    const common = result("d".repeat(48), 25);
    common.events[0] = {
      ...common.events[0],
      sourceId: "common-coin",
      collectible: { name: "Common Coin", type: "coin" }
    };
    const empty = result("e".repeat(48), 25);
    empty.events = [];
    empty.collectibles = [];
    empty.collectedCount = 0;
    const noDistance = { ...activity("e".repeat(48)), distance: undefined };

    await repository!.persistCompletedActivity(playerId, activity("a".repeat(48)), first);
    await repository!.persistCompletedActivity(playerId, activity("b".repeat(48)), duplicate);
    await repository!.persistCompletedActivity(playerId, activity("c".repeat(48)), distinct);
    await repository!.persistCompletedActivity(playerId, activity("d".repeat(48)), common);
    await repository!.persistCompletedActivity(playerId, noDistance, empty);
    const before = await repository!.getProgress(playerId);

    const dashboard = await repository!.getProgressDashboard(playerId);

    expect(dashboard.progress).toEqual(before);
    expect(dashboard.lifetime).toEqual({
      distanceMeters: 49_380,
      totalCollectibles: 3,
      totalFlowlines: 0
    });
    expect(dashboard).not.toHaveProperty("levels");
    expect(dashboard.milestones).toEqual({ places: 0, peaks: 0, mountainPasses: 0, flowlines: 0 });
    expect(dashboard.sportRecords.reduce((sum, record) => sum + record.distanceMeters, 0)).toBe(49_380);
    for (const record of dashboard.sportRecords) {
      expect(record.longestDistanceMeters).toBeLessThanOrEqual(record.distanceMeters);
    }
    expect(dashboard.recentActivities.map((item) => item.id)).toEqual([
      "e".repeat(48), "d".repeat(48), "c".repeat(48), "b".repeat(48)
    ]);
    expect(await repository!.getProgress(playerId)).toEqual(before);
  });

  it("rolls back the activity and XP when an event insert fails", async () => {
    const id = "d".repeat(48);
    const invalid = result(id, 30);
    invalid.events.push({ ...invalid.events[0], id: "duplicate", value: 5 });

    await expect(repository!.persistCompletedActivity(playerId, activity(id), invalid)).rejects.toThrow();
    expect(await repository!.listActivities(playerId)).toEqual([]);
    expect(await repository!.getProgress(playerId)).toMatchObject({ totalXp: 0 });
  });

  it("awards Fartlek completion XP atomically and idempotently alongside activity XP", async () => {
    await pool!.query(
      `INSERT INTO fartleks (
        id, name, geometry, start_latitude, start_longitude, end_latitude, end_longitude, length_meters,
        status, source_type, source_external_id, suitability_score, mapping_confidence,
        bbox_min_latitude, bbox_min_longitude, bbox_max_latitude, bbox_max_longitude
      ) VALUES ($1, $2, $3, $4, $5, $6, $7, $8, 'published', 'osm', 'way:1', 90, 95, $4, $5, $6, $7)`,
      [
        "fartlek-1", "Harbour Straight",
        JSON.stringify({ type: "LineString", coordinates: [[12.5683, 55.6761], [12.5693, 55.6771]] }),
        55.6761, 12.5683, 55.6771, 12.5693, 3_000
      ]
    );
    const id = "f".repeat(48);
    const fartlekResult: ActivityResult = {
      ...result(id, 0),
      totalPoints: 50,
      distanceXp: 0,
      distanceXpRewards: [],
      collectedCount: 0,
      collectibles: [],
      events: [],
      fartlekCompletions: [{
        fartlekId: "fartlek-1",
        fartlekName: "Harbour Straight",
        fartlekGeometry: { type: "LineString", coordinates: [[12.5683, 55.6761], [12.5693, 55.6771]] },
        completedAtTimestampMs: Date.parse("2026-01-02T03:14:05.000Z"),
        elapsedTimeS: 600,
        averageSpeedMps: 5,
        traversalDirection: "a_to_b",
        fartlekLengthMSnapshot: 3_000,
        fartlekGeometryVersionSnapshot: 1
      }]
    };

    await repository!.persistCompletedActivity(playerId, activity(id), fartlekResult);
    const replaySnapshot = await pool!.query<{ replay_snapshot: { activityResult: ActivityResult } }>(
      "SELECT replay_snapshot FROM activities WHERE id = $1",
      [id]
    );
    expect(replaySnapshot.rows[0].replay_snapshot.activityResult.fartlekCompletions[0].fartlekGeometry)
      .toEqual(fartlekResult.fartlekCompletions[0].fartlekGeometry);
    expect(await repository!.getProgress(playerId)).toMatchObject({ totalXp: 50 });
    const completions = await pool!.query("SELECT fartlek_id, elapsed_time_s FROM fartlek_completions WHERE player_id = $1", [playerId]);
    expect(completions.rows).toEqual([{ fartlek_id: "fartlek-1", elapsed_time_s: 600 }]);
    expect(replaySnapshot.rows[0].replay_snapshot.activityResult.fartlekCompletions[0].hiddenFound).toBe(true);
    const reveals = await pool!.query("SELECT fartlek_id, source FROM player_flowline_reveals WHERE player_id = $1", [playerId]);
    expect(reveals.rows).toEqual([{ fartlek_id: "fartlek-1", source: "ride" }]);

    // Reprocessing the same activity (e.g. a replay) must not double-grant Fartlek XP or insert a duplicate row.
    await expect(repository!.persistCompletedActivity(playerId, activity(id), fartlekResult))
      .resolves.toMatchObject({ inserted: false });
    expect(await repository!.getProgress(playerId)).toMatchObject({ totalXp: 50 });
    expect((await pool!.query("SELECT 1 FROM fartlek_completions WHERE player_id = $1", [playerId])).rowCount).toBe(1);
  });
  it("adds the best time from earlier rides to the replay's Flowline completions", async () => {
    await pool!.query(
      `INSERT INTO fartleks (
        id, name, geometry, start_latitude, start_longitude, end_latitude, end_longitude, length_meters,
        status, source_type, source_external_id, suitability_score, mapping_confidence,
        bbox_min_latitude, bbox_min_longitude, bbox_max_latitude, bbox_max_longitude
      ) VALUES ($1, $2, $3, $4, $5, $6, $7, $8, 'published', 'osm', 'way:2', 90, 95, $4, $5, $6, $7)`,
      [
        "fartlek-best", "Best Straight",
        JSON.stringify({ type: "LineString", coordinates: [[12.5683, 55.6761], [12.5693, 55.6771]] }),
        55.6761, 12.5683, 55.6771, 12.5693, 3_000
      ]
    );
    // Each ride on its own day, so the duplicate check doesn't merge them.
    const ride = (id: string, startedAt: number, elapsedTimeS: number): [Activity, ActivityResult] => [
      {
        ...activity(id),
        startedAt,
        endedAt: startedAt + 600_000,
        route: [
          { latitude: 55.6761, longitude: 12.5683, timestampMs: startedAt },
          { latitude: 55.6771, longitude: 12.5693, timestampMs: startedAt + 600_000 }
        ]
      },
      {
        ...result(id, 0),
        totalPoints: 0,
        collectedCount: 0,
        collectibles: [],
        events: [],
        fartlekCompletions: [{
          fartlekId: "fartlek-best",
          fartlekName: "Best Straight",
          fartlekGeometry: { type: "LineString", coordinates: [[12.5683, 55.6761], [12.5693, 55.6771]] },
          completedAtTimestampMs: startedAt + 500_000,
          elapsedTimeS,
          averageSpeedMps: 3_000 / elapsedTimeS,
          traversalDirection: "a_to_b",
          fartlekLengthMSnapshot: 3_000,
          fartlekGeometryVersionSnapshot: 1
        }]
      }
    ];
    const day = 86_400_000;
    const base = Date.parse("2026-03-01T08:00:00.000Z");
    await repository!.persistCompletedActivity(playerId, ...ride("1".repeat(48), base, 420));
    await repository!.persistCompletedActivity(playerId, ...ride("2".repeat(48), base + day, 400));
    await repository!.persistCompletedActivity(playerId, ...ride("3".repeat(48), base + 2 * day, 410));
    await repository!.persistCompletedActivity(playerId, ...ride("4".repeat(48), base + 3 * day, 380));

    const third = await repository!.getActivity(playerId, "3".repeat(48));
    expect(third?.replay?.activityResult.fartlekCompletions[0].previousBestElapsedTimeS).toBe(400);
    const first = await repository!.getActivity(playerId, "1".repeat(48));
    expect(first?.replay?.activityResult.fartlekCompletions[0].previousBestElapsedTimeS).toBeUndefined();
  });

  it("persists base and fractional distance XP exactly once", async () => {
    const id = "e".repeat(48);
    const baseResult: ActivityResult = {
      ...result(id, 0),
      totalPoints: 103,
      baseXp: 50,
      distanceXp: 53,
      distanceXpRewards: [],
      collectedCount: 0,
      collectibles: [],
      events: [],
      fartlekCompletions: []
    };
    const first = await repository!.persistCompletedActivity(playerId, activity(id), baseResult);
    expect(first.activity.replay!.outcome).toMatchObject({ xp: { base: 50, distance: 53, total: 103 } });
    expect(await repository!.getProgress(playerId)).toMatchObject({ totalXp: 103 });
    await expect(repository!.persistCompletedActivity(playerId, activity(id), baseResult))
      .resolves.toMatchObject({ inserted: false });
    expect(await repository!.getProgress(playerId)).toMatchObject({ totalXp: 103 });
  });

  it("claims each collectible once, labels revisits and reports what changed", async () => {
    const first = await repository!.persistCompletedActivity(playerId, { ...activity("claim-first"), startedAt: Date.parse("2026-02-02T08:00:00Z") }, result("claim-first"));
    expect(first.activity).toMatchObject({ collectedCount: 1, revisitCount: 0, xpEarned: 25, title: expect.any(String) });
    expect(first.activity.replay!.outcome).toMatchObject({
      xp: { collectibles: 25, total: 25 },
      collectibles: { newCount: 1, revisitCount: 0 },
      progression: { previousTotalXp: 0, newTotalXp: 25, previousLevel: 1, newLevel: 1, levelsGained: 0 }
    });

    const second = await repository!.persistCompletedActivity(playerId, { ...activity("claim-second"), startedAt: Date.parse("2026-01-05T08:00:00Z") }, result("claim-second"));
    expect(second.activity).toMatchObject({ collectedCount: 0, revisitCount: 1, xpEarned: 0 });
    expect(second.activity.events[0]).toMatchObject({ repeat: true, value: 0 });
    expect(second.activity.replay!.outcome).toMatchObject({ xp: { collectibles: 0, total: 0 }, collectibles: { newCount: 0, revisitCount: 1 } });
    expect(await repository!.getProgress(playerId)).toMatchObject({ totalXp: 25 });

    const dashboard = await repository!.getProgressDashboard(playerId);
    expect(dashboard.lifetime.totalCollectibles).toBe(1);
    // Newest by activity date first, not by import order.
    expect((await repository!.listActivities(playerId)).map((item) => item.id)).toEqual(["claim-first", "claim-second"]);
    expect(dashboard.recentActivities.map((item) => item.id)).toEqual(["claim-first", "claim-second"]);
  });

  it("reports level-ups and the Skill Points they earn", async () => {
    const big = { ...result("level-up", 25), totalPoints: 350 };
    const { activity: persisted } = await repository!.persistCompletedActivity(playerId, activity("level-up"), big);
    const progression = persisted.replay!.outcome!.progression;
    expect(progression).toMatchObject({ previousLevel: 1, newLevel: 3, levelsGained: 2 });
    expect(progression.levels.map((level) => level.level)).toEqual([1, 2, 3, 4]);
    expect(progression.levels[2].totalXpRequired).toBe(300);
    expect(progression.skillPointsEarned).toBe(progression.levels.reduce((sum, level) => sum + (level.level > 1 && level.level <= 3 ? level.skillPointsAwarded : 0), 0));
  });
});
