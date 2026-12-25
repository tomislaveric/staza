/**
 * Behaviour of the landing page: films, the world that lights up while scrolling, and the flashlight.
 * No dependencies, no requests to other hosts, nothing is stored.
 */
import { NightMap, clamp, windingLine } from "./night-map.js";

const calm = window.matchMedia("(prefers-reduced-motion: reduce)");
const ease = (x) => { const t = clamp(x); return t * t * (3 - 2 * t); };

/** Calls `change(true | false)` when the element comes to or leaves the screen. */
const watch = (element, change, options) => new IntersectionObserver((entries) => change(entries[entries.length - 1].isIntersecting), options).observe(element);

// The start film runs once. Without it, its last picture is there.
const startFilm = document.querySelector("#start-film");
const showLastPicture = () => {
  startFilm.removeAttribute("src");
  startFilm.load();
  startFilm.classList.add("is-ready");
};
startFilm.addEventListener("playing", () => startFilm.classList.add("is-ready"), { once: true });
if (calm.matches || startFilm.error) showLastPicture();
else {
  startFilm.addEventListener("error", showLastPicture, { once: true });
  startFilm.play().catch(showLastPicture);
}

// The phone: the same ride in four styles. A switch goes on at the same moment of the ride.
const ride = document.querySelector("#video"), pause = document.querySelector("#ride-pause");
const films = new Map([...ride.querySelectorAll("video")].map((film) => [film.dataset.ride, film]));
let wanted = "sodium", shown = films.get(wanted), playing = !calm.matches, onScreen = false;

const updateRide = () => {
  pause.textContent = playing ? pause.dataset.pause : pause.dataset.play;
  if (playing && onScreen) shown.play().catch(() => { playing = false; pause.textContent = pause.dataset.play; });
  else shown.pause();
};
const showFilm = (film) => {
  if (film === shown || film !== films.get(wanted)) return;
  // The old one stays below until the new one covers it.
  const old = shown;
  shown = film;
  film.classList.add("is-shown");
  old.classList.remove("is-shown");
  old.pause();
  updateRide();
};
const chooseStyle = (style) => {
  wanted = style;
  ride.dataset.style = style;
  const film = films.get(style);
  if (film === shown) return;
  film.preload = "auto";
  const catchUp = () => {
    if (film !== films.get(wanted)) return;
    film.addEventListener("seeked", () => showFilm(film), { once: true });
    // Without motion: the gate of light instead of the dark beginning.
    film.currentTime = calm.matches && shown.currentTime === 0 ? 3.6 : shown.currentTime + 0.02;
  };
  if (film.readyState >= 2) catchUp();
  else {
    film.addEventListener("loadeddata", catchUp, { once: true });
    film.load();
  }
};
for (const input of ride.querySelectorAll("input")) {
  input.addEventListener("change", () => chooseStyle(input.value));
  // Browsers keep the choice when the page is loaded again.
  if (input.checked && input.value !== wanted) chooseStyle(input.value);
}
pause.addEventListener("click", () => { playing = !playing; updateRide(); });
watch(ride.querySelector(".phone"), (visible) => { onScreen = visible; updateRide(); }, { threshold: 0.25 });

/** Draws while `step` asks for more and the canvas is on the screen. The browser stops it in hidden tabs. */
const drawLoop = (canvas, step) => {
  let visible = false, request = 0, last = 0;
  const run = (now) => {
    request = 0;
    const more = step(clamp((now - last) / 1000, 0, 0.25));
    last = now;
    if (more) wake();
  };
  const wake = () => {
    if (!visible || request) return;
    request = requestAnimationFrame(run);
  };
  watch(canvas, (now) => { visible = now; last = performance.now(); wake(); }, { rootMargin: "15% 0px" });
  new ResizeObserver(wake).observe(canvas);
  return wake;
};

