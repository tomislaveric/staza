/**
 * An invented map at night: height lines, towns made of street lamps, and trails that light up what lies around them.
 * Drawn on a canvas and always the same, because its random numbers are not random.
 */

export const LIGHTS = { sodium: [255, 184, 72], neon: [72, 226, 255], aurora: [96, 255, 182], ember: [255, 120, 58], torch: [255, 240, 208] };
const rgba = ([r, g, b], alpha) => `rgba(${r},${g},${b},${alpha})`;
const clamp = (value, low = 0, high = 1) => Math.min(high, Math.max(low, value));

const random = (seed) => () => {
  seed = (seed + 0x6d2b79f5) | 0;
  let t = Math.imul(seed ^ (seed >>> 15), 1 | seed);
  t = (t + Math.imul(t ^ (t >>> 7), 61 | t)) ^ t;
  return ((t ^ (t >>> 14)) >>> 0) / 4294967296;
};

const HILLS = [
  [0.7, 0.2, 0.2, 1], [0.9, 0.34, 0.16, 0.7], [0.15, 0.24, 0.22, 0.95], [0.32, 0.12, 0.13, 0.55], [0.1, 0.78, 0.2, 0.8],
  [0.3, 0.92, 0.16, 0.5], [0.78, 0.72, 0.18, 0.85], [0.97, 0.88, 0.16, 0.7], [0.55, 0.98, 0.14, 0.5], [0.52, 0.02, 0.13, 0.5]
];
const TOWNS = [[0.47, 0.5, 1.5], [0.22, 0.52, 0.8], [0.62, 0.62, 0.75], [0.86, 0.55, 0.8], [0.4, 0.27, 0.65], [0.86, 0.1, 0.7], [0.36, 0.76, 0.7], [0.05, 0.42, 0.6], [0.6, 0.85, 0.55], [0.6, 0.36, 0.5]];

/** Pairs of towns. */
const ROADS = [[0, 1], [0, 2], [0, 4], [0, 6], [0, 9], [2, 3], [2, 8], [9, 5], [9, 3], [1, 7], [1, 6], [4, 7], [6, 8], [4, 9], [5, 3]];

