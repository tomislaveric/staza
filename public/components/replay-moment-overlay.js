import { momentLabel, momentVisuals } from "../replay-moment.js";

const CATEGORY_ICONS = new Set(["castle", "mountain_pass", "peak", "place", "viewpoint", "waterfall"]);

/** Category icon for the moment: muted (teal) while approaching, full colour once collected. */
export const momentIconUrl = (category, collected) => {
  if (CATEGORY_ICONS.has(category)) {
    const slug = category.replace("_", "-");
    return `/assets/collectible-${slug}${collected ? "" : "-muted"}.svg`;
  }
  return category === "landmark" ? "/assets/collectible-landmark.svg" : "/assets/collectible-coin.svg";
};

/**
 * The collectible moment drawn as one HTML element over the replay map, kept at the
 * collectible's screen position with `map.project` each frame. It sits above the map canvas,
 * so the rider's position dot can never cover it. Presentation only.
 */
export const createMomentOverlay = (container, map, { reduceMotion = false, formatNumber = (value) => String(value) } = {}) => {
  const document = container?.ownerDocument;
  if (!document || !map?.project) return { update: () => {}, destroy: () => {} };

  const root = document.createElement("div");
  root.className = "replay-moment";
  root.hidden = true;
  root.setAttribute("aria-hidden", "true");
  root.innerHTML = `
    <span class="replay-moment-ring"></span>
    <span class="replay-moment-medallion"><img alt="" width="18" height="18"></span>
    <span class="replay-moment-label"><strong></strong><small></small><span class="replay-moment-description" hidden></span></span>
    <span class="replay-moment-xp"></span>
  `;
  container.append(root);
  const ring = root.querySelector(".replay-moment-ring");
  const medallion = root.querySelector(".replay-moment-medallion");
  const icon = medallion.querySelector("img");
  const labelName = root.querySelector(".replay-moment-label strong");
  const labelMeta = root.querySelector(".replay-moment-label small");
  const label = root.querySelector(".replay-moment-label");
  const description = root.querySelector(".replay-moment-description");
  const xp = root.querySelector(".replay-moment-xp");

  let current;
  let labelOffset = 0;
  let shownId;
  let shownCollected;

  const place = () => {
    if (!current) return;
    const point = map.project(current.moment.coordinates);
    root.style.transform = `translate(${point.x}px, ${point.y}px)`;
    // The label goes right, else left, else below the medallion: never off the map.
    const width = label.offsetWidth, margin = 8;
    if (point.x + labelOffset + width <= container.clientWidth - margin) {
      label.style.transform = `translate(${labelOffset}px, -50%)`;
    } else if (point.x - labelOffset - width >= margin) {
      label.style.transform = `translate(${-labelOffset - width}px, -50%)`;
    } else {
      const left = Math.max(margin - point.x, Math.min(-width / 2, container.clientWidth - margin - point.x - width));
      label.style.transform = `translate(${left}px, ${labelOffset - 4}px)`;
    }
  };

  const update = (active) => {
    current = active;
    if (!active) {
      root.hidden = true;
      shownId = undefined;
      return;
    }
    const { moment } = active;
    const visuals = momentVisuals(active, { reduceMotion });
    if (shownId !== moment.id) {
      shownId = moment.id;
      shownCollected = undefined;
      labelName.textContent = moment.name;
      const full = momentLabel(moment.name, moment.elevationMeters, formatNumber);
      labelMeta.textContent = full === moment.name ? "" : full.slice(moment.name.length);
      description.textContent = moment.description ?? "";
      xp.textContent = moment.repeat ? "Revisited" : `+${formatNumber(moment.xp)} XP`;
      root.classList.toggle("is-revisit", moment.repeat);
    }
    if (shownCollected !== visuals.collected) {
      shownCollected = visuals.collected;
      icon.src = momentIconUrl(moment.category, visuals.collected);
      root.classList.toggle("is-collected", visuals.collected);
    }
    root.hidden = visuals.presence <= 0.001;
    root.style.opacity = String(visuals.presence);
    medallion.style.transform = `translate(-50%, -50%) scale(${visuals.iconScale})`;
    ring.style.transform = `translate(-50%, -50%) scale(${visuals.iconScale * visuals.ringScale})`;
    ring.style.opacity = String(visuals.ringOpacity);
    // The label stays clear of the medallion as it grows.
    label.style.opacity = String(visuals.labelOpacity);
    // The place card line joins the label during the collect beat; place() measures it below.
    description.hidden = !moment.description || visuals.descriptionOpacity <= 0.001;
    description.style.opacity = String(visuals.descriptionOpacity);
    labelOffset = 14 * visuals.iconScale + 8;
    xp.style.opacity = String(visuals.xpOpacity);
    xp.style.transform = `translate(-50%, calc(-100% - ${14 * visuals.iconScale + 6 + 34 * visuals.xpRise}px))`;
    place();
  };

  map.on?.("move", place);
  return {
    update,
    destroy: () => {
      map.off?.("move", place);
      root.remove();
    }
  };
};