// The world. Places in shares of the free part of the picture; home is where most trails begin.
const TRAILS = [
  { light: "sodium", points: [[0.47, 0.5], [0.55, 0.34], [0.67, 0.27], [0.75, 0.42], [0.65, 0.6], [0.54, 0.6], [0.47, 0.5]], places: [["peak", 0.38]] },
  { light: "aurora", points: [[0.47, 0.5], [0.38, 0.36], [0.27, 0.28], [0.15, 0.4], [0.2, 0.62], [0.33, 0.67], [0.47, 0.5]], places: [["castle", 0.42]] },
  { light: "neon", points: [[0.47, 0.5], [0.51, 0.27], [0.44, 0.1], [0.32, 0.1], [0.2, 0.03]], places: [["castle", 0.66]] },
  { light: "ember", points: [[0.47, 0.5], [0.6, 0.74], [0.75, 0.82], [0.89, 0.7], [0.96, 0.5]], places: [["pass", 0.62]] },
  { light: "sodium", points: [[0.75, 0.42], [0.84, 0.32], [0.93, 0.18], [0.81, 0.07], [0.67, 0.1], [0.61, 0.25]], places: [["pass", 0.36], ["peak", 0.72]] },
  { light: "neon", points: [[0.2, 0.62], [0.09, 0.7], [0.04, 0.9], [0.2, 0.96], [0.36, 0.86], [0.42, 0.66]], places: [["peak", 0.36]] },
  { light: "sodium", points: [[0.27, 0.28], [0.15, 0.19], [0.05, 0.12], [0.02, 0.32], [0.15, 0.4]], places: [["pass", 0.42]] }
];

const worldCanvas = document.querySelector("#world-map"), worldSection = document.querySelector("#world");
const world = new NightMap(worldCanvas);
let worldTrails = [], worldShare = 0;

const layOutWorld = () => {
  const portrait = world.width < world.height * 0.9, top = world.height * 0.12, bottom = world.height * (portrait ? 0.62 : 0.72);
  worldTrails = TRAILS.map((trail, index) => {
    const points = windingLine(trail.points.map(([x, y]) => [world.width * (0.03 + 0.94 * x), top + (bottom - top) * y]), index + 3);
    // Each starts before the one before it has finished.
    const start = index / (TRAILS.length + 0.6);
    return { ...trail, points, start, end: start + 1.6 / (TRAILS.length + 0.6), places: trail.places.map(([kind, share]) => {
      const [x, y] = points[Math.floor(points.length * share)];
      return { kind, share, x, y: y - 10, name: worldCanvas.dataset[kind] };
    }) };
  });
};

const drawWorld = (seconds) => {
  if (world.resize()) layOutWorld();
  if (!world.width) return false;
  const box = worldSection.getBoundingClientRect(), way = box.height - window.innerHeight;
  // The first trail starts a little before the picture stands still, and the last part of the way shows it finished.
  const target = calm.matches ? 1 : clamp((window.innerHeight * 0.45 - box.top) / Math.max(1, way * 0.88 + window.innerHeight * 0.45));
  worldShare += (target - worldShare) * (calm.matches ? 1 : 1 - Math.exp(-seconds * 7));
  if (Math.abs(target - worldShare) < 0.0005) worldShare = target;

  world.begin();
  const reach = Math.sqrt(world.width * world.height) * 0.105;
  const shares = worldTrails.map(({ start, end }) => clamp((worldShare - start) / (end - start)));
  worldTrails.forEach(({ points, light }, index) => {
    const count = points.length * shares[index], pace = Math.round(reach / 8);
    for (let i = 0; i < count; i += pace) world.shine(points[i][0], points[i][1], reach, light, 0.24);
  });
  world.reveal(0.2);
  worldTrails.forEach(({ points, light }, index) => world.trail(points, shares[index], light));
  worldTrails.forEach(({ places, light }, index) => {
    for (const place of places) {
      const age = (shares[index] - place.share) * 7;
      world.place(place, light, ease(age * 3), { lit: true, name: place.name, ring: clamp(age) });
    }
  });
  return worldShare !== target;
};
const wakeWorld = drawLoop(worldCanvas, drawWorld);
window.addEventListener("scroll", wakeWorld, { passive: true });