/** The part of the world that never changes: drawn once in white, coloured later by the light that falls on it. */
const drawGround = (context, width, height) => {
  const unit = Math.sqrt(width * height), next = random(7);
  context.lineCap = "round";

  const cell = Math.max(7, unit / 130), columns = Math.ceil(width / cell) + 1, rows = Math.ceil(height / cell) + 1;
  const heights = new Float32Array(columns * rows);
  for (let row = 0; row < rows; row += 1) {
    for (let column = 0; column < columns; column += 1) {
      const x = column * cell, y = row * cell;
      let sum = 0.05 * Math.sin(x / unit * 19 + Math.sin(y / unit * 13)) + 0.04 * Math.cos(y / unit * 23 + x / unit * 7);
      for (const [hx, hy, size, top] of HILLS) {
        const dx = (x - hx * width) / (size * unit), dy = (y - hy * height) / (size * unit);
        sum += top * Math.exp(-2.6 * (dx * dx + dy * dy));
      }
      heights[row * columns + column] = sum;
    }
  }
  for (let level = 1; level < 11; level += 1) {
    const at = level * 0.1;
    context.strokeStyle = `rgba(255,255,255,${level % 4 === 0 ? 0.7 : 0.42})`;
    context.lineWidth = level % 4 === 0 ? 1.3 : 0.9;
    context.beginPath();
    for (let row = 0; row < rows - 1; row += 1) {
      for (let column = 0; column < columns - 1; column += 1) {
        const i = row * columns + column, x = column * cell, y = row * cell;
        const a = heights[i], b = heights[i + 1], c = heights[i + columns + 1], d = heights[i + columns], cuts = [];
        if (a > at !== b > at) cuts.push(x + cell * (at - a) / (b - a), y);
        if (b > at !== c > at) cuts.push(x + cell, y + cell * (at - b) / (c - b));
        if (d > at !== c > at) cuts.push(x + cell * (at - d) / (c - d), y + cell);
        if (a > at !== d > at) cuts.push(x, y + cell * (at - a) / (d - a));
        for (let cut = 0; cut + 3 < cuts.length; cut += 4) {
          context.moveTo(cuts[cut], cuts[cut + 1]);
          context.lineTo(cuts[cut + 2], cuts[cut + 3]);
        }
      }
    }
    context.stroke();
  }

  // Country roads: a thin line with a lamp now and then.
  ROADS.forEach(([from, to], index) => {
    const [a, b] = [TOWNS[from], TOWNS[to]], middle = [(a[0] + b[0]) / 2 + (next() - 0.5) * 0.09, (a[1] + b[1]) / 2 + (next() - 0.5) * 0.09];
    const line = windingLine([a, middle, b].map(([x, y]) => [x * width, y * height]), index + 40);
    context.beginPath();
    for (const [x, y] of line) context.lineTo(x, y);
    context.strokeStyle = "rgba(255,255,255,0.4)";
    context.lineWidth = 1.2;
    context.stroke();
    context.fillStyle = "rgba(255,255,255,0.95)";
    for (let i = 2; i < line.length; i += 4) context.fillRect(line[i][0] - 0.8, line[i][1] - 0.8, 1.7, 1.7);
  });

  for (const [tx, ty, size] of TOWNS) {
    const radius = size * unit * 0.075, turn = next() * Math.PI, gap = Math.max(8, unit / 105), bend = (next() - 0.5) * 0.5;
    const count = Math.ceil(radius / gap);
    const edge = [next() * 6, next() * 6];
    for (const across of [0, 1]) {
      for (let line = -count; line <= count; line += 1) {
        const offset = (line + (next() - 0.5) * 0.35) * gap;
        context.beginPath();
        let drawing = false;
        const lamps = [];
        for (let along = -radius * 1.2; along <= radius * 1.2; along += gap / 3) {
          const p = across ? along : offset, q = across ? offset : along, angle = Math.atan2(q, p);
          const limit = radius * (0.82 + 0.16 * Math.sin(angle * 3 + edge[0]) + 0.1 * Math.sin(angle * 5 + edge[1]));
          if (Math.hypot(p, q) > limit) { drawing = false; continue; }
          const curved = turn + bend * Math.hypot(p, q) / radius;
          const x = tx * width + p * Math.cos(curved) - q * Math.sin(curved), y = ty * height + p * Math.sin(curved) + q * Math.cos(curved);
          drawing ? context.lineTo(x, y) : context.moveTo(x, y);
          drawing = true;
          if (next() < 0.62) lamps.push([x, y]);
        }
        context.strokeStyle = "rgba(255,255,255,0.32)";
        context.lineWidth = line % 4 === 0 ? 1.6 : 0.8;
        context.stroke();
        for (const [x, y] of lamps) {
          context.fillStyle = `rgba(255,255,255,${0.6 + next() * 0.4})`;
          context.fillRect(x - 1, y - 1, 2, 2);
        }
      }
    }
  }
};

/** Outlines of places, about 2 units wide, standing on y = 0. */
const SHAPES = {
  peak: "M-1.15 0L-.25-1.45L.12-.86L.42-1.2L1.15 0Z M-.55-.97L-.25-.72L.02-1.02",
  pass: "M-1.35 0L-.68-1.4L0-.62L.68-1.4L1.35 0 M-.42 0C.55-.08.42-.24 0-.29S-.22-.52 0-.6",
  castle: "M-1 0V-1.35H-.8V-1.17H-.62V-1.35H-.42V-.8H-.2V-.95H0V-.8H.2V-.95H.42V-1.65H.62V-1.47H.8V-1.65H1V0Z M-.18 0V-.32A.18.18 0 0 1 .18-.32V0"
};
const paths = Object.fromEntries(Object.entries(SHAPES).map(([kind, path]) => [kind, new Path2D(path)]));

const makeCanvas = (width, height) => Object.assign(document.createElement("canvas"), { width, height });

