import { logFailure } from "../incomingActivities.js";
import type { IncomingActivityRepository } from "../persistence/incomingActivityRepository.js";
import { GarminError } from "./errors.js";
import { garminActivityType, type GarminPersonalClient } from "./personalClient.js";

const LIST_LENGTH = 20;
/** Longer, so that a later deletion in Garmin does not bring an older activity into the list as a new one. */
const FIRST_LIST_LENGTH = 100;
const MINUTE_MS = 60_000;
const RATE_LIMIT_PAUSE_MS = 30 * MINUTE_MS;
const REJECTED_KEY_PAUSE_MS = 60 * MINUTE_MS;
const ROUND_PAUSE_MS = MINUTE_MS;

/** Says a lasting problem once, not in every round. */
export class ProblemLog {
  private current?: string;

  report(problem: string): void {
    if (problem !== this.current) console.error(`Garmin: ${problem}`);
    this.current = problem;
  }

  solved(): void {
    this.current = undefined;
  }
}

export interface PollDependencies {
  client: Pick<GarminPersonalClient, "newest">;
  inbox: Pick<IncomingActivityRepository, "hasAny" | "add">;
  /** The player whose Garmin account it is. */
  findPlayerId: () => Promise<string | undefined>;
  intervalMs: number;
  /** The same one for every poll. */
  problems: ProblemLog;
}

const pauseAfter = (error: GarminError, intervalMs: number): number => {
  if (error.code === "rate_limited") return error.retryAfterMs ?? RATE_LIMIT_PAUSE_MS;
  return error.code === "key_rejected" ? REJECTED_KEY_PAUSE_MS : intervalMs;
};

/** Puts new activities into the inbox and returns the milliseconds until the next poll. */
export const pollGarmin = async ({ client, inbox, findPlayerId, intervalMs, problems }: PollDependencies): Promise<number> => {
  const playerId = await findPlayerId();
  if (!playerId) {
    problems.report("no account has the email in GARMIN_PERSONAL_PLAYER_EMAIL.");
    return intervalMs;
  }
  // The first contact brings one activity, as proof that it works. Everything older stays out.
  const first = !await inbox.hasAny(playerId);
  try {
    const activities = await client.newest(first ? FIRST_LIST_LENGTH : LIST_LENGTH);
    problems.solved();
    const newestWithRoute = activities.find((activity) => activity.hasRoute);
    await inbox.add(playerId, activities.map((activity) => {
      const { id: externalId, name: title, typeKey, hasRoute } = activity;
      const wanted = hasRoute && (!first || activity === newestWithRoute);
      return wanted
        ? { externalId, status: "waiting", details: { title, activityType: garminActivityType(typeKey) } }
        : { externalId, status: "skipped", details: {} };
    }));
    return intervalMs;
  } catch (error) {
    if (!(error instanceof GarminError)) throw error;
    problems.report(error.message);
    return pauseAfter(error, intervalMs);
  }
};

/**
 * Asks Garmin when it is time and works through the inbox in every round, so that retries do not wait for Garmin.
 * The next round is planned only after the last has ended, and never keeps the process alive.
 */
export const startGarminLoop = (poll: () => Promise<number>, workThroughInbox: () => Promise<void>): void => {
  let nextPollAt = 0;
  const round = async (): Promise<void> => {
    try {
      if (Date.now() >= nextPollAt) nextPollAt = await poll() + Date.now();
    } catch (error) {
      logFailure("Asking Garmin", error);
    }
    try {
      await workThroughInbox();
    } catch (error) {
      logFailure("Working through the inbox", error);
    }
    setTimeout(() => void round(), ROUND_PAUSE_MS).unref();
  };
  void round();
};