// The flashlight. What was found keeps glimmering, as planned for the app.
const HIDDEN = [["castle", 0.2, 0.3], ["peak", 0.71, 0.25], ["pass", 0.9, 0.66], ["castle", 0.55, 0.72], ["peak", 0.12, 0.78]];
const torchCanvas = document.querySelector("#torch-map"), found = document.querySelector("#torch-found");
const torch = new NightMap(torchCanvas);
const hidden = HIDDEN.map(([kind, x, y]) => ({ kind, share: [x, y], glow: 0, ring: 1, isFound: false, name: torchCanvas.dataset[kind] }));
let beam = null, aim = null, demo = calm.matches ? 1 : 0;

const tellFound = () => {
  const count = hidden.filter((place) => place.isFound).length;
  found.textContent = count === hidden.length ? found.dataset.done : found.dataset.found.replace("{found}", count).replace("{all}", hidden.length);
};
const beamSize = () => clamp(Math.sqrt(torch.width * torch.height) * 0.19, 105, 200);

const drawTorch = (seconds) => {
  if (torch.resize()) for (const place of hidden) Object.assign(place, { x: place.share[0] * torch.width, y: place.share[1] * torch.height });
  if (!torch.width) return false;
  const { width, height } = torch;
  let moving = false;
  if (!aim) {
    // Until someone takes over, the light moves once by itself to show what it does.
    demo = Math.min(1, demo + seconds / 4.5);
    const t = ease(demo);
    beam = [width * (0.05 + 0.4 * t), height * (0.62 - 0.32 * Math.sin(t * Math.PI * 0.8))];
    moving = demo < 1;
  } else {
    const follow = calm.matches ? 1 : 1 - Math.exp(-seconds * 16);
    beam = beam.map((value, k) => value + (aim[k] - value) * follow);
    moving = Math.hypot(aim[0] - beam[0], aim[1] - beam[1]) > 0.3;
  }
  const size = beamSize();
  torch.begin();
  torch.shine(beam[0], beam[1], size * 1.25, "torch", 0.95);
  torch.reveal(0.17);
  for (const place of hidden) {
    const distance = Math.hypot(place.x - beam[0], place.y - 10 - beam[1]), inside = ease((size - distance) / (size * 0.45));
    if (aim && !place.isFound && distance < size * 0.5) {
      place.isFound = true;
      place.ring = calm.matches ? 1 : 0;
      tellFound();
    }
    if (place.ring < 1) { place.ring = Math.min(1, place.ring + seconds / 0.9); moving = true; }
    const glow = Math.max(inside, place.isFound ? 0.5 : 0);
    torch.place(place, place.isFound ? "sodium" : "torch", glow, { ring: place.ring, name: place.isFound ? place.name : "", size: 19 });
  }
  return moving;
};
const wakeTorch = drawLoop(torchCanvas, drawTorch);

const point = (event) => {
  const box = torchCanvas.getBoundingClientRect();
  // A finger hides what lies under it.
  const lift = event.pointerType === "touch" ? 46 : 0;
  aim = [clamp(event.clientX - box.left, 0, box.width), clamp(event.clientY - box.top - lift, 0, box.height)];
  wakeTorch();
};
torchCanvas.addEventListener("pointermove", point);
torchCanvas.addEventListener("pointerdown", point);
torchCanvas.addEventListener("keydown", (event) => {
  const step = { ArrowLeft: [-1, 0], ArrowRight: [1, 0], ArrowUp: [0, -1], ArrowDown: [0, 1] }[event.key];
  if (!step || !beam) return;
  event.preventDefault();
  const from = aim ?? beam;
  aim = [clamp(from[0] + step[0] * 36, 0, torch.width), clamp(from[1] + step[1] * 36, 0, torch.height)];
  wakeTorch();
});
tellFound();

for (const link of document.querySelectorAll(".languages a")) link.addEventListener("click", () => { if (location.hash) link.hash = location.hash; });
calm.addEventListener("change", () => { if (calm.matches) { playing = false; updateRide(); } wakeWorld(); wakeTorch(); });
