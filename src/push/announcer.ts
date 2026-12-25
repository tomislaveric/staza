import type { PersistedActivity } from "../domain.js";
import type { PushDevice, PushDeviceRepository } from "../persistence/pushDeviceRepository.js";
import type { ApnsClient, ApnsEnvironment } from "./apns.js";
import { activityMessage } from "./message.js";

/** Tells all devices of a player about a finished import and forgets the devices that are gone. */
export class Announcer {
  constructor(private readonly devices: PushDeviceRepository, private readonly apns: Pick<ApnsClient, "send">) {}

  async announce(playerId: string, activity: PersistedActivity): Promise<void> {
    const devices = await this.devices.listForPlayer(playerId);
    const deliveries = await Promise.allSettled(devices.map((device) => this.deliver(device, activity)));
    for (const delivery of deliveries) {
      if (delivery.status === "fulfilled") continue;
      // Not the message: it can repeat the device token.
      const { code, name } = (delivery.reason ?? {}) as { code?: string; name?: string };
      console.error(`Announcing to a device failed: ${code ?? name}`);
    }
  }

  /** A token works in one of Apple's two environments only, and the app cannot tell which. */
  private async deliver(device: PushDevice, activity: PersistedActivity): Promise<void> {
    const { token, bundleId, locale } = device;
    const message = activityMessage({ distanceMeters: activity.distanceMeters, highlight: activity.highlights[0] }, locale);
    const first = device.environment ?? "sandbox";
    const second: ApnsEnvironment = first === "sandbox" ? "production" : "sandbox";
    for (const environment of [first, second]) {
      const result = await this.apns.send({ token, bundleId, environment, message, activityId: activity.id });
      if (result === "wrong_environment") continue;
      if (result === "unknown_device") await this.devices.remove(token);
      if (result === "sent" && environment !== device.environment) await this.devices.rememberEnvironment(token, environment);
      return;
    }
    await this.devices.remove(token);
  }
}
