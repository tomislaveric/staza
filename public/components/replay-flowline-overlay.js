import { pointAlongLine } from "../replay-flowline.js";

/**
 * The Flowline run drawn over the replay map: a start gate with the Flowline's name (it says "GO"
 * as the rider crosses it), a finish line that flashes on completion, and a ghost dot riding at
 * the previous best's pace. HTML over the canvas, kept in place with `map.project` like the
 * collectible moment. Presentation only: `update(frame)` gets the numbers from replay-flowline.js.
 */
export const createFlowlineOverlay = (container, map, { formatDistance = (meters) => `${(meters / 1000).toFixed(1)} km` } = {}) => {
  const document = container?.ownerDocument;
  if (!document || !map?.project) return { update: () => {}, destroy: () => {} };

  const root = document.createElement("div");
  root.className = "replay-run";
  root.hidden = true;
  root.setAttribute("aria-hidden", "true");
  root.innerHTML = `
    <span class="replay-run-gate" data-run-gate><span class="replay-run-gate-bar"></span><span class="replay-run-gate-label"><strong></strong><small></small></span></span>
    <span class="replay-run-finish" data-run-finish><span class="replay-run-gate-bar"></span></span>
    <span class="replay-run-ghost" data-run-ghost></span>
  `;
  container.append(root);
  const gate = root.querySelector("[data-run-gate]");
  const gateName = gate.querySelector("strong");
  const gateMeta = gate.querySelector("small");
  const finish = root.querySelector("[data-run-finish]");
  const ghost = root.querySelector("[data-run-ghost]");

  let current;
  let shownId;

  const placeAt = (element, coordinates) => {
    if (!coordinates) {
      element.hidden = true;
      return;
    }
    const point = map.project(coordinates);
    element.style.transform = `translate(${point.x}px, ${point.y}px)`;
  };

  const place = () => {
    if (!current) return;
    const { run, stats } = current;
    placeAt(gate, run.coordinates[0]);
    placeAt(finish, run.coordinates.at(-1));
    if (stats?.ghostFraction !== undefined) placeAt(ghost, pointAlongLine(run.coordinates, stats.ghostFraction));
  };

  /**
   * @param {undefined | { active, stats, presence }} frame the run at this moment: `active` from
   *   `activeFlowlineRun`, `stats` from `createRunStats(...).statsAt`, `presence` 0..1.
   */
  const update = (frame) => {
    current = frame && frame.presence > 0.001 ? { ...frame, run: frame.active.run } : undefined;
    if (!current) {
      root.hidden = true;
      shownId = undefined;
      return;
    }
    const { active, stats, presence, run } = current;
    if (shownId !== run.id) {
      shownId = run.id;
      gateName.textContent = run.name;
      gateMeta.textContent = formatDistance(run.lengthMeters);
    }
    root.hidden = false;
    root.style.opacity = String(presence);
    // "GO" for a moment as the rider crosses the gate, then the gate steps back.
    const go = active.phase === "run" && active.sinceStart < 0.9;
    gate.classList.toggle("is-go", go);
    gate.classList.toggle("is-passed", active.phase !== "approach" && !go);
    gateName.textContent = go ? "GO" : run.name;
    gateMeta.hidden = go;
    finish.classList.toggle("is-near", active.phase === "run" && stats.fraction > 0.75);
    finish.classList.toggle("is-done", active.phase === "result");
    ghost.hidden = stats.ghostFraction === undefined || active.phase === "approach";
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
