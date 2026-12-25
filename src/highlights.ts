import type { ActivityType, CollectibleCategory, TrackPoint } from "./domain.js";
import { distanceMeters } from "./geometry.js";

/**
 * Personal highlights: what is worth celebrating in one activity of one player. Found once at import
 * and stored, so a milestone stays where it was celebrated.
 */

export type HighlightKind =
  | "first_activity" | "milestone_distance" | "first_place" | "milestone_count"
  | "record_distance" | "record_elevation" | "record_fastest_km"
  | "climb" | "descent" | "nonstop" | "fastest_km";

/** What counts together: a total on foot is running, hiking and walking. */
export type HighlightGroup = "foot" | "bike";

export interface ActivityHighlight {
  kind: HighlightKind;
  /** Metres, seconds for a fastest kilometre, or a count. */
  value: number;
  group?: HighlightGroup;
  category?: CollectibleCategory;
  /** When it happened or began. Missing when it has no spot of its own. */
  fromMs?: number;
  /** End of a stretch. */
  toMs?: number;
}

/** What later activities are compared with. */
export interface HighlightFacts {
  fastestKmS?: number;
  highestM?: number;
}

export interface StoredHighlights {
  version: 1;
  facts: HighlightFacts;
  /** The main highlight comes first. */
  items: ActivityHighlight[];
}

/** What Staza knew about the player before this activity. */
export interface HighlightHistory {
  activityCount: number;
  /** Total and longest distance in the group of this activity. */
  groupMeters: number;
  longestMeters: number;
  /** Best kilometre in activities of exactly this type. */
  fastestKmS?: number;
  highestM?: number;
  visitedCategories: ReadonlySet<string>;
}

export interface HighlightInput {
  type: ActivityType;
  route: readonly TrackPoint[];
  distance?: number;
  finds: readonly { category: CollectibleCategory; timestampMs: number; repeat: boolean }[];
}

const MAXIMUM_HIGHLIGHTS = 4;
const MILESTONES_KM: Record<HighlightGroup, { steps: number[]; then: number }> = {
  foot: { steps: [25, 50, 100, 250, 500], then: 500 },
  bike: { steps: [100, 250, 500, 1_000, 2_500, 5_000], then: 5_000 }
};
const COUNTS = [10, 25, 50];
/** In the order in which a first one is worth more. */
const FIRST_PLACES: CollectibleCategory[] = ["mountain_pass", "peak", "castle", "waterfall", "viewpoint"];

/** Faster than this between two points is a jump, not a movement. */
const maximumSpeed = (type: ActivityType): number =>
  type === "running" ? 10 : type === "hiking" || type === "walking" ? 7 : 32;
/** A kilometre across a longer hole in the recording does not count. */
const MAXIMUM_GAP_SECONDS = 30;
const MAXIMUM_GAP_METERS = 300;
const STOP_SECONDS = 12;
const MINIMUM_HEIGHT_METERS = 80;
const MINIMUM_RECORD_HEIGHT_METERS = 50;

export const highlightGroup = (type: ActivityType): HighlightGroup | undefined =>
  type === "cycling" ? "bike" : type === "unknown" ? undefined : "foot";

interface Sample extends TrackPoint {
  /** Distance travelled so far. */
  meters: number;
}

/** The track in order, without places that would need an impossible speed. */
const samples = (route: readonly TrackPoint[], type: ActivityType): Sample[] => {
  const limit = maximumSpeed(type), result: Sample[] = [];
  for (const point of [...route].sort((a, b) => a.timestampMs - b.timestampMs)) {
    if (![point.latitude, point.longitude, point.timestampMs].every(Number.isFinite)) continue;
    const last = result[result.length - 1];
    if (!last) { result.push({ ...point, meters: 0 }); continue; }
    const seconds = (point.timestampMs - last.timestampMs) / 1_000;
    const step = distanceMeters(last.latitude, last.longitude, point.latitude, point.longitude);
    if (seconds <= 0 || step / seconds > limit) continue;
    result.push({ ...point, meters: last.meters + step });
  }
  return result;
};

/** The time at which a distance was reached. */
const timeAt = (track: Sample[], meters: number): number => {
  let low = 0, high = track.length - 1;
  while (high - low > 1) {
    const middle = (low + high) >> 1;
    if (track[middle]!.meters < meters) low = middle; else high = middle;
  }
  const a = track[low]!, b = track[high]!, gap = b.meters - a.meters;
  const share = gap > 0 ? Math.min(1, Math.max(0, (meters - a.meters) / gap)) : 0;
  return a.timestampMs + (b.timestampMs - a.timestampMs) * share;
};

