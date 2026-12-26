import { afterEach, beforeEach, expect, it, vi } from "vitest";
import { startAuthCleanup } from "./authCleanup.js";

beforeEach(() => { vi.useFakeTimers(); });
afterEach(() => {
  vi.clearAllTimers();
  vi.useRealTimers();
  vi.restoreAllMocks();
});

it("cleans up at the start and then every hour, also after a failure", async () => {
  const log = vi.spyOn(console, "error").mockImplementation(() => {});
  const cleanUp = vi.fn(async () => {}).mockRejectedValueOnce(new Error("database down"));
  startAuthCleanup(cleanUp);
  await vi.advanceTimersByTimeAsync(0);
  expect(cleanUp).toHaveBeenCalledTimes(1);
  expect(log).toHaveBeenCalledTimes(1);
  await vi.advanceTimersByTimeAsync(60 * 60_000);
  expect(cleanUp).toHaveBeenCalledTimes(2);
  await vi.advanceTimersByTimeAsync(60 * 60_000);
  expect(cleanUp).toHaveBeenCalledTimes(3);
  expect(log).toHaveBeenCalledTimes(1);
});
