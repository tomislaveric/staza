import { randomUUID } from "node:crypto";
import { mkdtemp, rm, writeFile } from "node:fs/promises";
import { tmpdir } from "node:os";
import path from "node:path";
import { deriveActivity } from "./activity.js";
import type { ActivityProcessor } from "./activityProcessing.js";
import { ActivityImportRejectedError, UserInputError } from "./errors.js";
import { GarminError } from "./garmin/errors.js";
import type { ActivityRepository } from "./persistence/activityRepository.js";
import type { IncomingActivity, IncomingActivityRepository } from "./persistence/incomingActivityRepository.js";
import type { Announcer } from "./push/announcer.js";
import { parseTrackFile, type ParsedTrack } from "./trackFile.js";

export type FetchTrackFile = (item: IncomingActivity) => Promise<Buffer>;

export interface IncomingDependencies {
  inbox: Pick<IncomingActivityRepository, "due" | "imported" | "skipped" | "retryLater" | "claimAnnouncements">;
  activities: Pick<ActivityRepository, "getActivityByImportKey" | "persistCompletedActivity" | "getActivity">;
  processActivity: ActivityProcessor;
  fetchFile: FetchTrackFile;
  /** Missing while push is not configured. */
  announcer?: Pick<Announcer, "announce">;
}

const BATCH_SIZE = 10;

/** The message only of a `GarminError`, which is written for the log. Any other can repeat parts of the file. */
export const logFailure = (what: string, error: unknown): void => {
  const { code, name } = (error ?? {}) as { code?: string; name?: string };
  console.error(`${what} failed: ${error instanceof GarminError ? error.message : code ?? name}`);
};

/** `parseTrackFile` takes a path, so the file exists on disk for as long as it is read. */
const readTrack = async (content: Buffer): Promise<ParsedTrack> => {
  const folder = await mkdtemp(path.join(tmpdir(), "staza-incoming-"));
  try {
    const file = path.join(folder, "track");
    await writeFile(file, content);
    return await parseTrackFile(file);
  } finally {
    await rm(folder, { recursive: true, force: true });
  }
};

/** The id of the stored activity, also when an earlier run stored it and crashed before noting so. */
const importItem = async (
  { activities, processActivity, fetchFile }: IncomingDependencies,
  item: IncomingActivity
): Promise<string> => {
  const { playerId, externalId, details } = item;
  const existing = await activities.getActivityByImportKey(playerId, externalId, "garmin");
  if (existing) return existing.id;
  const { track, metadata } = await readTrack(await fetchFile(item));
  const type = metadata.activityType === "unknown" ? details.activityType ?? "unknown" : metadata.activityType;
  const title = details.title?.trim() || metadata.title;
  const activity = deriveActivity(randomUUID(), track, type, { ...metadata, title }, "garmin");
  const stored = await activities.persistCompletedActivity(playerId, activity, await processActivity(activity), externalId);
  return stored.activity.id;
};

const processItem = async (dependencies: IncomingDependencies, item: IncomingActivity): Promise<void> => {
  const { inbox } = dependencies;
  try {
    await inbox.imported(item, await importItem(dependencies, item));
  } catch (error) {
    if (error instanceof ActivityImportRejectedError || error instanceof UserInputError) {
      await inbox.skipped(item);
      const reason = error instanceof ActivityImportRejectedError ? error.code : "no usable track file";
      console.error(`Garmin activity ${item.externalId} is skipped for good: ${reason}.`);
      return;
    }
    logFailure(`Importing Garmin activity ${item.externalId}`, error);
    await inbox.retryLater(item);
  }
};

/** Imports what waits in the inbox, then announces every finished import once. */
export const processIncoming = async (dependencies: IncomingDependencies): Promise<void> => {
  const { inbox, activities, announcer } = dependencies;
  for (const item of await inbox.due(BATCH_SIZE)) {
    try {
      await processItem(dependencies, item);
    } catch (error) {
      logFailure(`Updating Garmin activity ${item.externalId}`, error);
    }
  }

  // Also claimed without an announcer: otherwise switching push on later would announce every old activity at once.
  const announcements = await inbox.claimAnnouncements();
  if (!announcer) return;
  for (const { playerId, activityId } of announcements) {
    try {
      const activity = await activities.getActivity(playerId, activityId);
      if (activity) await announcer.announce(playerId, activity);
    } catch (error) {
      logFailure("Announcing an activity", error);
    }
  }
};
