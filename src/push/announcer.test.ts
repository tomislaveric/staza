import { afterEach, describe, expect, it, vi } from "vitest";
import type { PersistedActivity } from "../domain.js";
import type { PushDevice, PushDeviceRepository } from "../persistence/pushDeviceRepository.js";
import { Announcer } from "./announcer.js";
import type { ApnsEnvironment, ApnsRequest, ApnsResult } from "./apns.js";
import { activityMessage } from "./message.js";

const activity = {
  id: "activity-1",
  distanceMeters: 42_000,
  highlights: [{ kind: "first_activity" }, { kind: "record_elevation" }]
} as unknown as PersistedActivity;

const device = (letter: string, extra: Partial<PushDevice> = {}): PushDevice =>
  ({ token: letter.repeat(64), bundleId: "world.staza.app", locale: "de", ...extra });

const setup = (list: PushDevice[], answer: (request: ApnsRequest) => ApnsResult | Promise<ApnsResult> = () => "sent") => {
  const devices = {
    listForPlayer: vi.fn(async () => list),
    rememberEnvironment: vi.fn(async (_token: string, _environment: ApnsEnvironment) => {}),
    remove: vi.fn(async (_token: string) => {})
  };
  const send = vi.fn(async (request: ApnsRequest) => answer(request));
  const announcer = new Announcer(devices as unknown as PushDeviceRepository, { send });
  const environments = (): ApnsEnvironment[] => send.mock.calls.map(([request]) => request.environment);
  return { announcer, devices, send, environments };
};

describe("Announcer", () => {
  afterEach(() => vi.restoreAllMocks());

  it("tells every device of the player in its own language, with the first highlight", async () => {
    const german = device("a", { environment: "production" });
    const english = device("b", { environment: "sandbox", locale: "en", bundleId: "world.staza.app.dev" });
    const { announcer, devices, send } = setup([german, english]);
    await announcer.announce("player-1", activity);

    expect(devices.listForPlayer).toHaveBeenCalledWith("player-1");
    const summary = { distanceMeters: 42_000, highlight: { kind: "first_activity" as const } as PersistedActivity["highlights"][number] };
    expect(send.mock.calls.map(([request]) => request)).toEqual([
      { token: german.token, bundleId: "world.staza.app", environment: "production", activityId: "activity-1", message: activityMessage(summary, "de") },
      { token: english.token, bundleId: "world.staza.app.dev", environment: "sandbox", activityId: "activity-1", message: activityMessage(summary, "en") }
    ]);
    expect(send.mock.calls[0]![0].message.body).toBe("42 km, deine erste Aktivität");
    expect(devices.rememberEnvironment).not.toHaveBeenCalled();
    expect(devices.remove).not.toHaveBeenCalled();
  });

  it("tries the sandbox first for an unknown environment and remembers that it worked", async () => {
    const { announcer, devices, environments } = setup([device("a")]);
    await announcer.announce("player-1", activity);

    expect(environments()).toEqual(["sandbox"]);
    expect(devices.rememberEnvironment).toHaveBeenCalledWith("a".repeat(64), "sandbox");
  });

  it("goes on to production and remembers it", async () => {
    const { announcer, devices, environments } = setup([device("a")], ({ environment }) =>
      environment === "sandbox" ? "wrong_environment" : "sent");
    await announcer.announce("player-1", activity);

    expect(environments()).toEqual(["sandbox", "production"]);
    expect(devices.rememberEnvironment).toHaveBeenCalledWith("a".repeat(64), "production");
    expect(devices.remove).not.toHaveBeenCalled();
  });

  it("tries the other environment when the remembered one is wrong", async () => {
    const { announcer, devices, environments } = setup([device("a", { environment: "production" })], ({ environment }) =>
      environment === "production" ? "wrong_environment" : "sent");
    await announcer.announce("player-1", activity);

    expect(environments()).toEqual(["production", "sandbox"]);
    expect(devices.rememberEnvironment).toHaveBeenCalledWith("a".repeat(64), "sandbox");
  });

  it("removes a device that is wrong in both environments", async () => {
    const { announcer, devices, environments } = setup([device("a")], () => "wrong_environment");
    await announcer.announce("player-1", activity);

    expect(environments()).toEqual(["sandbox", "production"]);
    expect(devices.remove).toHaveBeenCalledWith("a".repeat(64));
    expect(devices.rememberEnvironment).not.toHaveBeenCalled();
  });

  it("removes a device that Apple does not know", async () => {
    const { announcer, devices, environments } = setup([device("a")], () => "unknown_device");
    await announcer.announce("player-1", activity);

    expect(environments()).toEqual(["sandbox"]);
    expect(devices.remove).toHaveBeenCalledWith("a".repeat(64));
  });

  it("keeps a device when delivery fails, also in the second environment", async () => {
    const { announcer, devices } = setup([device("a", { environment: "sandbox" }), device("b")], ({ token, environment }) =>
      token.startsWith("b") && environment === "sandbox" ? "wrong_environment" : "failed");
    await announcer.announce("player-1", activity);

    expect(devices.remove).not.toHaveBeenCalled();
    expect(devices.rememberEnvironment).not.toHaveBeenCalled();
  });

  it("reaches the other devices when one throws, and logs no token", async () => {
    const log = vi.spyOn(console, "error").mockImplementation(() => {});
    const { announcer, devices, send } = setup([device("a"), device("b")], ({ token }) => {
      if (token.startsWith("a")) throw new Error(`no connection for ${token}`);
      return "sent";
    });
    await expect(announcer.announce("player-1", activity)).resolves.toBeUndefined();

    expect(send).toHaveBeenCalledTimes(2);
    expect(devices.rememberEnvironment).toHaveBeenCalledWith("b".repeat(64), "sandbox");
    expect(log).toHaveBeenCalledTimes(1);
    expect(log.mock.calls.flat().join(" ")).not.toContain("a".repeat(64));
  });
});
