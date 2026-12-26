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
    for (const { page, html } of pages) expect(html).toMatch(page === "imprint" ? /DE263207626/ : /45 (?:Tagen|days)/);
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
