import { generateKeyPairSync, verify } from "node:crypto";
import type { AddressInfo } from "node:net";
import { createServer, type IncomingHttpHeaders, type Http2Server } from "node:http2";
import { afterEach, beforeEach, describe, expect, it, vi, type MockInstance } from "vitest";
import { ApnsClient, type ApnsPost, type ApnsRequest } from "./apns.js";

/** Where the default transport is sent instead of Apple: a local server without TLS. */
const local = vi.hoisted(() => ({
  url: "", askedFor: [] as string[], sessions: [] as import("node:http2").ClientHttp2Session[], requestError: undefined as Error | undefined
}));
vi.mock("node:http2", async (importOriginal) => {
  const original = await importOriginal<typeof import("node:http2")>();
  const connect = (authority: string) => {
    local.askedFor.push(authority);
    const session = original.connect(local.url), error = local.requestError;
    if (error) session.request = () => { throw error; };
    local.sessions.push(session);
    return session;
  };
  return { ...original, connect };
});

const { privateKey, publicKey } = generateKeyPairSync("ec", { namedCurve: "P-256" });
const config = { keyId: "KEY123", teamId: "TEAM456", privateKey: privateKey.export({ type: "pkcs8", format: "pem" }).toString() };
const request: ApnsRequest = {
  token: "abc123", bundleId: "world.staza.app", environment: "sandbox",
  message: { title: "Your trail is glowing", body: "42 km" }, activityId: "activity-1"
};
const START = Date.UTC(2026, 11, 25, 12);
const answering = (status: number, reason?: string) => vi.fn<ApnsPost>(async () => ({ status, ...(reason ? { reason } : {}) }));
const decode = (part: string): unknown => JSON.parse(Buffer.from(part, "base64url").toString("utf8"));
const bearer = (headers: Record<string, string>): string => headers.authorization!.replace(/^bearer /, "");

/** The log is captured, so that it can be read and the test output stays quiet. */
let log: MockInstance<typeof console.error>;
beforeEach(() => { log = vi.spyOn(console, "error").mockImplementation(() => {}); });
afterEach(() => { log.mockRestore(); });
const logged = (): string => log.mock.calls.map((call) => call.join(" ")).join("\n");

describe("ApnsClient", () => {
  it.each([["sandbox", "api.sandbox.push.apple.com"], ["production", "api.push.apple.com"]] as const)(
    "sends to the %s host", async (environment, host) => {
      const post = answering(200);
      await new ApnsClient(config, post, () => START).send({ ...request, environment });
      expect(post.mock.calls[0]![0]).toBe(host);
    });

  it("addresses the device with an alert that opens the activity", async () => {
    const post = answering(200);
    await new ApnsClient(config, post, () => START).send(request);
    const [, path, headers, body] = post.mock.calls[0]!;
    expect(path).toBe("/3/device/abc123");
    expect(headers).toMatchObject({
      "apns-topic": "world.staza.app", "apns-push-type": "alert", "apns-priority": "10", "apns-collapse-id": "activity-1",
      "apns-expiration": String(START / 1_000 + 24 * 3_600)
    });
    expect(JSON.parse(body)).toEqual({
      aps: { alert: { title: "Your trail is glowing", body: "42 km" }, sound: "default" }, activityId: "activity-1"
    });
  });

  it("signs with the key of the developer account", async () => {
    const post = answering(200);
    await new ApnsClient(config, post, () => START).send(request);
    const [header, claims, signature] = bearer(post.mock.calls[0]![2]).split(".") as [string, string, string];
    expect(decode(header)).toEqual({ alg: "ES256", kid: "KEY123" });
    expect(decode(claims)).toEqual({ iss: "TEAM456", iat: START / 1_000 });
    expect(verify("sha256", Buffer.from(`${header}.${claims}`), { key: publicKey, dsaEncoding: "ieee-p1363" },
      Buffer.from(signature, "base64url"))).toBe(true);
  });

  it("uses one signature for 50 minutes, then a new one", async () => {
    let time = START;
    const post = answering(200), client = new ApnsClient(config, post, () => time);
    await client.send(request);
    time = START + 50 * 60_000 - 1;
    await client.send(request);
    time = START + 50 * 60_000;
    await client.send(request);
    const [first, second, third] = post.mock.calls.map((call) => bearer(call[2]));
    expect(second).toBe(first);
    expect(third).not.toBe(first);
    expect(decode(third!.split(".")[1]!)).toEqual({ iss: "TEAM456", iat: time / 1_000 });
  });

  it.each([
    [200, undefined, "sent"],
    [410, "Unregistered", "unknown_device"],
    [410, undefined, "unknown_device"],
    [400, "Unregistered", "unknown_device"],
    [400, "BadDeviceToken", "wrong_environment"],
    [400, "BadTopic", "failed"],
    [403, "InvalidProviderToken", "failed"],
    [500, undefined, "failed"]
  ] as const)("reads %s %s as %s", async (status, reason, result) => {
    expect(await new ApnsClient(config, answering(status, reason)).send(request)).toBe(result);
  });

  it("reports a network error as failed", async () => {
    const post: ApnsPost = async () => { throw new Error("getaddrinfo ENOTFOUND"); };
    expect(await new ApnsClient(config, post).send(request)).toBe("failed");
  });

  it("logs status and reason of a failed delivery, nothing that was sent", async () => {
    const post = answering(403, "InvalidProviderToken");
    await new ApnsClient(config, post).send(request);
    expect(log).toHaveBeenCalledTimes(1);
    expect(logged()).toContain("403");
    expect(logged()).toContain("InvalidProviderToken");
    expect(logged()).not.toContain(request.token);
    expect(logged()).not.toContain(bearer(post.mock.calls[0]![2]));
  });

  it.each([
    ["code", Object.assign(new Error(), { code: "ENOTFOUND" }), "ENOTFOUND"],
    ["name", new TypeError(), "TypeError"]
  ])("logs the %s of an error, not its message", async (_, error, shown) => {
    let jwt = "";
    const post: ApnsPost = async (_host, path, headers) => {
      jwt = bearer(headers);
      error.message = `${path} ${headers.authorization}`;
      throw error;
    };
    await new ApnsClient(config, post).send(request);
    expect(log).toHaveBeenCalledTimes(1);
    expect(logged()).toContain(shown);
    expect(logged()).not.toContain(request.token);
    expect(logged()).not.toContain(jwt);
  });

  it.each([[200, undefined], [410, "Unregistered"], [400, "BadDeviceToken"]] as const)(
    "logs nothing for an answer %s %s", async (status, reason) => {
      await new ApnsClient(config, answering(status, reason)).send(request);
      expect(log).not.toHaveBeenCalled();
    });
});

