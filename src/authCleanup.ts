const CLEANUP_INTERVAL_MS = 60 * 60_000;

/** Cleans up now and then every hour. A failure is logged; the next run catches up. */
export const startAuthCleanup = (cleanUp: () => Promise<void>): void => {
  const run = async (): Promise<void> => {
    try {
      await cleanUp();
    } catch (error) {
      console.error("Cleaning up old sign-in data failed:", error);
    }
    setTimeout(() => void run(), CLEANUP_INTERVAL_MS).unref();
  };
  void run();
};
