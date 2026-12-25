import { sign } from "node:crypto";
import { connect, type ClientHttp2Stream } from "node:http2";
import type { PushMessage } from "./message.js";

/** Delivery of one notification through Apple Push Notification service, signed with a token (`.p8`) key. */

export type ApnsEnvironment = "sandbox" | "production";
export type ApnsResult = "sent" | "unknown_device" | "wrong_environment" | "failed";
export interface ApnsConfig { keyId: string; teamId: string; privateKey: string }
export interface ApnsRequest { token: string; bundleId: string; environment: ApnsEnvironment; message: PushMessage; activityId: string }
export type ApnsPost = (host: string, path: string, headers: Record<string, string>, body: string) => Promise<{ status: number; reason?: string }>;

const HOSTS: Record<ApnsEnvironment, string> = { sandbox: "api.sandbox.push.apple.com", production: "api.push.apple.com" };
const TIMEOUT_MS = 10_000;
/** Apple refuses a signature older than an hour, and one that is renewed too often. */
const SIGNATURE_LIFETIME_MS = 50 * 60_000;
const DELIVERY_WINDOW_SECONDS = 24 * 3_600;

const reasonIn = (answer: string): string | undefined => {
  try {
    return (JSON.parse(answer) as { reason?: string }).reason;
  } catch {
    return undefined;
  }
};

const postOverHttp2: ApnsPost = (host, path, headers, body) => new Promise((resolve, reject) => {
  const session = connect(`https://${host}`);
  const close = (): void => { clearTimeout(timer); session.destroy(); };
  const fail = (error: Error): void => { close(); reject(error); };
  const timer = setTimeout(() => fail(new Error("Apple did not answer in time.")), TIMEOUT_MS);
  session.on("error", fail);
  let stream: ClientHttp2Stream;
  try {
    stream = session.request({ ":method": "POST", ":path": path, ...headers });
  } catch (error) {
    fail(error as Error);
    return;
  }
  let status = 0, answer = "";
  stream.setEncoding("utf8");
  stream.on("response", (received) => { status = Number(received[":status"]); });
  stream.on("data", (chunk: string) => { answer += chunk; });
  stream.on("error", fail);
  stream.on("end", () => {
    close();
    const reason = reasonIn(answer);
    resolve({ status, ...(reason ? { reason } : {}) });
  });
  stream.end(body);
});

const encode = (value: object): string => Buffer.from(JSON.stringify(value)).toString("base64url");

export class ApnsClient {
  private signature?: { token: string; signedAt: number };

  constructor(
    private readonly config: ApnsConfig,
    private readonly post: ApnsPost = postOverHttp2,
    private readonly now: () => number = Date.now
  ) {}

  async send({ token, bundleId, environment, message, activityId }: ApnsRequest): Promise<ApnsResult> {
    try {
      const { status, reason } = await this.post(HOSTS[environment], `/3/device/${token}`, {
        authorization: `bearer ${this.providerToken()}`,
        "apns-topic": bundleId,
        "apns-push-type": "alert",
        "apns-priority": "10",
        "apns-collapse-id": activityId,
        "apns-expiration": String(Math.floor(this.now() / 1_000) + DELIVERY_WINDOW_SECONDS)
      }, JSON.stringify({ aps: { alert: { title: message.title, body: message.body }, sound: "default" }, activityId }));
      if (status === 200) return "sent";
      if (status === 410 || reason === "Unregistered") return "unknown_device";
      if (status === 400 && reason === "BadDeviceToken") return "wrong_environment";
      console.error(`APNs delivery failed: status ${status}, reason ${reason ?? "none"}`);
      return "failed";
    } catch (error) {
      // Not the message: it can repeat the path with the device token, or a header with the signature.
      const { code, name } = error as { code?: string; name?: string };
      console.error(`APNs delivery failed: ${code ?? name}`);
      return "failed";
    }
  }

  /** The JSON Web Token that tells Apple who sends. */
  private providerToken(): string {
    const time = this.now();
    if (this.signature && time - this.signature.signedAt < SIGNATURE_LIFETIME_MS) return this.signature.token;
    const content = `${encode({ alg: "ES256", kid: this.config.keyId })}.${encode({ iss: this.config.teamId, iat: Math.floor(time / 1_000) })}`;
    const signed = sign("sha256", Buffer.from(content), { key: this.config.privateKey, dsaEncoding: "ieee-p1363" });
    this.signature = { token: `${content}.${signed.toString("base64url")}`, signedAt: time };
    return this.signature.token;
  }
}
