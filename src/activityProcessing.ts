import { deriveActivityResult } from "./activity.js";
import type { Activity, ActivityResult } from "./domain.js";
import type { CollectibleRepository } from "./persistence/collectibleRepository.js";
import { getRelevantCollectibles } from "./worldQuery.js";

/** Finds the visited places of an activity, the same way for every import source. */
export const createActivityProcessor = (
  collectibles: Pick<CollectibleRepository, "listAll">,
  paddingMeters: number
) => async (activity: Activity): Promise<ActivityResult> =>
  deriveActivityResult(activity, getRelevantCollectibles(await collectibles.listAll(), activity.route, paddingMeters));

export type ActivityProcessor = ReturnType<typeof createActivityProcessor>;
