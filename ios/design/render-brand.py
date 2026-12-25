#!/usr/bin/env python3
"""Draws the app icon and the logo from the S-shaped trail, for the app and the landing page. Needs rsvg-convert (brew install librsvg).

Usage: python3 ios/design/render-brand.py
"""
import pathlib
import subprocess

ASSETS = pathlib.Path(__file__).resolve().parent.parent / "Staza/Resources/Assets.xcassets"
# The trail in the 80 x 80 box of public/assets/favicon.svg, from its head (top) to its start.
TRAIL = "M56.6667 16.6667C56.6667 16.6667 23.3333 16.6667 23.3333 30C23.3333 43.3333 56.6667 43.3333 56.6667 56.6667C56.6667 70 23.3333 70 23.3333 70"
HEAD, START = (56.6667, 16.6667), (23.3333, 70)
# Same values as StazaColor.
CORE, GOLD, GLOW = "#FFF6E0", "#FFBE4D", "#FF9A1F"
NIGHT, NIGHT_EDGE = "#15110C", "#070709"


def tube(core=CORE, gold=GOLD, glow=GLOW, start="#E8962A", halo=1.0):
    """The trail as a neon tube. The head is brighter than the start."""
    def dot(place, radius, fill, extra=""):
        return f'<circle cx="{place[0]}" cy="{place[1]}" r="{radius}" fill="{fill}" {extra}/>'

    def line(width, stroke, extra=""):
        return f'<path d="{TRAIL}" fill="none" stroke="{stroke}" stroke-width="{width}" stroke-linecap="round" {extra}/>'

    return f"""
  <defs>
    <linearGradient id="tube" gradientUnits="userSpaceOnUse" x1="0" y1="16" x2="0" y2="70">
      <stop offset="0" stop-color="{gold}"/><stop offset="1" stop-color="{start}"/></linearGradient>
    <linearGradient id="core" gradientUnits="userSpaceOnUse" x1="0" y1="16" x2="0" y2="70">
      <stop offset="0" stop-color="{core}"/><stop offset="1" stop-color="{core}" stop-opacity="0.72"/></linearGradient>
    <radialGradient id="head"><stop offset="0.35" stop-color="{core}"/><stop offset="0.75" stop-color="{gold}"/><stop offset="1" stop-color="{gold}"/></radialGradient>
    <radialGradient id="foot"><stop offset="0.1" stop-color="{core}" stop-opacity="0.85"/><stop offset="0.7" stop-color="{start}"/><stop offset="1" stop-color="{start}"/></radialGradient>
    <filter id="wide" filterUnits="userSpaceOnUse" x="-20" y="-20" width="120" height="120"><feGaussianBlur stdDeviation="4.2"/></filter>
    <filter id="near" filterUnits="userSpaceOnUse" x="-20" y="-20" width="120" height="120"><feGaussianBlur stdDeviation="1.5"/></filter>
    <filter id="soft" filterUnits="userSpaceOnUse" x="-20" y="-20" width="120" height="120"><feGaussianBlur stdDeviation="0.35"/></filter>
  </defs>
  <g filter="url(#wide)" opacity="{0.55 * halo}">{line(9, glow)}{dot(HEAD, 11, glow)}{dot(START, 7, glow)}</g>
  <g filter="url(#near)" opacity="{0.75 * halo}">{line(6.6, glow)}{dot(HEAD, 7.6, gold)}{dot(START, 7, glow)}</g>
  {line(5.3, "url(#tube)")}{dot(START, 6, "url(#foot)")}
  <g filter="url(#soft)">{line(2.1, "url(#core)")}</g>{dot(HEAD, 6.6, "url(#head)")}"""


def render(svg, path, width):
    subprocess.run(["rsvg-convert", "-w", str(width), "-o", str(path)], input=svg.encode(), check=True)


def icon(name, background, **colors):
    # The S stands where it always stood in the icon, a little larger.
    scale = 10.6
    svg = f"""<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 1024 1024">
<defs><radialGradient id="night" cx="0.56" cy="0.42" r="0.75"><stop offset="0" stop-color="{NIGHT}"/><stop offset="1" stop-color="{NIGHT_EDGE}"/></radialGradient></defs>
{background}<g transform="translate({512 - 40 * scale} {512 - 43.3333 * scale}) scale({scale})">{tube(**colors)}</g></svg>"""
    render(svg, ASSETS / "AppIcon.appiconset" / name, 1024)


def logo():
    """S and word, with room for the shine: 4 units more on every side than public/assets/logo-full.svg."""
    source = pathlib.Path(__file__).resolve().parents[2] / "public/assets/logo-full.svg"
    word = [line for line in source.read_text().splitlines() if line.startswith("<path")][-1]
    svg = f"""<svg xmlns="http://www.w3.org/2000/svg" viewBox="-4 -4 122 56">
<g transform="translate(0 0) scale(0.6)">{tube(halo=0.8)}</g>{word}</svg>"""
    render(svg, ASSETS / "StazaLogo.imageset" / "logo.png", 1220)


def mark():
    """The S alone, for the sign-in screen."""
    svg = f"""<svg xmlns="http://www.w3.org/2000/svg" viewBox="7 0 66 86">{tube(halo=0.9)}</svg>"""
    render(svg, ASSETS / "StazaMark.imageset" / "mark.png", 792)


def web():
    """Logo and icon of the landing page. The word stays the last line that starts with a path: `logo` reads it."""
    assets = pathlib.Path(__file__).resolve().parents[2] / "public/assets"
    word = [line for line in (assets / "logo-full.svg").read_text().splitlines() if line.startswith("<path")][-1]
    (assets / "logo-full.svg").write_text(f"""<svg xmlns="http://www.w3.org/2000/svg" width="122" height="56" viewBox="-4 -4 122 56">
<g transform="scale(0.6)">{tube(halo=0.8)}</g>
{word}
</svg>
""")
    (assets / "favicon.svg").write_text(f"""<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 3.3333 80 80">{tube(halo=0.6)}</svg>
""")


if __name__ == "__main__":
    icon("AppIcon-1024.png", '<rect width="1024" height="1024" fill="url(#night)"/>')
    # The system puts its own dark background behind this one.
    icon("AppIcon-dark-1024.png", "")
    # Only the brightness counts; the system adds the colour.
    icon("AppIcon-tinted-1024.png", '<rect width="1024" height="1024" fill="#000"/>', core="#FFFFFF", gold="#C4C4C4", glow="#8A8A8A", start="#A0A0A0")
    logo()
    mark()
    web()