export class NightMap {
  constructor(canvas) {
    this.canvas = canvas;
    this.context = canvas.getContext("2d");
    this.stamps = new Map();
    this.width = 0;
  }

  /** True when the size changed and everything has to be laid out again. */
  resize() {
    const { width, height } = this.canvas.getBoundingClientRect(), scale = Math.min(window.devicePixelRatio || 1, 2);
    if (!width || (this.width === width && this.height === height && this.scale === scale)) return false;
    Object.assign(this, { width, height, scale });
    this.canvas.width = Math.round(width * scale);
    this.canvas.height = Math.round(height * scale);
    this.ground = makeCanvas(this.canvas.width, this.canvas.height);
    const ground = this.ground.getContext("2d");
    ground.scale(scale, scale);
    drawGround(ground, width, height);
    this.light = makeCanvas(this.canvas.width, this.canvas.height);
    this.lightContext = this.light.getContext("2d");
    return true;
  }

  begin() {
    const { context, lightContext, width, height, scale } = this;
    for (const each of [context, lightContext]) {
      each.setTransform(scale, 0, 0, scale, 0, 0);
      each.globalCompositeOperation = "source-over";
      each.globalAlpha = 1;
      each.clearRect(0, 0, width, height);
    }
    context.globalAlpha = 0.085;
    context.drawImage(this.ground, 0, 0, width, height);
    context.globalAlpha = 1;
  }

  /** Light that falls on the ground. Counts for everything between `begin` and `reveal`. */
  shine(x, y, radius, light, strength = 1) {
    let stamp = this.stamps.get(light);
    if (!stamp) {
      stamp = makeCanvas(128, 128);
      const context = stamp.getContext("2d"), gradient = context.createRadialGradient(64, 64, 0, 64, 64, 64);
      for (const [stop, alpha] of [[0, 1], [0.35, 0.72], [0.7, 0.2], [1, 0]]) gradient.addColorStop(stop, rgba(LIGHTS[light], alpha));
      context.fillStyle = gradient;
      context.fillRect(0, 0, 128, 128);
      this.stamps.set(light, stamp);
    }
    this.lightContext.globalAlpha = strength;
    this.lightContext.drawImage(stamp, x - radius, y - radius, radius * 2, radius * 2);
  }

  reveal(haze = 0.1) {
    const { context, lightContext, light, ground, width, height } = this;
    context.globalAlpha = haze;
    context.drawImage(light, 0, 0, width, height);
    lightContext.globalAlpha = 1;
    lightContext.globalCompositeOperation = "destination-in";
    lightContext.drawImage(ground, 0, 0, width, height);
    lightContext.globalCompositeOperation = "source-over";
    context.globalAlpha = 1;
    context.globalCompositeOperation = "lighter";
    // Twice: lamps shine, they are not just lit.
    context.drawImage(light, 0, 0, width, height);
    context.drawImage(light, 0, 0, width, height);
    context.globalCompositeOperation = "source-over";
  }

  /** A glowing trail up to `share`, with its head while it is on the way. */
  trail(points, share, light) {
    const count = Math.floor(points.length * share);
    if (count < 2) return;
    const { context } = this, color = LIGHTS[light];
    context.beginPath();
    for (let i = 0; i < count; i += 1) context.lineTo(points[i][0], points[i][1]);
    context.lineJoin = context.lineCap = "round";
    context.globalCompositeOperation = "lighter";
    for (const [lineWidth, alpha] of [[34, 0.022], [26, 0.028], [19, 0.04], [13, 0.07], [8.5, 0.14], [4.5, 0.6]]) {
      context.lineWidth = lineWidth;
      context.strokeStyle = rgba(color, alpha);
      context.stroke();
    }
    context.lineWidth = 1.6;
    context.strokeStyle = "rgba(255,250,236,0.9)";
    context.stroke();
    if (share < 1) this.spark(points[count - 1], light);
    context.globalCompositeOperation = "source-over";
  }

