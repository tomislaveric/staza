import { randomUUID } from "node:crypto";
import {
  STRAVA_ONBOARDING_IMPORT_LIMIT,
  type ActivityImportResult,
  type ActivityType
} from "../domain.js";
import type { ActivityProcessor } from "../activityProcessing.js";
import type { ActivityRepository } from "../persistence/activityRepository.js";
import type { StravaConnectionRepository, StravaConnectionStatus } from "../persistence/stravaConnectionRepository.js";
import { STRAVA_SCOPE, type StravaActivitySummary, type StravaClient } from "./client.js";
import { StravaError } from "./errors.js";
import { mapStravaSportType, normalizeStravaActivity } from "./normalize.js";

export type StravaCallbackOutcome = "connected" | "denied" | "missing_scope" | "invalid_state" | "error";

export interface StravaCallbackQuery {
  state?: unknown;
  code?: unknown;
  scope?: unknown;
  error?: unknown;
}

/** Transient, display-only summary. It is never stored for activities the user does not import. */
export interface StravaRecentActivity {
  id: string;
  name: string;
  sportType?: string;
  activityType: ActivityType;
  startDate?: string;
  distanceMeters?: number;
  movingTimeSeconds?: number;
  /** Wall-clock duration; this is what Staza stores as the imported activity's duration. */
  elapsedTimeSeconds?: number;
  hasRoute: boolean;
  beforeJourneyStart: boolean;
  importedActivityId?: string;
}

export interface StravaRecentActivities {
  activities: StravaRecentActivity[];
  limit: number;
  journeyStartedAt: string;
}

const STRAVA_ACTIVITY_ID = /^[1-9][0-9]{0,19}$/;
/** One fixed first page, large enough to still find GPS activities among indoor or manual ones. */
const RECENT_FETCH_SIZE = 30;

const hasRoute = (summary: StravaActivitySummary): boolean =>
  summary.manual !== true && (
    (typeof summary.map?.summary_polyline === "string" && summary.map.summary_polyline.length > 0)
    || (Array.isArray(summary.start_latlng) && summary.start_latlng.length === 2)
  );

const finite = (value: unknown): number | undefined =>
  typeof value === "number" && Number.isFinite(value) && value >= 0 ? value : undefined;

export const APP_STRAVA_CALLBACK = "staza://strava";

const isValidState = (state: unknown): state is string => typeof state === "string" && state.length > 0 && state.length <= 200;

/** The outcome of a callback that cannot be exchanged for tokens, or undefined when it can. */
const callbackFailure = (query: StravaCallbackQuery): Exclude<StravaCallbackOutcome, "connected" | "invalid_state"> | undefined => {
  if (query.error !== undefined) return "denied";
  const scopes = typeof query.scope === "string" ? query.scope.split(",").map((scope) => scope.trim()) : [];
  if (!scopes.includes(STRAVA_SCOPE)) return "missing_scope";
  if (typeof query.code !== "string" || query.code.length === 0 || query.code.length > 200) return "error";
  return undefined;
};

export class StravaService {
  constructor(
    private readonly client: StravaClient,
    private readonly connections: StravaConnectionRepository,
    private readonly activities: ActivityRepository,
    private readonly process: ActivityProcessor,
    private readonly recentLimit: number,
    private readonly ignoreJourneyCutoff = false
  ) {}

  get limit(): number {
    return this.recentLimit;
  }

  async startAuthorization(playerId: string, sessionId: string): Promise<string> {
    return this.client.authorizationUrl(await this.connections.createOAuthState(playerId, sessionId));
  }

  /**
   * The app URL the browser callback redirects to. Successful authorizations hand `code`, `state` and
   * `scope` to the app, which completes them with {@link completeAuthorization}.
   */
  async callbackRedirect(query: StravaCallbackQuery): Promise<string> {
    const outcome = isValidState(query.state) && await this.connections.isPendingOAuthState(query.state)
      ? callbackFailure(query)
      : "invalid_state";
    if (outcome) return `${APP_STRAVA_CALLBACK}?outcome=${outcome}`;
    const params = new URLSearchParams({ code: query.code as string, state: query.state as string, scope: query.scope as string });
    return `${APP_STRAVA_CALLBACK}?${params.toString()}`;
  }

  /** Completes the flow for the authenticated player and session that started it. */
  async completeAuthorization(
    user: { playerId: string; sessionId: string },
    query: StravaCallbackQuery
  ): Promise<{ outcome: StravaCallbackOutcome }> {
    if (!isValidState(query.state) || !await this.connections.consumeOAuthState(query.state, user.playerId, user.sessionId)) {
      return { outcome: "invalid_state" };
    }
    const failure = callbackFailure(query);
    if (failure) return { outcome: failure };
    try {
      const authorization = await this.client.exchangeCode(query.code as string);
      await this.connections.saveConnection(user.playerId, authorization, STRAVA_SCOPE);
      return { outcome: "connected" };
    } catch (error) {
      console.error("Strava authorization failed:", error instanceof StravaError ? error.code : "unexpected error");
      return { outcome: "error" };
    }
  }

