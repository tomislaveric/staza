import type { PushDevice } from "../persistence/pushDeviceRepository.js";

/** The token becomes part of the path of the request to Apple, so nothing but hex digits may pass. */
const TOKEN = /^[0-9a-f]{64,200}$/;
const BUNDLE_IDS = new Set(["world.staza.app", "world.staza.app.dev"]);

/** The body of `PUT /api/push/device`, or nothing if it is not one. */
export const parseDeviceRegistration = (body: unknown): Omit<PushDevice, "environment"> | undefined => {
  const { token, bundleId, locale } = (body ?? {}) as Record<string, unknown>;
  if (typeof token !== "string" || !TOKEN.test(token)) return undefined;
  if (typeof bundleId !== "string" || !BUNDLE_IDS.has(bundleId)) return undefined;
  if (locale !== "de" && locale !== "en") return undefined;
  return { token, bundleId, locale };
};
