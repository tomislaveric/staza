import type { Activity, ActivityResult, ActivitySource, ActivityType, Collectible, TrackPoint } from "./domain.js";
import type { FitMetadata } from "./fit.js";
import { distanceMeters, detectFirstCollectiblePassages } from "./geometry.js";

const ACTIVITY_TYPE_LABELS: Record<ActivityType, string> = {
  cycling: "Ride",
  running: "Run",
  hiking: "Hike",
  walking: "Walk",
  unknown: "Activity"
};

/** A human label for an activity type, used as a title fallback when the FIT carries no name. */
export const activityTypeLabel = (type: ActivityType): string => ACTIVITY_TYPE_LABELS[type] ?? ACTIVITY_TYPE_LABELS.unknown;

export const deriveActivity = (
  id: string,
  route: TrackPoint[],
  type: ActivityType = "unknown",
  metadata: Partial<FitMetadata> = {},
  source: ActivitySource = "fit"
): Activity => {
  const distance = route.slice(1).reduce(
    (total, point, index) =>
      total + distanceMeters(route[index].latitude, route[index].longitude, point.latitude, point.longitude),
    0
  );
  const startedAt = route[0].timestampMs;
  const endedAt = route.at(-1)!.timestampMs;
  const title = metadata.title ?? activityTypeLabel(type);
  return {
    id,
    source,
    type,
    title,
    ...(metadata.description === undefined ? {} : { description: metadata.description }),
    startedAt,
    endedAt,
    route,
    distance,
    duration: Math.max(0, (endedAt - startedAt) / 1000),
    ...(metadata.elevationGainM === undefined ? {} : { elevationGainM: metadata.elevationGainM })
  };
};

/** The places the activity passed, in the order in which it passed them. */
export const deriveActivityResult = (activity: Activity, collectibles: Collectible[]): ActivityResult => {
  const passages = detectFirstCollectiblePassages(activity.route, collectibles);
  return {
    events: passages.map(({ collectible, timestampMs }) => ({
      type: "collectible_collected",
      sourceId: collectible.id,
      collectible: { name: collectible.name, type: collectible.type },
      latitude: collectible.latitude,
      longitude: collectible.longitude,
      activityTimestamp: timestampMs
    })),
    collectibles: passages.map(({ collectible }) => collectible)
  };
};