describe("ApnsClient over HTTP/2", () => {
  let server: Http2Server | undefined;
  afterEach(() => {
    vi.useRealTimers();
    server?.close(); server = undefined;
    local.askedFor.length = 0; local.sessions.length = 0; local.requestError = undefined;
  });

  const listen = async (status: number, answer: string) => {
    const received: { headers: IncomingHttpHeaders; body: string }[] = [];
    server = createServer();
    server.on("stream", (stream, headers) => {
      let body = "";
      stream.setEncoding("utf8");
      stream.on("data", (chunk: string) => { body += chunk; });
      stream.on("end", () => {
        received.push({ headers, body });
        stream.respond({ ":status": status });
        stream.end(answer);
      });
    });
    await new Promise<void>((resolve) => server!.listen(0, "127.0.0.1", resolve));
    local.url = `http://127.0.0.1:${(server.address() as AddressInfo).port}`;
    return received;
  };

  it("posts to Apple and reads the answer", async () => {
    const received = await listen(200, "");
    expect(await new ApnsClient(config).send(request)).toBe("sent");
    expect(local.askedFor).toEqual(["https://api.sandbox.push.apple.com"]);
    expect(received[0]!.headers).toMatchObject({ ":method": "POST", ":path": "/3/device/abc123", "apns-topic": "world.staza.app" });
    expect(JSON.parse(received[0]!.body)).toMatchObject({ activityId: "activity-1" });
  });

  it("reads the reason of a refusal", async () => {
    await listen(400, JSON.stringify({ reason: "BadDeviceToken" }));
    expect(await new ApnsClient(config).send(request)).toBe("wrong_environment");
  });

  it("reports a refused connection as failed", async () => {
    local.url = "http://127.0.0.1:1";
    expect(await new ApnsClient(config).send(request)).toBe("failed");
  });

  it("leaves nothing open when the request cannot be made", async () => {
    await listen(200, "");
    local.requestError = Object.assign(new Error(), { code: "ERR_HTTP2_INVALID_SESSION" });
    vi.useFakeTimers({ toFake: ["setTimeout", "clearTimeout"] });
    expect(await new ApnsClient(config).send(request)).toBe("failed");
    expect(vi.getTimerCount()).toBe(0);
    expect(local.sessions[0]!.destroyed).toBe(true);
    expect(logged()).toContain("ERR_HTTP2_INVALID_SESSION");
  });
});
