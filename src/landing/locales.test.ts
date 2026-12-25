import { readFileSync } from "node:fs";
import path from "node:path";
import { describe, expect, it } from "vitest";
import { de, en, translateLandingTemplate } from "./locales.js";

const template = readFileSync(path.resolve("public/landing/index.html"), "utf8");
const english = translateLandingTemplate(template, "en");
const german = translateLandingTemplate(template, "de");

describe("landing page localization", () => {
  it("has every text in both languages and uses every text", () => {
    expect(Object.keys(de).sort()).toEqual(Object.keys(en).sort());
    for (const key of Object.keys(en)) expect(template, key).toContain(`{{${key}}}`);
  });

  it("leaves no placeholder behind", () => {
    for (const page of [english, german]) expect(page).not.toMatch(/\{\{/);
  });

  it("keeps an unknown name, so that the export refuses it", () => {
    expect(translateLandingTemplate("{{landing.unknown}}", "de")).toBe("{{landing.unknown}}");
  });

  it("escapes texts for HTML", () => {
    expect(translateLandingTemplate("{{landing.hero.title}}", "en")).toBe(en["landing.hero.title"]);
    for (const page of [english, german]) expect(page).not.toMatch(/&(?!amp;|quot;|lt;|gt;)/);
  });

  it("renders language, title, canonical and alternate addresses", () => {
    expect(english).toContain('<html lang="en">');
    expect(german).toContain('<html lang="de">');
    expect(german).toContain("<title>Staza: Geh raus und erleuchte deine Welt</title>");
    expect(english).toContain('<link rel="canonical" href="https://staza.world/" />');
    expect(german).toContain('<link rel="canonical" href="https://staza.world/de/" />');
    for (const page of [english, german]) {
      expect(page).toContain('hreflang="en" href="https://staza.world/"');
      expect(page).toContain('hreflang="de" href="https://staza.world/de/"');
    }
  });

  it("marks the current language", () => {
    expect(english).toMatch(/<a href="\/"[^>]*aria-current="page">EN/);
    expect(german).toMatch(/<a href="\/de\/"[^>]*aria-current="page">DE/);
    for (const page of [english, german]) expect(page.match(/aria-current/g)).toHaveLength(1);
  });
});
