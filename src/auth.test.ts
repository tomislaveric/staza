import { createHash, randomUUID } from "node:crypto";
import { afterAll, beforeEach, describe, expect, it } from "vitest";
import { AuthenticationError, AuthService, EmailSender } from "./auth.js";
import { createDatabasePool } from "./persistence/database.js";
import { migrate } from "./persistence/migrate.js";

const databaseUrl = process.env.TEST_DATABASE_URL;
const describeAuth = databaseUrl ? describe : describe.skip;
const pool = databaseUrl ? createDatabasePool(databaseUrl) : undefined;
const auth = pool ? new AuthService(pool, { production: false }, new EmailSender(false)) : undefined;

const codeHash = (value: string): string => createHash("sha256").update(value).digest("hex");

describeAuth("AuthService", () => {
  beforeEach(async () => {
    await migrate(pool!);
    await pool!.query("TRUNCATE sessions, passkeys, auth_challenges, email_codes, security_events, auth_rate_limits, players, users CASCADE");
  });

  afterAll(async () => {
    await pool?.end();
  });

  it("dev sign-in issues a session for an existing account and refuses unknown ones", async () => {
    await pool!.query("INSERT INTO users (id, email, email_verified_at) VALUES ($1, 'dev@example.test', now())", [randomUUID()]);
    const session = await auth!.devLogin("Dev@Example.test");
    expect(session.user.email).toBe("dev@example.test");
    expect(await auth!.getSessionUser(session.credentials.accessToken)).toMatchObject({ email: "dev@example.test" });
    expect(session.credentials.refreshToken).toBeTruthy();
    await expect(auth!.devLogin("nobody@example.test")).rejects.toBeInstanceOf(AuthenticationError);
    expect(await auth!.devAccounts()).toEqual([{ email: "dev@example.test", activityCount: 0 }]);
  });

  it("finds the player of an account by its email", async () => {
    await pool!.query("INSERT INTO users (id, email, email_verified_at) VALUES ($1, 'rider@example.test', now())", [randomUUID()]);
    expect(await auth!.findPlayerId("rider@example.test")).toBeUndefined();
    const { user } = await auth!.devLogin("rider@example.test");
    expect(await auth!.findPlayerId("rider@example.test")).toBe(user.playerId);
    expect(await auth!.findPlayerId("nobody@example.test")).toBeUndefined();
    await pool!.query("UPDATE users SET deleted_at = now()");
    expect(await auth!.findPlayerId("rider@example.test")).toBeUndefined();
  });

  it("creates a Player before issuing an email-login session for a legacy account", async () => {
    const userId = randomUUID();
    const email = "legacy@example.test";
    await pool!.query("INSERT INTO users (id, email, email_verified_at) VALUES ($1, $2, now())", [userId, email]);
    await pool!.query(
      `INSERT INTO email_codes (id, email, purpose, code_hash, expires_at)
       VALUES ($1, $2, 'login', $3, now() + interval '10 minutes')`,
      [randomUUID(), email, codeHash("123456")]
    );

    const session = (await auth!.emailLogin(email, "123456"))!;

    expect(session.user).toMatchObject({ id: userId, email });
    expect(session.credentials.accessToken).toEqual(expect.any(String));
    expect(await pool!.query("SELECT user_id FROM players WHERE user_id = $1", [userId])).toMatchObject({
      rowCount: 1,
      rows: [{ user_id: userId }]
    });
  });

  const issueCode = (email: string, code: string) => pool!.query(
    `INSERT INTO email_codes (id, email, purpose, code_hash, expires_at)
     VALUES ($1, $2, 'login', $3, now() + interval '10 minutes')`,
    [randomUUID(), email, codeHash(code)]
  );

  it("creates the account with the sign-in code when the address is new", async () => {
    await issueCode("new@example.test", "123456");
    const created = (await auth!.emailLogin("New@Example.test", "123456"))!;
    expect(created).toMatchObject({ created: true, user: { email: "new@example.test", emailVerified: true } });
    expect(await auth!.getSessionUser(created.credentials.accessToken)).toMatchObject({ playerId: created.user.playerId });

    await issueCode("new@example.test", "654321");
    const again = (await auth!.emailLogin("new@example.test", "654321"))!;
    expect(again).toMatchObject({ created: false, user: { id: created.user.id, playerId: created.user.playerId } });
  });

  it("creates no account when the sign-in code is wrong", async () => {
    await issueCode("new@example.test", "123456");
    await expect(auth!.emailLogin("new@example.test", "000000")).rejects.toThrow("invalid or expired");
    expect(await pool!.query("SELECT id FROM users")).toMatchObject({ rowCount: 0 });
  });

  it("does not reopen a deleted account with a sign-in code", async () => {
    await pool!.query("INSERT INTO users (id, email, deleted_at) VALUES ($1, 'gone@example.test', now())", [randomUUID()]);
    await issueCode("gone@example.test", "123456");
    expect(await auth!.emailLogin("gone@example.test", "123456")).toBeUndefined();
  });

  it("deletes the account and all player-owned data", async () => {
    const userId = randomUUID();
    const playerId = randomUUID();
    const email = "delete@example.test";
    const activityId = "activity-to-delete";
    await pool!.query("INSERT INTO users (id, email, email_verified_at) VALUES ($1, $2, now())", [userId, email]);
    await pool!.query("INSERT INTO players (id, user_id, display_name) VALUES ($1, $2, $3)", [playerId, userId, "Delete me"]);
    await pool!.query(
      `INSERT INTO activities (id, player_id, source_type, activity_type, started_at, collected_count, lit_lines, replay_snapshot)
       VALUES ($1, $2, 'fit', 'cycling', now(), 0, '{}', '{}')`,
      [activityId, playerId]
    );
    await pool!.query(
      `INSERT INTO email_codes (id, email, purpose, code_hash, expires_at)
       VALUES ($1, $2, 'login', $3, now() + interval '10 minutes')`,
      [randomUUID(), email, codeHash("123456")]
    );

    await pool!.query("INSERT INTO security_events (id, user_id, event_type, success) VALUES ($1, $2, 'login', true)", [randomUUID(), userId]);

    await pool!.query(
      `INSERT INTO auth_rate_limits (scope, count, window_started_at)
       SELECT unnest($1::text[]), 1, now()`,
      [[`email:register:${email}`, `email:login:${email}`, `email:step_up:${email}`, "email:login:other@example.test"]]
    );

    const user = {
      id: userId,
      email,
      emailVerified: true,
      playerId,
      sessionId: randomUUID(),
      stepUpAt: new Date()
    };
    const intent = await auth!.createDeletionIntent(user);
    await auth!.confirmDeletion(user, intent.confirmationToken);

    expect(await pool!.query("SELECT id FROM users WHERE id = $1", [userId])).toMatchObject({ rowCount: 0 });
    expect(await pool!.query("SELECT id FROM players WHERE id = $1", [playerId])).toMatchObject({ rowCount: 0 });
    expect(await pool!.query("SELECT id FROM activities WHERE id = $1", [activityId])).toMatchObject({ rowCount: 0 });
    expect(await pool!.query("SELECT id FROM email_codes WHERE email = $1", [email])).toMatchObject({ rowCount: 0 });
    expect(await pool!.query("SELECT id FROM security_events")).toMatchObject({ rowCount: 0 });
    expect((await pool!.query("SELECT scope FROM auth_rate_limits")).rows).toEqual([{ scope: "email:login:other@example.test" }]);

    const otherPlayerId = randomUUID();
    await pool!.query("INSERT INTO players (id, display_name) VALUES ($1, 'Other')", [otherPlayerId]);
    await pool!.query(
      `INSERT INTO activities (id, player_id, source_type, activity_type, started_at, collected_count, lit_lines, replay_snapshot)
       VALUES ($1, $2, 'fit', 'cycling', now(), 0, '{}', '{}')`,
      [activityId, otherPlayerId]
    );
  });
  const signIn = async (email: string, code = "123456") => {
    await pool!.query("INSERT INTO users (id, email, email_verified_at) VALUES ($1, $2, now()) ON CONFLICT DO NOTHING", [randomUUID(), email]);
    await pool!.query(
      `INSERT INTO email_codes (id, email, purpose, code_hash, expires_at)
       VALUES ($1, $2, 'login', $3, now() + interval '10 minutes')`,
      [randomUUID(), email, codeHash(code)]
    );
    return (await auth!.emailLogin(email, code))!.credentials;
  };

  it("rotates refresh credentials, rejects replay, and revokes the session on replay", async () => {
    const credentials = await signIn("refresh@example.test");
    const rotated = await auth!.refreshSession(credentials.refreshToken);
    expect(rotated.refreshToken).not.toBe(credentials.refreshToken);
    expect(await auth!.getSessionUser(credentials.accessToken)).toBeUndefined();
    expect((await auth!.getSessionUser(rotated.accessToken))?.email).toBe("refresh@example.test");

    await expect(auth!.refreshSession(credentials.refreshToken)).rejects.toThrow(AuthenticationError);
    expect(await auth!.getSessionUser(rotated.accessToken)).toBeUndefined();
    await expect(auth!.refreshSession(rotated.refreshToken)).rejects.toThrow(AuthenticationError);
  });

  it("rotates the credentials of one session without touching another", async () => {
    const credentials = await signIn("passkey-rotation@example.test");
    const other = await signIn("passkey-rotation@example.test", "654321");
    const user = await auth!.getSessionUser(credentials.accessToken);
    const rotated = await auth!.rotateSession(user!, credentials.accessToken);

    expect(await auth!.getSessionUser(credentials.accessToken)).toBeUndefined();
    expect((await auth!.getSessionUser(rotated.accessToken))?.email).toBe("passkey-rotation@example.test");
    expect(rotated.refreshToken).not.toBe(credentials.refreshToken);
    await expect(auth!.refreshSession(credentials.refreshToken)).rejects.toThrow(AuthenticationError);
    expect(await auth!.getSessionUser(rotated.accessToken)).toBeUndefined();
    expect(await auth!.getSessionUser(other.accessToken)).toBeDefined();
  });

  it("rejects expired access credentials and logout revokes the session", async () => {
    const credentials = await signIn("expiry@example.test");
    await pool!.query("UPDATE sessions SET expires_at = now() - interval '1 minute'");
    expect(await auth!.getSessionUser(credentials.accessToken)).toBeUndefined();
    const refreshed = await auth!.refreshSession(credentials.refreshToken);
    expect(await auth!.getSessionUser(refreshed.accessToken)).toBeDefined();

    await auth!.logout(refreshed.accessToken);
    expect(await auth!.getSessionUser(refreshed.accessToken)).toBeUndefined();
    await expect(auth!.refreshSession(refreshed.refreshToken)).rejects.toThrow(AuthenticationError);
  });

  const ids = async (table: string, column = "id"): Promise<string[]> =>
    (await pool!.query<{ value: string }>(`SELECT ${column} AS value FROM ${table} ORDER BY 1`)).rows.map(({ value }) => value);

  it("cleans up codes, challenges, intents, rate limits and old security events, and keeps what still counts", async () => {
    const userId = randomUUID();
    await pool!.query("INSERT INTO users (id, email) VALUES ($1, 'cleanup@example.test')", [userId]);
    const [live, used, expired] = [randomUUID(), randomUUID(), randomUUID()];
    const rows = [[live, "5 minutes", false], [used, "5 minutes", true], [expired, "-1 minute", false]] as const;
    for (const [id, expiresIn, isUsed] of rows) {
      const values = [id, id, expiresIn, isUsed];
      await pool!.query(
        `INSERT INTO email_codes (id, email, purpose, code_hash, expires_at, used_at)
         VALUES ($1, 'nobody@example.test', 'login', $2, now() + $3::interval, CASE WHEN $4 THEN now() END)`, values
      );
      await pool!.query(
        `INSERT INTO auth_challenges (id, purpose, challenge, expires_at, used_at)
         VALUES ($1, 'passkey_login', $2, now() + $3::interval, CASE WHEN $4 THEN now() END)`, values
      );
      await pool!.query(
        `INSERT INTO deletion_intents (id, confirmation_token_hash, expires_at, completed_at, user_id)
         VALUES ($1, $2, now() + $3::interval, CASE WHEN $4 THEN now() END, $5)`, [...values, userId]
      );
    }
    await pool!.query(
      `INSERT INTO auth_rate_limits (scope, count, window_started_at)
       VALUES ('running', 5, now() - interval '9 minutes'), ('over', 5, now() - interval '11 minutes')`
    );
    const recent = randomUUID();
    await pool!.query(
      `INSERT INTO security_events (id, user_id, event_type, success, created_at)
       VALUES ($1, $3, 'email_login', true, now() - interval '89 days'), ($2, $3, 'email_login', true, now() - interval '91 days')`,
      [recent, randomUUID(), userId]
    );

    await auth!.deleteExpired();

    expect(await ids("email_codes")).toEqual([live]);
    expect(await ids("auth_challenges")).toEqual([live]);
    expect(await ids("deletion_intents")).toEqual([live]);
    expect(await ids("auth_rate_limits", "scope")).toEqual(["running"]);
    expect(await ids("security_events")).toEqual([recent]);
  });

  it("cleans up ended sessions only, and a replayed refresh credential still revokes its session", async () => {
    const revoked = await signIn("sessions@example.test");
    await auth!.logout(revoked.accessToken);
    const over = await signIn("sessions@example.test", "222222");
    const overId = (await auth!.getSessionUser(over.accessToken))!.sessionId;
    await pool!.query("UPDATE sessions SET absolute_expires_at = now() - interval '1 minute' WHERE id = $1", [overId]);
    const lasting = await signIn("sessions@example.test", "333333");
    const lastingId = (await auth!.getSessionUser(lasting.accessToken))!.sessionId;
    const rotated = await auth!.refreshSession(lasting.refreshToken);
    // The access credential has run out, the session has not.
    await pool!.query("UPDATE sessions SET expires_at = now() - interval '1 day' WHERE id = $1", [lastingId]);

    await auth!.deleteExpired();

    expect(await ids("sessions")).toEqual([lastingId]);
    await expect(auth!.refreshSession(lasting.refreshToken)).rejects.toThrow(AuthenticationError);
    expect((await pool!.query("SELECT revoked_at IS NOT NULL AS revoked FROM sessions")).rows).toEqual([{ revoked: true }]);
    await expect(auth!.refreshSession(rotated.refreshToken)).rejects.toThrow(AuthenticationError);
  });

  it("logout-all revokes every session", async () => {
    const first = await signIn("all@example.test");
    const user = (await auth!.getSessionUser(first.accessToken))!;
    await auth!.logoutAll(user.id);
    expect(await auth!.getSessionUser(first.accessToken)).toBeUndefined();
    await expect(auth!.refreshSession(first.refreshToken)).rejects.toThrow(AuthenticationError);
  });
});