interface Stretch { fromMs: number; toMs: number; value: number }

const fastestKilometre = (track: Sample[]): Stretch | undefined => {
  let best: Stretch | undefined, from = 0, hole = -1;
  for (let to = 1; to < track.length; to += 1) {
    const last = track[to - 1]!, end = track[to]!;
    if (end.timestampMs - last.timestampMs > MAXIMUM_GAP_SECONDS * 1_000 || end.meters - last.meters > MAXIMUM_GAP_METERS) hole = to;
    while (from + 1 < to && end.meters - track[from + 1]!.meters >= 1_000) from += 1;
    if (from < hole || end.meters - track[from]!.meters < 1_000) continue;
    const fromMs = timeAt(track.slice(from, from + 2), end.meters - 1_000);
    const seconds = (end.timestampMs - fromMs) / 1_000;
    if (!best || seconds < best.value) best = { fromMs, toMs: end.timestampMs, value: seconds };
  }
  return best;
};

/** Straight-line distance decides, because a resting receiver wanders in small circles. */
const longestNonstop = (track: Sample[], group: HighlightGroup | undefined): Stretch | undefined => {
  const slowest = group === "foot" ? 0.3 : 1;
  let best: Stretch | undefined, start = 0;
  const close = (end: number): void => {
    const value = track[end]!.meters - track[start]!.meters;
    if (!best || value > best.value) best = { fromMs: track[start]!.timestampMs, toMs: track[end]!.timestampMs, value };
  };
  let ahead = 0;
  for (let index = 0; index < track.length; index += 1) {
    if (ahead < index) ahead = index;
    while (ahead < track.length && track[ahead]!.timestampMs - track[index]!.timestampMs < STOP_SECONDS * 1_000) ahead += 1;
    if (ahead >= track.length) break;
    const here = track[index]!, there = track[ahead]!;
    const moved = distanceMeters(here.latitude, here.longitude, there.latitude, there.longitude);
    const seconds = (there.timestampMs - here.timestampMs) / 1_000;
    if (moved >= slowest * seconds && there.meters - here.meters <= MAXIMUM_GAP_METERS * 5) continue;
    if (index > start) close(index);
    start = ahead;
  }
  if (track.length > 0 && track.length - 1 > start) close(track.length - 1);
  return best;
};

/** Height every 50 m, averaged over 150 m: single wrong values do not make a mountain. */
const profile = (track: Sample[]): { meters: number; height: number }[] => {
  const known = track.filter((point) => Number.isFinite(point.elevationM));
  if (known.length < 2 || known.length < track.length / 2) return [];
  const steps: { meters: number; sum: number; count: number }[] = [];
  for (const point of known) {
    const step = Math.floor(point.meters / 50), last = steps[steps.length - 1];
    if (last && last.meters === step * 50) { last.sum += point.elevationM!; last.count += 1; }
    else steps.push({ meters: step * 50, sum: point.elevationM!, count: 1 });
  }
  return steps.map((step, index) => {
    const near = steps.slice(Math.max(0, index - 1), index + 2);
    return { meters: step.meters, height: near.reduce((total, one) => total + one.sum / one.count, 0) / near.length };
  });
};

/** The climb with the most height. A short dip on the way up belongs to it, a real valley ends it. */
const greatestClimb = (track: Sample[], heights: { meters: number; height: number }[], sign: 1 | -1): Stretch | undefined => {
  let best: { from: number; to: number; gain: number } | undefined;
  let low = 0, high = 0;
  const at = (index: number): number => heights[index]!.height * sign;
  const close = (): void => {
    const gain = at(high) - at(low);
    if (gain < MINIMUM_HEIGHT_METERS || gain <= (best?.gain ?? 0)) return;
    // The flat road before and after it is not part of the climb.
    let from = low, to = high;
    for (let index = low; index < high; index += 1) if (at(index) <= at(low) + gain * 0.03) from = index;
    while (to > from + 1 && at(to - 1) >= at(high) - gain * 0.03) to -= 1;
    if (gain >= (heights[to]!.meters - heights[from]!.meters) * 0.02) best = { from, to, gain };
  };
  for (let index = 1; index < heights.length; index += 1) {
    if (at(index) > at(high)) high = index;
    if (at(index) < at(low)) { close(); low = high = index; continue; }
    if (at(high) - at(index) > Math.max(15, (at(high) - at(low)) * 0.15)) { close(); low = high = index; }
  }
  if (heights.length > 0) close();
  if (!best) return undefined;
  return {
    fromMs: timeAt(track, heights[best.from]!.meters), toMs: timeAt(track, Math.min(heights[best.to]!.meters + 50, track[track.length - 1]!.meters)), value: best.gain
  };
};