  status(playerId: string): Promise<StravaConnectionStatus> {
    return this.connections.getStatus(playerId);
  }

  async listRecent(playerId: string): Promise<StravaRecentActivities> {
    const summaries = await this.withAccessToken(playerId, (token) => this.recentWithRoute(token));
    const ids = summaries.map((summary) => String(summary.id));
    const [imported, journeyStartedAt, activityCount] = await Promise.all([
      this.activities.listActivityIdsByImportKeys(playerId, "strava", ids),
      this.activities.getJourneyStartedAt(playerId),
      this.activities.getActivityCount(playerId)
    ]);
    const isStravaOnboarding = this.ignoreJourneyCutoff || activityCount < STRAVA_ONBOARDING_IMPORT_LIMIT;
    return {
      limit: this.recentLimit,
      journeyStartedAt: journeyStartedAt.toISOString(),
      activities: summaries.map((summary) => {
        const id = String(summary.id);
        const startMs = typeof summary.start_date === "string" ? Date.parse(summary.start_date) : Number.NaN;
        const importedActivityId = imported.get(id);
        const distanceMeters = finite(summary.distance);
        const movingTimeSeconds = finite(summary.moving_time);
        const elapsedTimeSeconds = finite(summary.elapsed_time);
        return {
          id,
          name: typeof summary.name === "string" && summary.name.trim() ? summary.name.trim().slice(0, 200) : "Strava activity",
          ...(typeof summary.sport_type === "string" ? { sportType: summary.sport_type } : {}),
          activityType: mapStravaSportType(summary.sport_type, summary.type),
          ...(Number.isFinite(startMs) ? { startDate: new Date(startMs).toISOString() } : {}),
          ...(distanceMeters === undefined ? {} : { distanceMeters }),
          ...(movingTimeSeconds === undefined ? {} : { movingTimeSeconds }),
          ...(elapsedTimeSeconds === undefined ? {} : { elapsedTimeSeconds }),
          hasRoute: hasRoute(summary),
          beforeJourneyStart: Boolean(
            !isStravaOnboarding
            && Number.isFinite(startMs)
            && startMs < journeyStartedAt.getTime()
          ),
          ...(importedActivityId ? { importedActivityId } : {})
        };
      })
    };
  }

  /**
   * Imports exactly one activity chosen from the fixed recent list. An existing import of the same
   * Strava activity is returned unchanged before any provider request is made.
   */
  async importActivity(playerId: string, rawActivityId: string): Promise<ActivityImportResult> {
    if (!STRAVA_ACTIVITY_ID.test(rawActivityId)) throw new StravaError("invalid_activity_id");
    const existing = await this.activities.getActivityByImportKey(playerId, rawActivityId, "strava");
    if (existing) return { activity: existing, inserted: false };

    const { summary, streams } = await this.withAccessToken(playerId, async (token) => {
      const recent = await this.recentWithRoute(token);
      const selected = recent.find((candidate) => String(candidate.id) === rawActivityId);
      if (!selected) throw new StravaError("activity_not_found");
      return { summary: selected, streams: await this.client.getActivityStreams(token, rawActivityId) };
    });
    const activity = normalizeStravaActivity(randomUUID(), summary, streams);
    return this.activities.persistCompletedActivity(playerId, activity, await this.process(activity), rawActivityId);
  }

  /** The newest activities with GPS data, taken from a single first-page request. */
  private async recentWithRoute(token: string): Promise<StravaActivitySummary[]> {
    const recent = await this.client.listRecentActivities(token, Math.max(RECENT_FETCH_SIZE, this.recentLimit));
    return recent.filter(hasRoute).slice(0, this.recentLimit);
  }

  /** Removes local credentials first, then attempts remote deauthorization once. */
  async disconnect(playerId: string): Promise<{ disconnected: true; remoteRevoked: boolean }> {
    const { accessToken } = await this.connections.deleteConnection(playerId);
    const remoteRevoked = accessToken ? await this.client.deauthorize(accessToken) : false;
    return { disconnected: true, remoteRevoked };
  }

  private async withAccessToken<T>(playerId: string, operation: (accessToken: string) => Promise<T>): Promise<T> {
    const token = await this.connections.getAccessToken(playerId, (refreshToken) => this.client.refresh(refreshToken));
    try {
      return await operation(token);
    } catch (error) {
      if (error instanceof StravaError && error.code === "reconnect_required") await this.connections.markReconnectRequired(playerId);
      throw error;
    }
  }
}