  spark([x, y], light) {
    const { context } = this, gradient = context.createRadialGradient(x, y, 0, x, y, 30);
    for (const [stop, color] of [[0, "rgba(255,252,244,1)"], [0.16, "rgba(255,250,236,0.95)"], [0.3, rgba(LIGHTS[light], 0.55)], [1, rgba(LIGHTS[light], 0)]]) gradient.addColorStop(stop, color);
    context.fillStyle = gradient;
    context.fillRect(x - 30, y - 30, 60, 60);
  }

  /** The outline of a place. `glow` 0 to 1; `lit` gives it a bright core and its name. */
  place({ x, y, kind }, light, glow, { lit = false, name = "", ring = 1, size = 15 } = {}) {
    if (glow <= 0.01) return;
    const { context } = this, color = LIGHTS[light];
    context.save();
    context.translate(x, y);
    // Dark behind it, or the streets would run through the shape.
    const shade = context.createRadialGradient(0, -size * 0.7, 0, 0, -size * 0.7, size * 2.1);
    shade.addColorStop(0, `rgba(8,9,11,${0.8 * glow})`);
    shade.addColorStop(1, "rgba(8,9,11,0)");
    context.fillStyle = shade;
    context.fillRect(-size * 2.2, -size * 2.9, size * 4.4, size * 4.4);
    context.globalAlpha = glow;
    if (ring < 1) {
      context.strokeStyle = rgba(color, 1 - ring);
      context.lineWidth = 2;
      context.beginPath();
      context.arc(0, -size * 0.7, size * (1 + ring * 4), 0, Math.PI * 2);
      context.stroke();
    }
    context.save();
    context.scale(size, size);
    context.lineJoin = context.lineCap = "round";
    const strokes = lit ? [[0.5, rgba(color, 0.22)], [0.24, rgba(color, 0.75)], [0.085, "rgba(255,250,236,1)"]] : [[0.36, rgba(color, 0.13)], [0.09, rgba(color, 0.9)]];
    for (const [lineWidth, style] of strokes) {
      context.lineWidth = lineWidth;
      context.strokeStyle = style;
      context.stroke(paths[kind]);
    }
    context.restore();
    if (name) {
      context.font = "600 13px -apple-system, BlinkMacSystemFont, 'Segoe UI', Roboto, sans-serif";
      context.textAlign = "center";
      context.lineWidth = 4;
      context.strokeStyle = "rgba(8,9,11,0.85)";
      context.strokeText(name, 0, 19);
      context.fillStyle = "#ede9e2";
      context.fillText(name, 0, 19);
    }
    context.restore();
  }
}

/** A line through `points` that winds a little, like a road. A point about every 3 pixels. */
export const windingLine = (points, seed) => {
  const line = [], next = random(seed), phases = [next() * 6, next() * 6, next() * 6];
  const at = (i) => points[clamp(i, 0, points.length - 1)];
  let travelled = 0;
  for (let i = 0; i < points.length - 1; i += 1) {
    const [a, b, c, d] = [at(i - 1), at(i), at(i + 1), at(i + 2)], length = Math.hypot(c[0] - b[0], c[1] - b[1]), steps = Math.max(2, Math.round(length / 3));
    const normal = [-(c[1] - b[1]) / (length || 1), (c[0] - b[0]) / (length || 1)];
    for (let step = 0; step < steps; step += 1) {
      const t = step / steps;
      const spline = (k) => 0.5 * (2 * b[k] + (c[k] - a[k]) * t + (2 * a[k] - 5 * b[k] + 4 * c[k] - d[k]) * t * t + (3 * b[k] - a[k] - 3 * c[k] + d[k]) * t * t * t);
      const s = travelled + t * length;
      // Nothing at the given points, so the line stays closed and without steps.
      const sway = Math.sin(Math.PI * t) * (4.5 * Math.sin(s / 17 + phases[0]) + 5.5 * Math.sin(s / 31 + phases[1]) + 2 * Math.sin(s / 8 + phases[2]));
      line.push([spline(0) + normal[0] * sway, spline(1) + normal[1] * sway]);
    }
    travelled += length;
  }
  line.push(points[points.length - 1]);
  return line;
};

export { clamp };
