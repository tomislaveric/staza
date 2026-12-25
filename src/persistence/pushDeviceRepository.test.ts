import { createHash, randomUUID } from "node:crypto";
import { afterAll, beforeEach, describe, expect, it } from "vitest";
import { AuthService, EmailSender } from "../auth.js";
import { createDatabasePool } from "./database.js";
import { migrate } from "./migrate.js";
import { PushDeviceRepository } from "./pushDeviceRepository.js";

const databaseUrl = process.env.TEST_DATABASE_URL;
const describePersistence = databaseUrl ? describe : describe.skip;
const pool = databaseUrl ? createDatabasePool(databaseUrl) : undefined;
const auth = pool ? new AuthService(pool, { production: false }, new EmailSender(false)) : undefined;
const devices = pool ? new PushDeviceRepository(pool) : undefined;

const phone = { token: "a1".repeat(32), bundleId: "world.staza.app", locale: "de" as const };
const tablet = { token: "b2".repeat(32), bundleId: "world.staza.app.dev", locale: "en" as const };

const signIn = async (email: string) => {
  await pool!.query("INSERT INTO users (id, email, email_verified_at) VALUES ($1, $2, now()) ON CONFLICT DO NOTHING", [randomUUID(), email]);
  await pool!.query(
    `INSERT INTO email_codes (id, email, purpose, code_hash, expires_at)
     VALUES ($1, $2, 'login', $3, now() + interval '10 minutes')`,
    [randomUUID(), email, createHash("sha256").update("123456").digest("hex")]
  );
  const { credentials } = (await auth!.emailLogin(email, "123456"))!;
  return { credentials, user: (await auth!.getSessionUser(credentials.accessToken))! };
};

describePersistence("PushDeviceRepository", () => {
  beforeEach(async () => {
    await migrate(pool!);
    await pool!.query("TRUNCATE push_devices, sessions, passkeys, auth_challenges, email_codes, security_events, auth_rate_limits, players, users CASCADE");
  });

  afterAll(async () => {
    await pool?.end();
  });

  it("lists the devices of a player and of nobody else", async () => {
    const { user } = await signIn("rider@example.test");
    const other = (await signIn("other@example.test")).user;
    await devices!.register(user, phone);
    await devices!.register(other, tablet);

    expect(await devices!.listForPlayer(user.playerId)).toEqual([phone]);
    expect(await devices!.listForPlayer(other.playerId)).toEqual([tablet]);
  });

  it("takes over a new language and keeps the known environment when a device registers again", async () => {
    const { user } = await signIn("again@example.test");
    await devices!.register(user, phone);
    await devices!.rememberEnvironment(phone.token, "production");
    await devices!.register(user, { ...phone, locale: "en" });

    expect(await devices!.listForPlayer(user.playerId)).toEqual([{ ...phone, locale: "en", environment: "production" }]);
  });

  it("forgets a removed device", async () => {
    const { user } = await signIn("remove@example.test");
    await devices!.register(user, phone);
    await devices!.register(user, tablet);
    await devices!.remove(phone.token);

    expect(await devices!.listForPlayer(user.playerId)).toEqual([tablet]);
  });

  it("gives a token registered by another account to that account only", async () => {
    const former = (await signIn("former@example.test")).user;
    const next = (await signIn("next@example.test")).user;
    await devices!.register(former, phone);
    await devices!.register(next, phone);

    expect(await devices!.listForPlayer(former.playerId)).toEqual([]);
    expect(await devices!.listForPlayer(next.playerId)).toEqual([phone]);
  });

  it("drops the device of a session that signed out, not the one of another session", async () => {
    const first = await signIn("logout@example.test");
    const second = await signIn("logout@example.test");
    await devices!.register(first.user, phone);
    await devices!.register(second.user, tablet);
    await auth!.logout(first.credentials.accessToken);

    expect(await devices!.listForPlayer(first.user.playerId)).toEqual([tablet]);
  });

  it("drops every device after signing out everywhere", async () => {
    const first = await signIn("all@example.test");
    const second = await signIn("all@example.test");
    await devices!.register(first.user, phone);
    await devices!.register(second.user, tablet);
    await auth!.logoutAll(first.user.id);

    expect(await devices!.listForPlayer(first.user.playerId)).toEqual([]);
  });

  it("deletes the devices with the account", async () => {
    const { user } = await signIn("delete@example.test");
    await devices!.register(user, phone);
    const steppedUp = { ...user, stepUpAt: new Date() };
    const intent = await auth!.createDeletionIntent(steppedUp);
    await auth!.confirmDeletion(steppedUp, intent.confirmationToken);

    expect((await pool!.query("SELECT 1 FROM push_devices")).rowCount).toBe(0);
  });

  it("keeps a device through an expired access token and a refresh, until the session ends", async () => {
    const { credentials, user } = await signIn("refresh@example.test");
    await devices!.register(user, phone);
    await pool!.query("UPDATE sessions SET expires_at = now() - interval '1 minute'");
    expect(await devices!.listForPlayer(user.playerId)).toEqual([phone]);
    await auth!.refreshSession(credentials.refreshToken);
    expect(await devices!.listForPlayer(user.playerId)).toEqual([phone]);

    await pool!.query("UPDATE sessions SET absolute_expires_at = now() - interval '1 minute'");
    expect(await devices!.listForPlayer(user.playerId)).toEqual([]);
  });
});
