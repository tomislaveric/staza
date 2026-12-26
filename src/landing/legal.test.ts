import { readFileSync } from "node:fs";
import path from "node:path";
import { describe, expect, it } from "vitest";
import { fillLegalTemplate, legalPages, legalPaths } from "./legal.js";
import { translateLandingTemplate } from "./locales.js";

const read = (name: string): string => readFileSync(path.resolve("public/landing", name), "utf8");
const landing = read("index.html"), template = read("legal.html");
const locales = ["en", "de"] as const;
const pages = legalPages.flatMap((page) => locales.map((locale) => ({
  page, locale, html: translateLandingTemplate(fillLegalTemplate(template, page, locale), locale)
})));

describe("imprint and privacy policy", () => {
  it("name who is responsible, with address and email", () => {
    for (const { html } of pages) {
      for (const text of ["Tomislav Eric", "Teutschneureuter Str. 63b", "76149 Karlsruhe", "mailto:hello@staza.world"]) expect(html).toContain(text);
    }
  });

  it("name the VAT ID in the imprint and the retention of the log files in the policy", () => {
    for (const { page, html } of pages) {
      if (page !== "appPrivacy") expect(html).toMatch(page === "imprint" ? /DE263207626/ : /45 (?:Tagen|days)/);
    }
  });

  it("name everyone the app shares data with", () => {
    for (const { html } of pages.filter(({ page }) => page === "appPrivacy")) {
      for (const name of ["Contabo GmbH", "ALL-INKL.COM", "Hyperknot Software Kft.", "Cloudflare", "Apple", "Garmin"]) expect(html).toContain(name);
      expect(html).not.toContain("Strava");
    }
  });

  it("name the periods after which the server deletes sign-in data", () => {
    for (const { html } of pages.filter(({ page }) => page === "appPrivacy")) expect(html).toMatch(/24 (?:Stunden|hours)[\s\S]*90 (?:Tage|days)/);
  });

  it("say that the Garmin import is only planned", () => {
    const [english, german] = locales.map((locale) => pages.find((each) => each.page === "appPrivacy" && each.locale === locale)!.html);
    expect(english).toContain("not available yet");
    expect(german).toContain("noch nicht verfügbar");
    expect(english).toContain("not ask for health data");
    expect(german).toContain("Gesundheitsdaten wie Schlaf oder Stress fragen wir nicht an");
  });

  it("lead from the policy of the website to the policy of the app", () => {
    for (const { locale, html } of pages.filter(({ page }) => page === "privacy")) {
      expect(html.match(new RegExp(`href="${legalPaths.appPrivacy[locale]}"`, "g"))!.length).toBeGreaterThan(1);
    }
  });

  it("leave no placeholder behind", () => {
    for (const { html } of pages) expect(html).not.toMatch(/\{\{/);
  });

  it("are linked from the landing page and from each other, in the same language", () => {
    for (const locale of locales) {
      const sources = [translateLandingTemplate(landing, locale), ...pages.filter((each) => each.locale === locale).map((each) => each.html)];
      for (const html of sources) for (const page of legalPages) expect(html).toContain(`<a href="${legalPaths[page][locale]}">`);
    }
  });

  it("switch to the same page in the other language", () => {
    for (const { page, html } of pages) for (const locale of locales) expect(html).toContain(`href="${legalPaths[page][locale]}" lang="${locale}"`);
  });

  // The policy promises this. Whoever changes it has to change the policy as well.
  it("keep the promise: nothing is stored and nothing comes from other hosts", () => {
    for (const html of [landing, template]) expect(html).not.toMatch(/(?:\bsrc|\bposter)="(?:https?:)?\/\//);
    for (const script of ["landing.js", "night-map.js"]) {
      expect(read(script)).not.toMatch(/cookie|localStorage|sessionStorage|indexedDB|fetch\(|sendBeacon|https?:/);
    }
  });
});
