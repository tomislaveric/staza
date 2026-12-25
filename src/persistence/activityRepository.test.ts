import { afterAll, beforeEach, describe, expect, it } from "vitest";
import type { Activity, ActivityResult } from "../domain.js";
import { createDatabasePool } from "./database.js";
import { ActivityRepository } from "./activityRepository.js";
import { migrate } from "./migrate.js";

const databaseUrl = process.env.TEST_DATABASE_URL;
const describePersistence = databaseUrl ? describe : describe.skip;
const playerId = "00000000-0000-4000-8000-000000000099";
const pool = databaseUrl ? createDatabasePool(databaseUrl) : undefined;
const repository = pool ? new ActivityRepository(pool) : undefined;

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

const result = (): ActivityResult => ({
  collectibles: [{
    id: "historic-tower", name: "Historic Tower", type: "landmark", primaryCategory: "peak",
    latitude: 55.6761, longitude: 12.5683, radiusMeters: 15
  }],
  events: [{
    sourceId: "historic-tower",
    type: "collectible_collected",
    collectible: { name: "Historic Tower", type: "landmark" },
    latitude: 55.6761,
    longitude: 12.5683,
    activityTimestamp: 1_790_090_187_586.4768
  }]
});

describePersistence("ActivityRepository", () => {
  beforeEach(async () => {
    await migrate(pool!);
    await pool!.query("TRUNCATE activity_events, activities, players CASCADE");
    await pool!.query("INSERT INTO players (id, display_name, created_at) VALUES ($1, $2, '2020-01-01')", [playerId, "Persistence test player"]);
  });

  afterAll(async () => {
    await pool?.end();
  });

  it("keeps a light style per activity and starts new ones in the style chosen last", async () => {
    const [first, second, third, fourth] = ["a", "b", "c", "d"].map((letter) => letter.repeat(48)) as [string, string, string, string];
    await repository!.persistCompletedActivity(playerId, activity(first), result());
    await repository!.persistCompletedActivity(playerId, activity(second), result());
    expect((await repository!.listActivities(playerId)).map((item) => item.lightStyle)).toEqual(["sodium", "sodium"]);

    expect(await repository!.setLightStyle(playerId, second, "neon")).toBe(true);
    await repository!.persistCompletedActivity(playerId, activity(third), result());
    expect((await repository!.getActivity(playerId, third))?.lightStyle).toBe("neon");
    // An old activity can be changed at any time, and that counts as the last choice.
    await repository!.setLightStyle(playerId, first, "ember");
    await repository!.persistCompletedActivity(playerId, activity(fourth), result());
    expect((await repository!.getActivity(playerId, fourth))?.lightStyle).toBe("ember");
    expect((await repository!.getActivity(playerId, second))?.lightStyle).toBe("neon");
  });

  it("lists only the player's own lit activities, oldest first, each place once", async () => {
    const other = "00000000-0000-4000-8000-000000000098";
    await pool!.query("INSERT INTO players (id, display_name, created_at) VALUES ($1, 'Other', '2020-01-01')", [other]);
    const older = "a".repeat(48), newer = "b".repeat(48), foreign = "c".repeat(48);
    const later = { ...activity(newer), startedAt: Date.parse("2026-02-02T03:04:05.000Z") };
    await repository!.persistCompletedActivity(playerId, later, result());
    await repository!.persistCompletedActivity(playerId, activity(older), result());
    await repository!.persistCompletedActivity(other, activity(foreign), result());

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
    await repository!.persistCompletedActivity(playerId, ride(ids[0], 5, 60_000), result());
    const second = (await repository!.persistCompletedActivity(playerId, ride(ids[1], 6, 70_000), result())).activity;
    expect((await repository!.getActivity(playerId, ids[0]))!.highlights).toMatchObject([
      { kind: "first_activity" }, { kind: "first_place", category: "peak" }
    ]);
    expect(second.highlights).toMatchObject([{ kind: "milestone_distance", value: 100_000, group: "bike" }, { kind: "record_distance", value: 70_000 }]);
    // An older activity that follows later changes nothing, and gets no total that was already celebrated.
    const older = (await repository!.persistCompletedActivity(playerId, ride(ids[2], 1, 50_000), result())).activity;
    expect(older.highlights).toEqual([]);
    expect((await repository!.getActivity(playerId, ids[1]))!.highlights).toEqual(second.highlights);
  });

  it("stores an activity once, newest activity first, with everything its light ride needs", async () => {
    const firstId = "a".repeat(48), secondId = "b".repeat(48);
    const first = await repository!.persistCompletedActivity(playerId, activity(firstId), result());
    const repeated = await repository!.persistCompletedActivity(playerId, activity(firstId), result());
    await repository!.persistCompletedActivity(playerId, activity(secondId), { events: [], collectibles: [] });

    expect([first.inserted, repeated.inserted]).toEqual([true, false]);
    expect(await repository!.listActivities(playerId)).toEqual([
      expect.objectContaining({ id: secondId, collectedCount: 0 }),
      expect.objectContaining({ id: firstId, distanceMeters: 12_345, durationSeconds: 600, collectedCount: 1 })
    ]);
    const stored = result();
    stored.events[0].repeat = false;
    expect((await repository!.getActivity(playerId, firstId))?.replay).toEqual({ version: 1, activity: activity(firstId), activityResult: stored });
  });

  it("uses an import key to make separate submissions resolve to one activity", async () => {
    const importKey = "73fa9c8d-2c12-4c11-9bd6-4000f8104001";
    const originalId = "i".repeat(48);
    await repository!.persistCompletedActivity(playerId, activity(originalId), result(), importKey);
    const retried = await repository!.persistCompletedActivity(playerId, activity("j".repeat(48)), result(), importKey);

    expect(retried).toMatchObject({ inserted: false, activity: { id: originalId } });
    expect(await repository!.listActivities(playerId)).toHaveLength(1);
  });

  it("stores nothing when an event cannot be stored", async () => {
    const id = "d".repeat(48);
    const invalid = result();
    invalid.events.push({ ...invalid.events[0] });

    await expect(repository!.persistCompletedActivity(playerId, activity(id), invalid)).rejects.toThrow();
    expect(await repository!.listActivities(playerId)).toEqual([]);
  });

  it("counts a place as new once and marks later visits as repeats", async () => {
    const first = await repository!.persistCompletedActivity(playerId, { ...activity("claim-first"), startedAt: Date.parse("2026-02-02T08:00:00Z") }, result());
    const second = await repository!.persistCompletedActivity(playerId, { ...activity("claim-second"), startedAt: Date.parse("2026-01-05T08:00:00Z") }, result());
    expect(first.activity.collectedCount).toBe(1);
    expect(second.activity).toMatchObject({ collectedCount: 0, replay: { activityResult: { events: [{ repeat: true }] } } });
    // Newest by activity date first, not by import order.
    expect((await repository!.listActivities(playerId)).map((item) => item.id)).toEqual(["claim-first", "claim-second"]);
  });

  it("sums up the profile from the player's own activities, each place once", async () => {
    const other = "00000000-0000-4000-8000-000000000098";
    await pool!.query("INSERT INTO players (id, display_name, created_at) VALUES ($1, 'Other', '2020-01-01')", [other]);
    expect(await repository!.getProfile(playerId)).toEqual({
      displayName: "Persistence test player", distanceMeters: 0, activityCount: 0, collectedCount: 0
    });
    await repository!.persistCompletedActivity(playerId, activity("e".repeat(48)), result());
    await repository!.persistCompletedActivity(playerId, activity("f".repeat(48)), result());
    await repository!.persistCompletedActivity(other, activity("g".repeat(48)), result());
    expect(await repository!.getProfile(playerId)).toEqual({
      displayName: "Persistence test player", distanceMeters: 24_690, activityCount: 2, collectedCount: 1
    });
    expect(await repository!.getActivity(playerId, "g".repeat(48))).toBeUndefined();
  });
});
