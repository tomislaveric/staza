import { stopDurationLabel } from "../replay-stops.js";

const ICONS = {
  break: '<svg viewBox="0 0 24 24" width="20" height="20" fill="none" stroke="currentColor" stroke-width="1.6" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><path d="M4 9h12v4a5 5 0 0 1-5 5H9a5 5 0 0 1-5-5V9Z"/><path d="M16 10h1.5a2.5 2.5 0 0 1 0 5H16"/><path d="M8 3.5c0 1 1 1 1 2M12 3.5c0 1 1 1 1 2"/><path d="M5 21h10"/></svg>',
  pause: '<svg viewBox="0 0 24 24" width="18" height="18" fill="none" stroke="currentColor" stroke-width="1.8" stroke-linecap="round" aria-hidden="true"><path d="M9 6v12M15 6v12"/></svg>'
};

/** Seconds of playback before a stop's beat appears and after it fades. */
const LEAD_SECONDS = 0.4;
const TAIL_SECONDS = 0.8;

const clamp = (value, min = 0, max = 1) => Math.min(max, Math.max(min, value));
const smoothstep = (edge0, edge1, x) => {
  const t = clamp((x - edge0) / (edge1 - edge0));
  return t * t * (3 - 2 * t);
};

/**
 * The beat for one stop at the current playback position, or undefined. `secondsFrom(ms)` is
 * the wall-clock playback seconds from that activity timestamp to now (negative before it).
 * `fill` runs 0..1 through the stop's real duration, like a clock hand.
 */
export const activeStopBeat = (stops, timestampMs, secondsFrom) => {
  for (const stop of stops) {
    if (stop.kind === "short") continue;
    const fromStart = secondsFrom(stop.startMs);
    const fromEnd = secondsFrom(stop.endMs);
    if (fromStart < -LEAD_SECONDS || fromEnd > TAIL_SECONDS) continue;
    return {
      stop,
      fill: clamp((timestampMs - stop.startMs) / Math.max(1, stop.endMs - stop.startMs)),
      presence: smoothstep(-LEAD_SECONDS, 0, fromStart) * (1 - smoothstep(TAIL_SECONDS * 0.4, TAIL_SECONDS, fromEnd))
    };
  }
  return undefined;
};

export const stopTitle = (stop) => (stop.kind === "break" ? "Break" : "Stop");

/**
 * Stops on the replay map, as HTML over the canvas kept in place with `map.project`:
 *  - while the rider is stopped: a medallion (cup for breaks, pause sign for shorter stops)
 *    whose ring fills like a clock, and a label "Break · 38 min";
 *  - afterwards: a small marker that stays, so the finished replay shows where the breaks were.
 */
export const createStopOverlay = (container, map, stops) => {
  const document = container?.ownerDocument;
  const marked = stops.filter((stop) => stop.kind !== "short");
  if (!document || !map?.project || marked.length === 0) return { update: () => {}, destroy: () => {} };

  const layer = document.createElement("div");
  layer.className = "replay-stops";
  layer.setAttribute("aria-hidden", "true");
  container.append(layer);

  const markers = marked.map((stop) => {
    const element = document.createElement("span");
    element.className = `replay-stop-marker is-${stop.kind}`;
    element.innerHTML = ICONS[stop.kind];
    element.hidden = true;
    layer.append(element);
    return { stop, element };
  });

  const beat = document.createElement("div");
  beat.className = "replay-stop-beat";
  beat.hidden = true;
  beat.innerHTML = `
    <span class="replay-stop-clock"></span>
    <span class="replay-stop-medallion"></span>
    <span class="replay-stop-label"><strong></strong><small></small></span>
  `;
  layer.append(beat);
  const clock = beat.querySelector(".replay-stop-clock");
  const medallion = beat.querySelector(".replay-stop-medallion");
  const label = beat.querySelector(".replay-stop-label");
  const title = label.querySelector("strong");
  const meta = label.querySelector("small");

  let active;
  let shownStop;
  let timestamp = -Infinity;

  const project = (stop) => map.project([stop.longitude, stop.latitude]);
  const place = () => {
    for (const { stop, element } of markers) {
      const visible = timestamp > stop.endMs && stop !== active?.stop;
      element.hidden = !visible;
      if (!visible) continue;
      const point = project(stop);
      element.style.transform = `translate(${point.x}px, ${point.y}px) translate(-50%, -50%)`;
    }
    if (!active) return;
    const point = project(active.stop);
    beat.style.transform = `translate(${point.x}px, ${point.y}px)`;
    const width = label.offsetWidth, offset = 30, margin = 8;
    label.style.transform = point.x + offset + width <= container.clientWidth - margin
      ? `translate(${offset}px, -50%)`
      : `translate(${-offset - width}px, -50%)`;
  };

  const update = (timestampMs, beatState) => {
    timestamp = timestampMs;
    active = beatState;
    if (!active) {
      beat.hidden = true;
      shownStop = undefined;
    } else {
      if (shownStop !== active.stop) {
        shownStop = active.stop;
        medallion.innerHTML = ICONS[active.stop.kind];
        title.textContent = stopTitle(active.stop);
        meta.textContent = ` · ${stopDurationLabel(active.stop.durationMs)}`;
        beat.classList.toggle("is-break", active.stop.kind === "break");
      }
      beat.hidden = active.presence <= 0.001;
      beat.style.opacity = String(active.presence);
      clock.style.setProperty("--fill", `${active.fill}turn`);
    }
    place();
  };

  map.on?.("move", place);
  return {
    update,
    destroy: () => {
      map.off?.("move", place);
      layer.remove();
    }
  };
};
