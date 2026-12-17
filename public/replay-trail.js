/**
 * The rider and the travelled trail in the replay, built so a frame does little work: the
 * position comes from a binary search, and the trail is split into a "body" that changes only
 * every few hundred points and a short "tail" from there to the rider. Pure functions only.
 */

/** Index of the last route point at or before `timestampMs` (-1 before the start). */
export const indexAtOrBefore = (route, timestampMs) => {
  let lo = 0, hi = route.length - 1;
  if (hi < 0 || timestampMs < route[0].timestampMs) return -1;
  if (timestampMs >= route[hi].timestampMs) return hi;
  while (hi - lo > 1) {
    const mid = (lo + hi) >> 1;
    if (route[mid].timestampMs <= timestampMs) lo = mid; else hi = mid;
  }
  return lo;
};

const positionAt = (route, timestampMs) => {
  const i = indexAtOrBefore(route, timestampMs);
  if (i < 0) return [route[0].longitude, route[0].latitude];
  if (i >= route.length - 1) return [route[i].longitude, route[i].latitude];
  const a = route[i], b = route[i + 1];
  const t = (timestampMs - a.timestampMs) / (b.timestampMs - a.timestampMs || 1);
  return [a.longitude + (b.longitude - a.longitude) * t, a.latitude + (b.latitude - a.latitude) * t];
};

/**
 * `[longitude, latitude]` of the rider, averaged over a short window (triangular weights), so
 * GPS points one second apart don't give the dot a jerk at every point when playback is slow.
 */
export const smoothedRiderPosition = (route, timestampMs, windowMs = 2_000) => {
  if (route.length === 0) return undefined;
  const offsets = [-1, -0.5, 0, 0.5, 1];
  const weights = [1, 2, 3, 2, 1];
  let longitude = 0, latitude = 0, total = 0;
  offsets.forEach((offset, index) => {
    const t = Math.max(route[0].timestampMs, Math.min(route.at(-1).timestampMs, timestampMs + offset * windowMs));
    const [x, y] = positionAt(route, t);
    longitude += x * weights[index];
    latitude += y * weights[index];
    total += weights[index];
  });
  return [longitude / total, latitude / total];
};

/**
 * Keeps the travelled trail cheap to update. `update(timestampMs, head)` returns the tail
 * (from the last body point to `head`) every time and the body only when it changed: when the
 * tail grew past `chunkPoints`, or after a jump backwards.
 */
export const createTrail = (route, { chunkPoints = 150 } = {}) => {
  const coordinates = route.map((point) => [point.longitude, point.latitude]);
  let bodyEnd = 0; // body = coordinates[0..bodyEnd]
  let bodySent = false;
  return {
    update: (timestampMs, head) => {
      const index = indexAtOrBefore(route, timestampMs);
      let body;
      if (index < bodyEnd || index - bodyEnd > chunkPoints || !bodySent) {
        bodyEnd = Math.max(0, index);
        body = index < 0 ? [] : coordinates.slice(0, bodyEnd + 1);
        bodySent = true;
      }
      const tail = index < 0 ? [] : coordinates.slice(bodyEnd, index + 1);
      if (head && tail.length > 0) tail.push(head);
      return { body, tail };
    }
  };
};