/** The largest round total between two totals. */
const milestoneBetween = (group: HighlightGroup, before: number, after: number): number | undefined => {
  const { steps, then } = MILESTONES_KM[group], last = steps[steps.length - 1]!;
  const high = Math.floor(after / 1_000 / then) * then;
  const candidate = high > last ? high : [...steps].reverse().find((step) => step * 1_000 <= after);
  return candidate !== undefined && candidate * 1_000 > before ? candidate * 1_000 : undefined;
};

const stretch = (kind: HighlightKind, part: Stretch, group?: HighlightGroup): ActivityHighlight => ({
  kind, value: Math.round(part.value * 10) / 10, fromMs: Math.round(part.fromMs), toMs: Math.round(part.toMs), ...(group ? { group } : {})
});

export const findHighlights = (activity: HighlightInput, history: HighlightHistory): StoredHighlights => {
  const group = highlightGroup(activity.type), track = samples(activity.route, activity.type);
  const length = track[track.length - 1]?.meters ?? 0, distance = activity.distance ?? length;
  const heights = profile(track);
  const isLongEnough = length >= (group === "foot" ? 1_000 : 3_000);
  const kilometre = isLongEnough ? fastestKilometre(track) : undefined;
  const top = heights.reduce<{ meters: number; height: number } | undefined>((best, step) => (!best || step.height > best.height ? step : best), undefined);
  /** The recording's own distance and the measured one differ a little. */
  const spot = (meters: number): number | undefined =>
    length > 0 && distance > 0 ? Math.round(timeAt(track, meters * length / distance)) : undefined;
  const at = (fromMs: number | undefined) => (fromMs === undefined ? {} : { fromMs });

  const items: ActivityHighlight[] = [];
  const count = history.activityCount + 1;
  if (count === 1) items.push({ kind: "first_activity", value: 1, ...(group ? { group } : {}) });
  if (group) {
    const milestone = milestoneBetween(group, history.groupMeters, history.groupMeters + distance);
    if (milestone) items.push({ kind: "milestone_distance", value: milestone, group, ...at(spot(milestone - history.groupMeters)) });
  }
  const first = FIRST_PLACES.filter((category) => !history.visitedCategories.has(category))
    .map((category) => activity.finds.find((find) => find.category === category && !find.repeat)).find((find) => find !== undefined);
  if (first) items.push({ kind: "first_place", value: 1, category: first.category, fromMs: Math.round(first.timestampMs) });
  if (COUNTS.includes(count) || (count >= 100 && count % 100 === 0)) items.push({ kind: "milestone_count", value: count });

  if (group && history.longestMeters > 0 && distance > history.longestMeters * 1.01) {
    items.push({ kind: "record_distance", value: Math.round(distance), group, ...at(spot(history.longestMeters)) });
  }
  if (top && history.highestM !== undefined && top.height >= history.highestM + MINIMUM_RECORD_HEIGHT_METERS) {
    items.push({ kind: "record_elevation", value: Math.round(top.height), fromMs: Math.round(timeAt(track, top.meters)) });
  }
  const isFastest = kilometre !== undefined && history.fastestKmS !== undefined && kilometre.value < history.fastestKmS - 0.5;
  if (kilometre && isFastest) items.push(stretch("record_fastest_km", kilometre, group));

  // The best of this activity: 1 is a good one, whatever its kind.
  const best: { score: number; item: ActivityHighlight }[] = [];
  const climb = greatestClimb(track, heights, 1), descent = greatestClimb(track, heights, -1);
  if (climb) best.push({ score: climb.value / 150, item: stretch("climb", climb, group) });
  if (descent) best.push({ score: descent.value / 200, item: stretch("descent", descent, group) });
  const nonstop = longestNonstop(track, group);
  if (nonstop && nonstop.value >= (group === "foot" ? 1_500 : 5_000)) {
    best.push({ score: nonstop.value / (group === "foot" ? 6_000 : 20_000), item: stretch("nonstop", nonstop, group) });
  }
  if (kilometre && !isFastest) best.push({ score: 0.9, item: stretch("fastest_km", kilometre, group) });
  items.push(...best.sort((a, b) => b.score - a.score).map(({ item }) => item));

  return {
    version: 1,
    facts: {
      ...(kilometre ? { fastestKmS: Math.round(kilometre.value * 10) / 10 } : {}),
      ...(top ? { highestM: Math.round(top.height) } : {})
    },
    items: items.slice(0, MAXIMUM_HIGHLIGHTS)
  };
};
