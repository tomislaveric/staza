import { ActivityProgress } from "./activity-progress.js";
import { ReplayResultBar, ReplayTab, RideCollectionSection, mountReplayTab } from "./replay-tab.js";
import { ActivityStats, ActivitySummary } from "./activity-summary.js";
import { ActivityTabs } from "./activity-tabs.js";
import { VideoTab, mountVideoTab } from "./video-tab.js";

const escapeHtml = (value) => String(value).replace(/[&<>"']/g, (character) => ({
  "&": "&amp;", "<": "&lt;", ">": "&gt;", '"': "&quot;", "'": "&#39;"
})[character]);

const responseJson = async (response) => {
  const body = await response.json();
  if (!response.ok) throw new Error(body.error ?? "Unable to load activity detail.");
  return body;
};

export const replayInputs = (activity) => {
  const replay = activity.replay;
  if (
    replay?.version !== 1
    || !["fit", "strava"].includes(replay.activity?.source)
    || !Array.isArray(replay.activity.route)
    || replay.activity.route.length < 2
    || !Array.isArray(replay.activityResult?.collectibles)
    || !Array.isArray(replay.activityResult?.events)
    || !Array.isArray(replay.activityResult?.nearMisses)
  ) return undefined;
  return replay;
};

export const nearMissInputs = (activity) => {
  const replay = replayInputs(activity);
  if (!replay?.activityResult.nearMisses.every((nearMiss) => (
    typeof nearMiss?.collectibleId === "string"
    && typeof nearMiss.name === "string"
    && Number.isFinite(nearMiss.value)
    && Number.isFinite(nearMiss.minimumDistanceMeters)
  ))) return undefined;
  return replay;
};

const ReplayUnavailable = () => '<p class="activity-detail-state" role="status">Replay data is unavailable for this legacy activity.</p>';

/** The replay map with its result bar, then "On this ride" (collectibles and Flowlines) under it. */
const ReplayLayout = (activity, progress, replay) => {
  const hasCollection = (replay.activityResult.events ?? []).length > 0
    || (replay.activityResult.fartlekCompletions ?? []).length > 0;
  return ReplayTab({ resultBar: ReplayResultBar(activity, progress, { hasCollection }) }) + RideCollectionSection(replay);
};

export const ActivityDetailPage = (activity, progress, selectedTab = "replay") => {
  const replay = replayInputs(activity);
  const tabContent = selectedTab === "video"
    ? VideoTab(activity)
    : (replay ? ReplayLayout(activity, progress, replay) : ReplayUnavailable());
  const inlineStats = selectedTab === "video" || !replay ? ActivityStats(activity) : "";
  const replayLayout = selectedTab === "replay" && Boolean(replay);
  return `
    <section class="activity-detail-page${replayLayout ? " has-replay-layout" : ""}" aria-labelledby="activity-detail-title">
      <div class="activity-detail-toolbar">
        <button class="activity-detail-back" type="button"><img src="/assets/activity-detail-back.svg" width="16" height="16" alt="">BACK</button>
      </div>
      ${ActivitySummary(activity)}
      ${replayLayout ? "" : ActivityProgress(activity, progress)}
      ${ActivityTabs(activity, selectedTab)}
      ${inlineStats}
      <div class="activity-detail-tab-content">${tabContent}</div>
    </section>
  `;
};

export const mountActivityDetailPage = async (mountPoint, activityId, onBack, onNavigate) => {
  mountPoint.innerHTML = '<section class="activity-detail-page"><p class="activity-detail-state" role="status">Loading activity detail...</p></section>';
  try {
    const [loadedActivity, progress] = await Promise.all([
      fetch(`/api/activities/${encodeURIComponent(activityId)}`).then(responseJson),
      fetch("/api/player/progress").then(responseJson)
    ]);
    let basemap;
    const loadBasemap = async () => {
      if (!basemap) basemap = await fetch("/api/world/basemap").then(responseJson).catch(() => undefined);
      return basemap;
    };
    let activity = loadedActivity;
    let selectedTab = "replay";
    let polling;
    let disposeReplay;
    const render = (tab) => {
      selectedTab = tab;
      clearTimeout(polling);
      disposeReplay?.();
      disposeReplay = undefined;
      mountPoint.innerHTML = ActivityDetailPage(activity, progress, selectedTab);
      mountPoint.querySelector(".activity-detail-back").addEventListener("click", onBack);
      mountPoint.querySelectorAll("[data-activity-tab]").forEach((tab) => {
        tab.addEventListener("click", () => render(tab.dataset.activityTab));
      });
      mountPoint.querySelector("[data-outcome-open-atlas]")?.addEventListener("click", () => onNavigate?.("skill-tree"));
      mountPoint.querySelector("[data-outcome-open-progress]")?.addEventListener("click", () => onNavigate?.("progress"));
      const replay = replayInputs(activity);
      if (selectedTab === "replay" && replay) {
        void loadBasemap().then((config) => {
          if (selectedTab === "replay") disposeReplay = mountReplayTab(mountPoint, replay, config, activity);
        });
      }
      if (selectedTab === "video") {
        mountVideoTab(mountPoint, activity, (updatedActivity) => {
          activity = updatedActivity;
          render("video");
          if (activity.video?.state === "syncing" || activity.video?.state === "rendering") pollVideo();
        });
      }
    };
    const pollVideo = async () => {
      try {
        const response = await fetch(`/api/activities/${encodeURIComponent(activityId)}`);
        const updated = await responseJson(response);
        activity = updated;
        if (selectedTab === "video") render("video");
        if (activity.video?.state === "syncing" || activity.video?.state === "rendering") polling = setTimeout(pollVideo, 1500);
      } catch (error) {
        if (selectedTab === "video") mountPoint.querySelector(".activity-detail-tab-content").innerHTML = `<p class="activity-detail-state activity-detail-error" role="alert">${escapeHtml(error.message)}</p>`;
      }
    };
    render("replay");
  } catch (error) {
    const message = error instanceof Error ? error.message : "Unable to load activity detail.";
    mountPoint.innerHTML = `<section class="activity-detail-page"><button class="activity-detail-back" type="button"><img src="/assets/activity-detail-back.svg" width="16" height="16" alt="">BACK</button><p class="activity-detail-state activity-detail-error" role="alert">${escapeHtml(message)}</p></section>`;
    mountPoint.querySelector(".activity-detail-back").addEventListener("click", onBack);
  }
};
