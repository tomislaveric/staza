import { mkdtemp, rm, writeFile } from "node:fs/promises";
import { tmpdir } from "node:os";
import path from "node:path";
import { afterEach, describe, expect, it } from "vitest";
import type { PersistedActivity } from "./domain.js";
import { createWikidataDescriptionReader, descriptionsFromCacheEntry, withPlaceCards } from "./wikidataPlaceCard.js";

const entry = (descriptions: Record<string, string>) => ({
  qid: "Q517334",
  entity: {
    id: "Q517334",
    descriptions: Object.fromEntries(Object.entries(descriptions).map(([language, value]) => [language, { language, value }]))
  }
});

const activityWith = (collectibles: Array<{ id: string; wikidataQid?: string }>): PersistedActivity => ({
  id: "activity-1",
  events: [],
  replay: {
    version: 1,
    activity: {} as never,
    activityResult: {
      collectibles: collectibles.map((collectible) => ({
        ...collectible, name: collectible.id, type: "landmark", latitude: 0, longitude: 0, radiusMeters: 50, value: 10
      })),
      events: []
    } as never
  }
} as unknown as PersistedActivity);

describe("descriptionsFromCacheEntry", () => {
  it("keeps the trimmed en and de descriptions", () => {
    expect(descriptionsFromCacheEntry(entry({ en: " Palace ", de: "Residenz", fr: "Château" })))
      .toEqual({ en: "Palace", de: "Residenz" });
  });

  it("is undefined when the entity has no usable description", () => {
    expect(descriptionsFromCacheEntry(entry({ en: "  " }))).toBeUndefined();
    expect(descriptionsFromCacheEntry({ qid: "Q1" })).toBeUndefined();
    expect(descriptionsFromCacheEntry(null)).toBeUndefined();
  });
});

describe("withPlaceCards", () => {
  let directory: string | undefined;
  afterEach(async () => {
    if (directory) await rm(directory, { recursive: true, force: true });
    directory = undefined;
  });

  it("adds cached descriptions to replay collectibles that have a QID, and leaves the rest alone", async () => {
    directory = await mkdtemp(path.join(tmpdir(), "staza-wikidata-"));
    await writeFile(path.join(directory, "Q517334.json"), JSON.stringify(entry({ en: "Palace", de: "Residenz" })));
    const read = createWikidataDescriptionReader(directory);
    const activity = activityWith([
      { id: "castle", wikidataQid: "Q517334" },
      { id: "uncached", wikidataQid: "Q999" },
      { id: "pass" }
    ]);

    const result = await withPlaceCards(activity, read);
    const collectibles = result.replay!.activityResult.collectibles as unknown as Array<Record<string, unknown>>;

    expect(collectibles[0].wikidataDescriptions).toEqual({ en: "Palace", de: "Residenz" });
    expect(collectibles[1]).not.toHaveProperty("wikidataDescriptions");
    expect(collectibles[2]).not.toHaveProperty("wikidataDescriptions");
    expect(activity.replay!.activityResult.collectibles[0]).not.toHaveProperty("wikidataDescriptions");
  });

  it("never reads a path that is not a QID", async () => {
    directory = await mkdtemp(path.join(tmpdir(), "staza-wikidata-"));
    await writeFile(path.join(directory, "secret.json"), JSON.stringify(entry({ en: "leak" })));
    const read = createWikidataDescriptionReader(directory);
    expect(await read("../secret")).toBeUndefined();
    expect(await read("secret")).toBeUndefined();
  });

  it("returns an activity without a replay unchanged", async () => {
    const activity = { id: "a", events: [] } as unknown as PersistedActivity;
    expect(await withPlaceCards(activity, async () => ({ en: "x" }))).toBe(activity);
  });
});
