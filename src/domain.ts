import type { ActivityHighlight } from "./highlights.js";
import type { LightStyle } from "./litWorld.js";

export type CollectibleType = "landmark" | "mountain_pass";
export type CollectibleStatus = "published" | "archived";
export type CollectibleCategory = "viewpoint" | "peak" | "castle" | "waterfall" | "place" | "mountain_pass";

export interface CollectibleSource {
  sourceType: string;
  sourceExternalId: string;
  sourceUrl?: string;
  sourceAttribution?: string;
}

/** A pass, peak, castle or other place a player can visit. */
export interface Collectible {
  id: string;
  name: string;
  type: CollectibleType;
  latitude: number;
  longitude: number;
  radiusMeters: number;
  description?: string;
  elevationMeters?: number;
  status?: CollectibleStatus;
  source?: CollectibleSource;
  primaryCategory?: CollectibleCategory;
  tags?: string[];
  wikidataQid?: string;
  wikipediaReference?: string;
  enrichmentMetadata?: Record<string, unknown>;
}

export interface TrackPoint {
  latitude: number;
  longitude: number;
  timestampMs: number;
  /** Altitude above sea level from the device, when the source carries it. */
  elevationM?: number;
}

/** A place visited during an activity. */
export interface CollectionEvent {
  type: "collectible_collected";
  sourceId: string;
  collectible: {
    name: string;
    type: CollectibleType;
  };
  latitude: number;
  longitude: number;
  activityTimestamp: number;
  /** True when the player had visited this place in an earlier import. */
  repeat?: boolean;
}

export type ActivityType = "cycling" | "running" | "hiking" | "walking" | "unknown";

/** Activities stored before 2026-12-26 can also have the source "strava", whose import was removed. */
export type ActivitySource = "fit" | "garmin";

export interface Activity {
  id: string;
  source: ActivitySource;
  type: ActivityType;
  title?: string;
  description?: string;
  startedAt: number;
  endedAt: number;
  route: TrackPoint[];
  distance?: number;
  duration?: number;
  elevationGainM?: number;
}

export interface ActivityResult {
  /** In the order in which they were visited. */
  events: CollectionEvent[];
  /** The visited places. */
  collectibles: Collectible[];
}

/** The activity as it was imported; the light ride is drawn from it. */
export interface ReplaySnapshot {
  version: 1;
  activity: Activity;
  activityResult: ActivityResult;
}

export interface ActivityHistoryItem {
  id: string;
  type: ActivityType;
  title: string;
  startedAt: string;
  distanceMeters?: number;
  durationSeconds?: number;
  /** Places visited for the first time. */
  collectedCount: number;
  /** The light this activity has in the light ride and in the lit world. */
  lightStyle: LightStyle;
  /** The player has dealt with the news of it (card), or opened it (dot). */
  isNoticed: boolean;
  isOpened: boolean;
}

export interface PersistedActivity extends ActivityHistoryItem {
  /** What the light ride celebrates, the main highlight first. */
  highlights: ActivityHighlight[];
  replay: ReplaySnapshot;
}

/** Totals across a player's activity history. */
export interface ActivityHistorySummary {
  count: number;
  distanceMeters: number;
  collected: number;
}

export interface ActivityImportResult {
  activity: PersistedActivity;
  inserted: boolean;
}

export interface PlayerProfile {
  displayName: string;
  distanceMeters: number;
  activityCount: number;
  /** Different places visited. */
  collectedCount: number;
}
