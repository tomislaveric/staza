import type { CollectibleCategory } from "../domain.js";
import type { ActivityHighlight } from "../highlights.js";

/**
 * The words of the notification about a finished import, close to the highlight words of the app. They are
 * visible on the lock screen, so they never name a place.
 */

export type PushLocale = "de" | "en";
export interface PushMessage { title: string; body: string }

type Words = Record<PushLocale, string>;

const TITLE: Words = { de: "Deine Runde leuchtet", en: "Your trail is glowing" };
const READY: Words = { de: "Dein Video ist fertig", en: "Your video is ready" };

const FIRST_PLACES: Record<CollectibleCategory, Words> = {
  mountain_pass: { de: "dein erster Pass", en: "your first pass" },
  peak: { de: "dein erster Gipfel", en: "your first peak" },
  castle: { de: "deine erste Burg", en: "your first castle" },
  waterfall: { de: "dein erster Wasserfall", en: "your first waterfall" },
  viewpoint: { de: "dein erster Aussichtspunkt", en: "your first viewpoint" },
  place: { de: "dein erster Ort", en: "your first place" }
};

const number = (value: number, locale: PushLocale, digits = 0): string =>
  new Intl.NumberFormat(locale, { minimumFractionDigits: digits, maximumFractionDigits: digits }).format(value);

/** The highlight as part of a sentence. */
const phrase = ({ kind, value, group, category }: ActivityHighlight, locale: PushLocale): string => {
  const pick = (de: string, en: string): string => (locale === "de" ? de : en);
  const isOnFoot = group === "foot";
  switch (kind) {
    case "first_activity": return pick("deine erste Aktivität", "your first activity");
    case "milestone_distance": {
      const count = number(value / 1_000, locale);
      return isOnFoot
        ? pick(`dein ${count}. Kilometer zu Fuß`, `your ${count}th kilometre on foot`)
        : pick(`dein ${count}. Kilometer mit dem Rad`, `your ${count}th kilometre by bike`);
    }
    case "first_place": return FIRST_PLACES[category ?? "place"][locale];
    case "milestone_count": return pick(`deine ${number(value, locale)}. Aktivität`, `your ${number(value, locale)}th activity`);
    case "record_distance":
      return isOnFoot
        ? pick("deine längste Strecke zu Fuß", "your longest distance on foot")
        : pick("deine längste Radfahrt", "your longest ride");
    case "record_elevation": return pick("so hoch wie noch nie", "higher than ever before");
    case "record_fastest_km": return pick("dein schnellster Kilometer überhaupt", "your fastest kilometre ever");
    case "climb": return pick("dein längster Anstieg", "your longest climb");
    case "descent": return pick("deine beste Abfahrt", "your best descent");
    case "nonstop": return pick("dein längster Abschnitt ohne Stopp", "your longest stretch without a stop");
    case "fastest_km": return pick("dein schnellster Kilometer", "your fastest kilometre");
  }
};

export const activityMessage = (
  activity: { distanceMeters?: number; highlight?: ActivityHighlight }, locale: PushLocale
): PushMessage => {
  const { distanceMeters, highlight } = activity;
  // One decimal below 10 km, judged after rounding: 9,960 m is "10 km", not "10,0 km".
  const distance = distanceMeters
    ? `${number(distanceMeters / 1_000, locale, Math.round(distanceMeters / 100) < 100 ? 1 : 0)} km`
    : undefined;
  const words = highlight ? phrase(highlight, locale) : undefined;
  const body = distance && words
    ? `${distance}, ${words}`
    : distance ?? (words ? words.charAt(0).toUpperCase() + words.slice(1) : READY[locale]);
  return { title: TITLE[locale], body };
};
