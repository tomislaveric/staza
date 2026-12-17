import { readFile } from "node:fs/promises";
import path from "node:path";
import type { PersistedActivity } from "./domain.js";

/**
 * The place card of the replay's collectible moment: a one-line Wikidata description per
 * collectible, read from the local Wikidata cache (`config.wikidataCacheDir`) when the activity
 * is served. Presentation only: it is never persisted and never touches the World.
 */
export interface WikidataDescriptions {
  en?: string;
  de?: string;
}

const QID = /^Q[1-9]\d*$/;
const LANGUAGES = ["en", "de"] as const;
const MEMO_LIMIT = 2_000;

const asRecord = (value: unknown): Record<string, unknown> | undefined =>
  typeof value === "object" && value !== null && !Array.isArray(value)
    ? value as Record<string, unknown>
    : undefined;

/** The en/de descriptions of one cached Wikidata entity, or undefined when there are none. */
export const descriptionsFromCacheEntry = (entry: unknown): WikidataDescriptions | undefined => {
  const descriptions = asRecord(asRecord(asRecord(entry)?.entity)?.descriptions);
  const result: WikidataDescriptions = {};
  for (const language of LANGUAGES) {
    const value = asRecord(descriptions?.[language])?.value;
    if (typeof value === "string" && value.trim()) result[language] = value.trim();
  }
  return Object.keys(result).length > 0 ? result : undefined;
};

export const createWikidataDescriptionReader = (cacheDirectory: string) => {
  const memo = new Map<string, WikidataDescriptions | undefined>();
  return async (qid: string | undefined): Promise<WikidataDescriptions | undefined> => {
    if (!qid || !QID.test(qid)) return undefined;
    if (memo.has(qid)) return memo.get(qid);
    let descriptions: WikidataDescriptions | undefined;
    try {
      descriptions = descriptionsFromCacheEntry(JSON.parse(await readFile(path.join(cacheDirectory, `${qid}.json`), "utf8")));
    } catch {
      descriptions = undefined;
    }
    if (memo.size >= MEMO_LIMIT) memo.delete(memo.keys().next().value!);
    memo.set(qid, descriptions);
    return descriptions;
  };
};

export type WikidataDescriptionReader = ReturnType<typeof createWikidataDescriptionReader>;

/** The activity with `wikidataDescriptions` on each replay collectible that has a cached description. */
export const withPlaceCards = async (
  activity: PersistedActivity,
  readDescriptions: WikidataDescriptionReader
): Promise<PersistedActivity> => {
  const collectibles = activity.replay?.activityResult.collectibles;
  if (!activity.replay || !collectibles?.length) return activity;
  const enriched = await Promise.all(collectibles.map(async (collectible) => {
    const wikidataDescriptions = await readDescriptions(collectible.wikidataQid);
    return wikidataDescriptions ? { ...collectible, wikidataDescriptions } : collectible;
  }));
  return {
    ...activity,
    replay: { ...activity.replay, activityResult: { ...activity.replay.activityResult, collectibles: enriched } }
  };
};
