import type { ActivityHistoryItem, ActivityHistorySummary } from "./domain.js";

export const summarizeActivities = (activities: ActivityHistoryItem[]): ActivityHistorySummary => ({
  count: activities.length,
  distanceMeters: activities.reduce((total, activity) => total + (activity.distanceMeters ?? 0), 0),
  collected: activities.reduce((total, activity) => total + activity.collectedCount, 0)
});
