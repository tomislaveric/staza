import type { TrackPoint } from "./domain.js";
import { distanceMeters } from "./geometry.js";

/**
 * The lit world: everything a player has ridden, each activity in the light style chosen for it.
 * Tracks are stored simplified next to the activity, because replay snapshots are far too large to
 * read for every activity at once.
 */

/** Ids of `LightStyle` in the iOS app. `sodium` is called Gold there. */
export const LIGHT_STYLES = ["sodium", "neon", "aurora", "ember"] as const;
export type LightStyle = (typeof LIGHT_STYLES)[number];

export const isLightStyle = (value: unknown): value is LightStyle =>
  typeof value === "string" && (LIGHT_STYLES as readonly string[]).includes(value);

export interface LitActivity {
  id: string;
  startedAt: string;
  lightStyle: LightStyle;
  /** Encoded polylines with 5 decimals, one per stretch without a hole in the recording. */
  lines: string[];
  /** Places collected on this activity, as [latitude, longitude]. A place visited more than once is only in the newest. */
  places: [number, number][];
}

/** A longer hole in the recording (a train, a broken recording) stays dark. */
const MAXIMUM_GAP_METERS = 1_500;
/** Less than the width of a road, so the line stays on it. */
const TOLERANCE_METERS = 4;
const METERS_PER_DEGREE = 111_195;

type Place = Pick<TrackPoint, "latitude" | "longitude">;

/** Leaves out points that lie on the way anyway (Douglas-Peucker, without recursion). */
const simplify = (line: Place[]): Place[] => {
  if (line.length < 3) return line;
  const eastward = METERS_PER_DEGREE * Math.cos((line[0]!.latitude * Math.PI) / 180);
  const flat = line.map((point) => [point.longitude * eastward, point.latitude * METERS_PER_DEGREE] as const);
  const kept = new Uint8Array(line.length);
  kept[0] = kept[line.length - 1] = 1;
  const open: [number, number][] = [[0, line.length - 1]];
  for (let part = open.pop(); part; part = open.pop()) {
    const [from, to] = part;
    const [ax, ay] = flat[from]!;
    const dx = flat[to]![0] - ax, dy = flat[to]![1] - ay, squared = dx * dx + dy * dy;
    let farthest = -1, most = TOLERANCE_METERS * TOLERANCE_METERS;
    for (let index = from + 1; index < to; index += 1) {
      const px = flat[index]![0] - ax, py = flat[index]![1] - ay;
      const t = squared > 0 ? Math.min(1, Math.max(0, (px * dx + py * dy) / squared)) : 0;
      const away = (px - dx * t) ** 2 + (py - dy * t) ** 2;
      if (away > most) { most = away; farthest = index; }
    }
    if (farthest < 0) continue;
    kept[farthest] = 1;
    open.push([from, farthest], [farthest, to]);
  }
  return line.filter((_, index) => kept[index]);
};

/** Google's encoded polyline format. */
export const encodePolyline = (line: Place[]): string => {
  let text = "", latitude = 0, longitude = 0;
  const add = (difference: number): void => {
    let value = difference < 0 ? ~(difference << 1) : difference << 1;
    while (value >= 0x20) {
      text += String.fromCharCode((0x20 | (value & 0x1f)) + 63);
      value >>= 5;
    }
    text += String.fromCharCode(value + 63);
  };
  for (const point of line) {
    const nextLatitude = Math.round(point.latitude * 1e5), nextLongitude = Math.round(point.longitude * 1e5);
    add(nextLatitude - latitude);
    add(nextLongitude - longitude);
    latitude = nextLatitude;
    longitude = nextLongitude;
  }
  return text;
};

/** The whole track, also around its start and finish: only the player gets to see it. */
export const litLines = (route: readonly TrackPoint[]): string[] => {
  const stretches: Place[][] = [[]];
  let previous: Place | undefined;
  for (const point of [...route].sort((a, b) => a.timestampMs - b.timestampMs)) {
    if (!Number.isFinite(point.latitude) || !Number.isFinite(point.longitude)) continue;
    if (Math.abs(point.latitude) >= 85 || Math.abs(point.longitude) > 180) continue;
    if (previous && distanceMeters(previous.latitude, previous.longitude, point.latitude, point.longitude) > MAXIMUM_GAP_METERS) stretches.push([]);
    stretches[stretches.length - 1]!.push(point);
    previous = point;
  }
  return stretches.map(simplify).filter((line) => line.length > 1).map(encodePolyline);
};
