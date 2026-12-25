import { describe, expect, it } from "vitest";
import type { CollectibleCategory } from "../domain.js";
import type { ActivityHighlight, HighlightKind } from "../highlights.js";
import { activityMessage } from "./message.js";

/** A record over all kinds: a new one does not typecheck until it has words here. */
const KINDS: Record<HighlightKind, { highlight: Omit<ActivityHighlight, "kind">; de: string; en: string }> = {
  first_activity: { highlight: { value: 1 }, de: "deine erste Aktivität", en: "your first activity" },
  milestone_distance: { highlight: { value: 1_000_000, group: "bike" }, de: "dein 1.000. Kilometer mit dem Rad", en: "your 1,000th kilometre by bike" },
  first_place: { highlight: { value: 1, category: "mountain_pass" }, de: "dein erster Pass", en: "your first pass" },
  milestone_count: { highlight: { value: 25 }, de: "deine 25. Aktivität", en: "your 25th activity" },
  record_distance: { highlight: { value: 80_000, group: "bike" }, de: "deine längste Radfahrt", en: "your longest ride" },
  record_elevation: { highlight: { value: 2_100 }, de: "so hoch wie noch nie", en: "higher than ever before" },
  record_fastest_km: { highlight: { value: 92 }, de: "dein schnellster Kilometer überhaupt", en: "your fastest kilometre ever" },
  climb: { highlight: { value: 371 }, de: "dein längster Anstieg", en: "your longest climb" },
  descent: { highlight: { value: 420 }, de: "deine beste Abfahrt", en: "your best descent" },
  nonstop: { highlight: { value: 23_000 }, de: "dein längster Abschnitt ohne Stopp", en: "your longest stretch without a stop" },
  fastest_km: { highlight: { value: 101 }, de: "dein schnellster Kilometer", en: "your fastest kilometre" }
};

const climb: ActivityHighlight = { kind: "climb", value: 371 };
const body = (kind: HighlightKind, highlight: Omit<ActivityHighlight, "kind">, locale: "de" | "en"): string =>
  activityMessage({ distanceMeters: 42_195, highlight: { kind, ...highlight } }, locale).body;

describe("activityMessage", () => {
  it("names the distance and the highlight", () => {
    expect(activityMessage({ distanceMeters: 42_195, highlight: climb }, "de"))
      .toEqual({ title: "Deine Runde leuchtet", body: "42 km, dein längster Anstieg" });
    expect(activityMessage({ distanceMeters: 42_195, highlight: climb }, "en"))
      .toEqual({ title: "Your trail is glowing", body: "42 km, your longest climb" });
  });

  it("rounds to whole kilometres from 10 km, to one decimal below", () => {
    expect(activityMessage({ distanceMeters: 8_432 }, "de").body).toBe("8,4 km");
    expect(activityMessage({ distanceMeters: 8_432 }, "en").body).toBe("8.4 km");
    expect(activityMessage({ distanceMeters: 8_000 }, "de").body).toBe("8,0 km");
    expect(activityMessage({ distanceMeters: 10_000 }, "de").body).toBe("10 km");
    expect(activityMessage({ distanceMeters: 12_600 }, "en").body).toBe("13 km");
  });

  it("never shows one decimal for what rounds to 10 km", () => {
    expect(activityMessage({ distanceMeters: 9_949 }, "de").body).toBe("9,9 km");
    expect(activityMessage({ distanceMeters: 9_950 }, "de").body).toBe("10 km");
    expect(activityMessage({ distanceMeters: 9_999 }, "en").body).toBe("10 km");
  });

  it("starts with a capital letter when there is only the highlight", () => {
    expect(activityMessage({ highlight: climb }, "de").body).toBe("Dein längster Anstieg");
    expect(activityMessage({ highlight: climb }, "en").body).toBe("Your longest climb");
  });

  it("says that the video is ready when there is neither", () => {
    expect(activityMessage({}, "de")).toEqual({ title: "Deine Runde leuchtet", body: "Dein Video ist fertig" });
    expect(activityMessage({}, "en")).toEqual({ title: "Your trail is glowing", body: "Your video is ready" });
  });

  it.each(Object.entries(KINDS))("has words for %s", (kind, { highlight, de, en }) => {
    expect(body(kind as HighlightKind, highlight, "de")).toBe(`42 km, ${de}`);
    expect(body(kind as HighlightKind, highlight, "en")).toBe(`42 km, ${en}`);
  });

  it.each<[CollectibleCategory, string, string]>([
    ["mountain_pass", "dein erster Pass", "your first pass"],
    ["peak", "dein erster Gipfel", "your first peak"],
    ["castle", "deine erste Burg", "your first castle"],
    ["waterfall", "dein erster Wasserfall", "your first waterfall"],
    ["viewpoint", "dein erster Aussichtspunkt", "your first viewpoint"],
    ["place", "dein erster Ort", "your first place"]
  ])("names the category of a first %s", (category, de, en) => {
    expect(body("first_place", { value: 1, category }, "de")).toBe(`42 km, ${de}`);
    expect(body("first_place", { value: 1, category }, "en")).toBe(`42 km, ${en}`);
  });

  it("speaks of the way on foot", () => {
    expect(body("milestone_distance", { value: 100_000, group: "foot" }, "de")).toBe("42 km, dein 100. Kilometer zu Fuß");
    expect(body("milestone_distance", { value: 100_000, group: "foot" }, "en")).toBe("42 km, your 100th kilometre on foot");
    expect(body("record_distance", { value: 30_000, group: "foot" }, "de")).toBe("42 km, deine längste Strecke zu Fuß");
    expect(body("record_distance", { value: 30_000, group: "foot" }, "en")).toBe("42 km, your longest distance on foot");
  });
});
