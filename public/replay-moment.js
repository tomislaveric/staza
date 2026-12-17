/**
 * The collectible moment of the Activity Detail replay: what the map shows while the rider
 * approaches, collects and leaves a collectible. Pure functions only, so the three beats can be
 * tested without MapLibre or the DOM.
 *
 * The moment is timed in wall-clock playback seconds relative to the collection, not in activity
 * time: at the slowed playback rate a second of activity time is invisible, while the pacing
 * holds each collectible for a few real seconds. `secondsFromCollect` comes from the pacing, so
 * pausing and seeking show exactly the same frame for the same playback position.
 *
 *   anticipation  -ANTICIPATION_SECONDS .. 0   icon grows, teal ring pulses
 *   collect        0 .. COLLECT_SECONDS          gold burst, medallion, label, "+XP" rises
 *   settle         .. + SETTLE_SECONDS           medallion shrinks, label fades
 */

export const ANTICIPATION_SECONDS = 3;
export const COLLECT_SECONDS = 1.8;
export const SETTLE_SECONDS = 1.2;
const PULSE_SECONDS = 1.1;

const clamp = (value, min = 0, max = 1) => Math.min(max, Math.max(min, value));
const smoothstep = (edge0, edge1, x) => {
  const t = clamp((x - edge0) / (edge1 - edge0));
  return t * t * (3 - 2 * t);
};
const easeOut = (t) => 1 - (1 - clamp(t)) ** 3;

/** "Col du Pigeonnier · 432 m"; the name alone when the elevation is unknown. */
export const momentLabel = (name, elevationMeters, formatNumber = (value) => String(value)) =>
  Number.isFinite(elevationMeters) ? `${name} · ${formatNumber(Math.round(elevationMeters))} m` : name;

/**
 * The place card line: the collectible's Wikidata description in the app locale, else in the
 * other supported language, else undefined. `wikidataDescriptions` is added by the server.
 */
export const momentDescription = (descriptions, locale = "en") => {
  for (const language of [locale, "en", "de"]) {
    const value = descriptions?.[language];
    if (typeof value === "string" && value.trim()) return value.trim();
  }
  return undefined;
};

/**
 * Everything the moment needs per collectible event, joined once from the activity result.
 * Prefers the collectible's own position over the event's, which is where the rider was.
 */
export const collectibleMoments = (activityResult, { locale = "en" } = {}) => {
  const collectibles = new Map((activityResult.collectibles ?? []).map((collectible) => [collectible.id, collectible]));
  return (activityResult.events ?? [])
    .filter((event) => Number.isFinite(event.activityTimestamp))
    .map((event, index) => {
      const collectible = collectibles.get(event.sourceId);
      const longitude = collectible?.longitude ?? event.longitude;
      const latitude = collectible?.latitude ?? event.latitude;
      return {
        id: `${event.sourceId}:${index}`,
        timestampMs: event.activityTimestamp,
        coordinates: [longitude, latitude],
        name: collectible?.name ?? event.collectible?.name ?? event.sourceId,
        category: collectible?.primaryCategory ?? event.collectible?.type ?? "coin",
        elevationMeters: collectible?.elevationMeters,
        description: momentDescription(collectible?.wikidataDescriptions, locale),
        xp: Number.isFinite(event.value) ? event.value : 0,
        repeat: Boolean(event.repeat)
      };
    })
    .filter((moment) => moment.coordinates.every(Number.isFinite));
};

/**
 * The active moment at the current playback position, or undefined between moments.
 * `secondsFromCollect(timestampMs)` returns the wall-clock playback seconds from that activity
 * timestamp to now (negative before it). When two windows overlap, the one nearest its
 * collection wins.
 */
export const activeCollectibleMoment = (moments, secondsFromCollect) => {
  let best;
  for (const moment of moments) {
    const seconds = secondsFromCollect(moment.timestampMs);
    if (seconds < -ANTICIPATION_SECONDS || seconds > COLLECT_SECONDS + SETTLE_SECONDS) continue;
    if (!best || Math.abs(seconds) < Math.abs(best.seconds)) best = { moment, seconds };
  }
  if (!best) return undefined;
  const { moment, seconds } = best;
  const phase = seconds < 0 ? "anticipation" : seconds < COLLECT_SECONDS ? "collect" : "settle";
  return { moment, seconds, phase };
};

/**
 * Numbers for one frame of the moment, all 0..1 or scale factors, for the renderer to apply.
 *  - presence: fades the whole moment in and out at the edges of its window
 *  - iconScale: 1 is the normal map marker, ~2 the collected medallion
 *  - collected: false before the collection (teal, muted icon), true from it on (gold, full colour)
 *  - ringScale / ringOpacity: the pulse while approaching, one burst outward on collection
 *  - labelOpacity, xpOpacity, xpRise (0 at the spot, 1 at the top of its rise)
 *  - descriptionOpacity: the place card line, shown only from just after the collection on
 */
export const momentVisuals = ({ seconds }, { reduceMotion = false } = {}) => {
  const collected = seconds >= 0;
  const end = COLLECT_SECONDS + SETTLE_SECONDS;
  const presence = smoothstep(-ANTICIPATION_SECONDS, -ANTICIPATION_SECONDS + 0.8, seconds)
    * (1 - smoothstep(end - 0.5, end, seconds));

  if (!collected) {
    const approach = smoothstep(-ANTICIPATION_SECONDS, 0, seconds);
    const pulse = reduceMotion ? 0.5 : ((seconds + ANTICIPATION_SECONDS) % PULSE_SECONDS) / PULSE_SECONDS;
    return {
      presence,
      collected,
      iconScale: 1 + 0.5 * approach,
      ringScale: reduceMotion ? 1.3 : 1 + 0.8 * easeOut(pulse),
      ringOpacity: presence * (reduceMotion ? 0.6 : 0.85 * (1 - pulse)),
      labelOpacity: presence * 0.85 * smoothstep(-1.6, -0.6, seconds),
      descriptionOpacity: 0,
      xpOpacity: 0,
      xpRise: 0
    };
  }

  const pop = reduceMotion ? 1 : easeOut(seconds / 0.35);
  const settle = smoothstep(COLLECT_SECONDS, end, seconds);
  const burst = clamp(seconds / 0.9);
  const xpProgress = clamp(seconds / COLLECT_SECONDS);
  const peak = 1.5 + 0.6 * pop;
  return {
    presence,
    collected,
    iconScale: peak + (1 - peak) * settle,
    ringScale: reduceMotion ? 1.3 : 1 + 2.2 * easeOut(burst),
    ringOpacity: presence * (reduceMotion ? 0.8 * (1 - settle) : 0.95 * (1 - burst)),
    labelOpacity: presence * (1 - settle),
    descriptionOpacity: presence * (reduceMotion ? 1 : smoothstep(0.2, 0.5, seconds)) * (1 - settle),
    xpOpacity: presence * smoothstep(0, 0.2, seconds) * (1 - smoothstep(COLLECT_SECONDS * 0.7, COLLECT_SECONDS, seconds)),
    xpRise: reduceMotion ? 0.5 : easeOut(xpProgress)
  };
};
