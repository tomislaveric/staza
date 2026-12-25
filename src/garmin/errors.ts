export type GarminErrorCode = "key_rejected" | "rate_limited" | "unexpected";

/** A problem with Garmin that can pass. Messages are logged: never put a key, a token or an answer into them. */
export class GarminError extends Error {
  constructor(readonly code: GarminErrorCode, message: string, readonly retryAfterMs?: number) {
    super(message);
    this.name = "GarminError";
  }
}
