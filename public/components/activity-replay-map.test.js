import { afterEach, beforeEach, describe, expect, it, vi } from "vitest";
import { createStazaMap } from "./shared/map/staza-map.js";
import { pointsToBounds } from "./shared/map/staza-map-utils.js";
import {
  activityCollectibleSources,
  activityFlowlineSources,
  mountReplayMap,
  replayTimestamp
} from "./activity-replay-map.js";

vi.mock("./shared/map/staza-map.js", () => ({ createStazaMap: vi.fn() }));
vi.mock("./shared/map/staza-route-layers.js", () => ({
  stazaRouteLayers: () => [],
  stazaSubduedRouteLayers: () => []
}));
vi.mock("./shared/map/staza-fartlek-layers.js", () => ({
  ensureFartlekLayers: vi.fn(),
  fartleksToFeatureCollection: () => ({ type: "FeatureCollection", features: [] }),
  setFartlekData: vi.fn()
}));
vi.mock("./shared/map/staza-collectible-layers.js", () => ({
  ensureCollectibleLayers: vi.fn(),
  loadCollectibleCategoryIcons: vi.fn(),
  setCollectibleData: vi.fn()
}));
vi.mock("./shared/map/staza-collectible-features.js", () => ({
  collectiblesToFeatureCollection: () => ({ type: "FeatureCollection", features: [] })
}));
vi.mock("./shared/map/staza-map-utils.js", () => ({
  lineFeature: () => ({ type: "Feature" }),
  pointFeature: () => ({ type: "Feature" }),
  pointsToBounds: vi.fn(() => undefined)
}));

const route = [
  { longitude: 0, latitude: 0, timestampMs: 1_000 },
  { longitude: 10, latitude: 20, timestampMs: 3_000 }
];

beforeEach(() => {
  const sources = new Map();
  const map = {
    addSource: (id, config) => sources.set(id, {
      ...config,
      setData(data) {
        this.data = data;
      }
    }),
    addLayer: vi.fn(),
    getSource: (id) => sources.get(id),
    fitBounds: vi.fn()
  };
  createStazaMap.mockResolvedValue({ map, ready: Promise.resolve(), destroy: vi.fn() });
});

afterEach(() => vi.unstubAllGlobals());

describe("replayTimestamp", () => {
  it("maps playback progress onto the activity's absolute time and clamps to the range", () => {
    const activity = { startedAt: 1_000, endedAt: 3_000 };

    expect(replayTimestamp(activity, 0)).toBe(1_000);
    expect(replayTimestamp(activity, 0.5)).toBe(2_000);
    expect(replayTimestamp(activity, 1)).toBe(3_000);
    expect(replayTimestamp(activity, 1.5)).toBe(3_000);
    expect(replayTimestamp(activity, -1)).toBe(1_000);
  });
});

describe("activityCollectibleSources", () => {
  const sources = [{ id: "c1", longitude: 0, latitude: 0 }];
  const events = [{ sourceId: "c1", activityTimestamp: 1_000 }];

  it("marks a collectible collected only after the historical event's feedback window", () => {
    const [pending] = activityCollectibleSources(sources, events, 1_200);
    const [collected] = activityCollectibleSources(sources, events, 3_000);

    expect(pending.activityCollected).toBe(false);
    expect(pending.activityPending).toBe(true);
    expect(collected.activityCollected).toBe(true);
    expect(collected.activityPending).toBe(false);
  });

  it("never claims global discovery so it cannot alter World visited state", () => {
    const [decorated] = activityCollectibleSources([{ id: "c1", found: true }], events, 3_000);

    expect(decorated.found).toBe(false);
  });
});

describe("activityFlowlineSources", () => {
  const completion = {
    fartlekId: "flowline-1",
    fartlekName: "Harbour Straight",
    fartlekGeometry: { type: "LineString", coordinates: [[8, 49], [8.1, 49.1]] },
    completedAtTimestampMs: 2_000
  };

  it("reveals a completed flowline at its completion timestamp and keeps it in the completed state", () => {
    expect(activityFlowlineSources([completion], 1_999)).toEqual([]);
    expect(activityFlowlineSources([completion], 2_000)).toEqual([{
      id: "flowline-1",
      name: "Harbour Straight",
      geometry: completion.fartlekGeometry,
      completed: true
    }]);
    expect(activityFlowlineSources([completion], 3_000)).toHaveLength(1);
  });

  it("skips older replay completions without saved geometry", () => {
    expect(activityFlowlineSources([{ ...completion, fartlekGeometry: undefined }], 3_000)).toEqual([]);
  });
});

describe("mountReplayMap replay lifecycle", () => {
  it("distinguishes replay start, pause, natural completion, and restart", async () => {
    const frames = new Map();
    let nextFrameId = 0;
    vi.stubGlobal("requestAnimationFrame", (callback) => {
      const id = ++nextFrameId;
      frames.set(id, callback);
      return id;
    });
    vi.stubGlobal("cancelAnimationFrame", (id) => frames.delete(id));

    const onReplayStart = vi.fn();
    const onReplayComplete = vi.fn();
    const player = await mountReplayMap({
      container: {},
      activity: {
        startedAt: 1_000,
        endedAt: 3_000,
        route
      },
      activityResult: {
        duration: 12,
        collectibles: [],
        events: [],
        fartlekCompletions: []
      },
      onReplayStart,
      onReplayComplete
    });

    player.play();
    expect(onReplayStart).toHaveBeenCalledTimes(1);
    player.pause();
    expect(onReplayComplete).not.toHaveBeenCalled();

    player.play();
    expect(onReplayStart).toHaveBeenCalledTimes(1);
    const firstFrameId = [...frames.keys()].at(-1);
    const firstFrame = frames.get(firstFrameId);
    frames.delete(firstFrameId);
    firstFrame(0);
    // Each frame advances at most 100 ms, so play frame by frame until the end.
    for (let now = 100; frames.size > 0 && now < 600_000; now += 100) {
      const id = [...frames.keys()].at(-1);
      const next = frames.get(id);
      frames.delete(id);
      next(now);
    }
    expect(onReplayComplete).toHaveBeenCalledTimes(1);

    player.play();
    expect(onReplayStart).toHaveBeenCalledTimes(2);
    player.pause();
    player.restart();
    expect(onReplayStart).toHaveBeenCalledTimes(3);
    expect(onReplayComplete).toHaveBeenCalledTimes(1);
    player.destroy();
  });
});

