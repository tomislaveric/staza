import { describe, expect, it } from "vitest";
import { existsSync, readFileSync } from "node:fs";
import path from "node:path";
import { translateLandingTemplate } from "./landing/locales.js";

const read = (name: string): string => readFileSync(path.resolve("public/landing", name), "utf8");
const template = read("index.html");
const css = read("landing.css");
const scripts = ["landing.js", "night-map.js"].map(read);
const pages = (["en", "de"] as const).map((locale) => translateLandingTemplate(template, locale));

describe("landing page document", () => {
  it("has one h1, and every section is named by a heading", () => {
    expect(template.match(/<h1\b/g)).toHaveLength(1);
    const sections = [...template.matchAll(/<section\b[^>]*>/g)].map((match) => match[0]);
    expect(sections).toHaveLength(5);
    for (const section of sections) {
      const id = /aria-labelledby="([^"]+)"/.exec(section)?.[1];
      expect(template).toMatch(new RegExp(`<h[12] id="${id}">`));
    }
  });

  it("references only local files that exist", () => {
    const references = [...template.matchAll(/(?:src|href|poster)="(\/[^"]+\.\w+)"/g)].map((match) => match[1]!);
    expect(references.length).toBeGreaterThanOrEqual(10);
    for (const reference of references) expect(existsSync(path.resolve("public", `.${reference}`)), reference).toBe(true);
    const picture = /property="og:image" content="https:\/\/staza\.world(\/[^"]+)"/.exec(template)?.[1];
    expect(existsSync(path.resolve("public", `.${picture}`))).toBe(true);
  });

  it("loads nothing from other hosts and works under a strict content security policy", () => {
    expect(template).not.toMatch(/\bsrc="https?:/);
    expect(template).not.toMatch(/<style[\s>]|\sstyle="|\son\w+="/i);
    expect(template).not.toMatch(/<script(?![^>]*\bsrc=)/i);
    expect(css).not.toMatch(/url\(|@import/);
    for (const script of scripts) expect(script).not.toMatch(/fetch\(|https?:|localStorage|document\.cookie/);
  });

  it("credits the map data next to the films", () => {
    for (const name of ["OpenFreeMap", "OpenMapTiles", "OpenStreetMap"]) expect(template).toContain(name);
  });
});

describe("landing page content", () => {
  it("has nothing left of the former game and its web app", () => {
    for (const page of pages) {
      expect(page).not.toMatch(/\bXP\b|quest|\blevel|skill|play\.staza\.world|sign-in|waitlist|Warteliste/i);
    }
  });

  it("says that the app is coming, without a link to a store", () => {
    for (const page of pages) expect(page).not.toMatch(/apps\.apple\.com|play\.google\.com|testflight/i);
    expect(pages[0]).toContain('<p class="store">Coming soon to the App Store</p>');
    expect(pages[1]).toContain('<p class="store">Bald im App Store</p>');
  });

  it("says that the flashlight is not in the app yet", () => {
    expect(pages[0]).toContain("The flashlight will come to the app later.");
    expect(pages[1]).toContain("Die Taschenlampe kommt später in die App.");
  });
});