describe("mountReplayMap speed and skip", () => {
  const mountWithFrames = async (callbacks = {}) => {
    const frames = new Map();
    let nextFrameId = 0;
    vi.stubGlobal("requestAnimationFrame", (callback) => {
      const id = ++nextFrameId;
      frames.set(id, callback);
      return id;
    });
    vi.stubGlobal("cancelAnimationFrame", (id) => frames.delete(id));
    const player = await mountReplayMap({
      container: {},
      activity: { startedAt: 1_000, endedAt: 3_000, route },
      activityResult: { duration: 12, collectibles: [], events: [], fartlekCompletions: [] },
      ...callbacks
    });
    const framesToEnd = () => {
      let count = 0;
      for (let now = 0; frames.size > 0 && count < 100_000; now += 100, count += 1) {
        const id = [...frames.keys()].at(-1);
        const next = frames.get(id);
        frames.delete(id);
        next(now);
      }
      return count;
    };
    return { player, framesToEnd };
  };

  it("plays twice as fast at speed 2, and restarts at 1×", async () => {
    const { player, framesToEnd } = await mountWithFrames();
    player.play();
    const normal = framesToEnd();
    player.play();
    expect(player.speed).toBe(1);
    player.setSpeed(2);
    const fast = framesToEnd();
    expect(fast).toBeGreaterThan(normal / 2 - 3);
    expect(fast).toBeLessThan(normal / 2 + 3);
    player.play();
    expect(player.speed).toBe(1);
    player.destroy();
    vi.unstubAllGlobals();
  });

  it("skips to the end like a natural completion", async () => {
    const onReplayComplete = vi.fn();
    const onPlaybackStateChange = vi.fn();
    const onProgress = vi.fn();
    const { player } = await mountWithFrames({ onReplayComplete, onPlaybackStateChange, onProgress });
    player.play();
    player.skipToEnd();
    expect(onReplayComplete).toHaveBeenCalledTimes(1);
    expect(onPlaybackStateChange).toHaveBeenLastCalledWith(false);
    expect(onProgress.mock.calls.at(-1)[1]).toBe(1);
    player.destroy();
    vi.unstubAllGlobals();
  });
});

describe("mountReplayMap fitRoute", () => {
  it("clears the follow camera's lead room when it frames the route", async () => {
    vi.stubGlobal("requestAnimationFrame", () => 0);
    vi.stubGlobal("cancelAnimationFrame", () => {});
    const sources = new Map();
    const map = {
      addSource: (id, config) => sources.set(id, { ...config, setData() {} }),
      addLayer: vi.fn(),
      getSource: (id) => sources.get(id),
      fitBounds: vi.fn(),
      cameraForBounds: vi.fn(() => ({ center: [8, 48], zoom: 11 })),
      easeTo: vi.fn()
    };
    createStazaMap.mockResolvedValueOnce({ map, ready: Promise.resolve(), destroy: vi.fn() });
    pointsToBounds.mockReturnValue([[0, 0], [10, 20]]);
    const player = await mountReplayMap({
      container: {},
      activity: { startedAt: 1_000, endedAt: 3_000, route },
      activityResult: { duration: 12, collectibles: [], events: [], fartlekCompletions: [] }
    });
    const dockPadding = { top: 18, right: 18, bottom: 120, left: 18 };
    player.fitRoute(dockPadding, { duration: 360 });
    expect(map.cameraForBounds).toHaveBeenLastCalledWith(expect.anything(), { padding: dockPadding, maxZoom: 15 });
    expect(map.easeTo).toHaveBeenLastCalledWith({
      center: [8, 48], zoom: 11, bearing: 0, pitch: 0,
      padding: { top: 0, right: 0, bottom: 0, left: 0 },
      duration: 360
    });
    player.destroy();
    pointsToBounds.mockReturnValue(undefined);
  });
});

describe("replayFocusMoments", () => {
  it("lingers longest on new collectibles, less on revisits and Flowlines, a little at start and finish", async () => {
    const { replayFocusMoments } = await import("./activity-replay-map.js");
    const moments = replayFocusMoments(
      { startedAt: 0, endedAt: 10_000 },
      {
        events: [{ activityTimestamp: 2_000 }, { activityTimestamp: 4_000, repeat: true }],
        fartlekCompletions: [{ completedAtTimestampMs: 6_000 }]
      }
    );
    const hold = (timestampMs) => moments.find((moment) => moment.timestampMs === timestampMs).holdSeconds;

    expect(moments.map((moment) => moment.timestampMs)).toEqual([0, 2_000, 4_000, 6_000, 10_000]);
    expect(hold(2_000)).toBeGreaterThan(hold(4_000));
    expect(hold(4_000)).toBeGreaterThan(hold(6_000));
    expect(hold(6_000)).toBeGreaterThan(0);
  });
});
