import { randomUUID } from "node:crypto";
import { mkdtemp, rm } from "node:fs/promises";
import { tmpdir } from "node:os";
import path from "node:path";
import type { AuthenticationResponseJSON, RegistrationResponseJSON } from "@simplewebauthn/server";
import express, { type NextFunction, type Request, type Response } from "express";
import { rateLimit } from "express-rate-limit";
import helmet from "helmet";
import multer from "multer";
import { deriveActivity } from "./activity.js";
import { createActivityProcessor } from "./activityProcessing.js";
import { summarizeActivities } from "./activitySummary.js";
import { AuthService, AuthenticationError, EmailSender, type SessionResult, type SessionUser } from "./auth.js";
import { config } from "./config.js";
import { isLocalDevRequest } from "./devSignIn.js";
import type { ActivityImportResult, ActivityType } from "./domain.js";
import { ActivityImportRejectedError, UserInputError } from "./errors.js";
import { GarminPersonalClient } from "./garmin/personalClient.js";
import { pollGarmin, ProblemLog, startGarminLoop } from "./garmin/personalPoller.js";
import { processIncoming } from "./incomingActivities.js";
import { isLightStyle } from "./litWorld.js";
import { androidAssetLinks, appleAppSiteAssociation } from "./nativeAssociation.js";
import { ActivityRepository } from "./persistence/activityRepository.js";
import { CollectibleRepository } from "./persistence/collectibleRepository.js";
import { createDatabasePool } from "./persistence/database.js";
import { IncomingActivityRepository } from "./persistence/incomingActivityRepository.js";
import { migrate } from "./persistence/migrate.js";
import { PushDeviceRepository } from "./persistence/pushDeviceRepository.js";
import { resetPlayerData } from "./persistence/resetPlayerData.js";
import { StravaConnectionRepository } from "./persistence/stravaConnectionRepository.js";
import { Announcer } from "./push/announcer.js";
import { ApnsClient } from "./push/apns.js";
import { parseDeviceRegistration } from "./push/deviceRegistration.js";
import { StravaClient } from "./strava/client.js";
import { StravaError } from "./strava/errors.js";
import { StravaService } from "./strava/service.js";
import { TokenCipher } from "./strava/tokenCipher.js";
import { declaredSport, parseImportSport, parseTrackFile } from "./trackFile.js";

interface AppRequest extends Request {
  user?: SessionUser;
  sessionToken?: string;
}

if (!config.databaseUrl) throw new Error("DATABASE_URL is required.");
const databasePool = createDatabasePool(config.databaseUrl);
await migrate(databasePool);
const activityRepository = new ActivityRepository(databasePool, config.devTools);
const pushDeviceRepository = new PushDeviceRepository(databasePool);
const smtpConfig = config.smtpHost && config.smtpUser && config.smtpPassword && config.mailFrom
  ? {
      host: config.smtpHost,
      port: config.smtpPort,
      secure: config.smtpSecure,
      user: config.smtpUser,
      password: config.smtpPassword,
      from: config.mailFrom
    }
  : undefined;
const authService = new AuthService(databasePool, {
  rpId: config.webauthnRpId,
  rpName: config.webauthnRpName,
  origin: config.webauthnOrigin,
  extraOrigins: config.webauthnExtraOrigins,
  production: config.nodeEnv === "production"
}, new EmailSender(config.nodeEnv === "production", smtpConfig));
const processActivity = createActivityProcessor(new CollectibleRepository(databasePool), config.worldQueryPaddingMeters);
const stravaService = config.strava
  ? new StravaService(
      new StravaClient(config.strava),
      new StravaConnectionRepository(databasePool, new TokenCipher(config.strava.tokenEncryptionKey)),
      activityRepository,
      processActivity,
      config.devTools ? 30 : config.strava.recentActivityLimit,
      config.devTools
    )
  : undefined;


// Uploaded files only wait here until they are read.
const uploadTrack = multer({
  dest: await mkdtemp(path.join(tmpdir(), "staza-uploads-")),
  limits: { fileSize: config.maxUploadBytes, files: 1 }
}).single("fit");

const importActivity = async (playerId: string, importKey: string, file: string, sport: ActivityType): Promise<ActivityImportResult> => {
  const existing = await activityRepository.getActivityByImportKey(playerId, importKey);
  if (existing) return { activity: existing, inserted: false };
  const { track, metadata } = await parseTrackFile(file);
  const activity = deriveActivity(randomUUID(), track, sport, metadata);
  return activityRepository.persistCompletedActivity(playerId, activity, await processActivity(activity), importKey);
};

const app = express();
app.set("trust proxy", 1);
app.use(helmet({
  hsts: config.nodeEnv === "production" ? { maxAge: 31_536_000, includeSubDomains: true } : false
}));
app.use(express.json({ limit: "16kb" }));

const sessionBody = (session: SessionResult) => ({
  user: { email: session.user.email, emailVerified: session.user.emailVerified },
  credentials: session.credentials
});
const optionalUser = async (request: AppRequest, _response: Response, next: NextFunction): Promise<void> => {
  try {
    request.sessionToken = /^Bearer\s+(\S+)$/i.exec(request.header("Authorization") ?? "")?.[1];
    request.user = await authService.getSessionUser(request.sessionToken);
    next();
  } catch (error) {
    next(error);
  }
};
const requireUser = (request: AppRequest, response: Response, next: NextFunction): void => {
  if (!request.user) {
    response.status(401).json({ error: "Sign in is required." });
    return;
  }
  next();
};
const authLimiter = rateLimit({ windowMs: 10 * 60_000, limit: 20, standardHeaders: "draft-7", legacyHeaders: false });

app.post("/api/auth/register/code", authLimiter, async (request, response, next) => {
  try {
    await authService.requestEmailCode(request.body?.email, "register");
    response.status(202).json({ message: "If the address can receive a code, it will arrive shortly." });
  } catch (error) { next(error); }
});
app.post("/api/auth/register/verify", authLimiter, async (request, response, next) => {
  try {
    const session = await authService.register(request.body?.email, request.body?.code);
    response.status(201).json({ ...sessionBody(session), passkeySetupRequired: true });
  } catch (error) { next(error); }
});
app.post("/api/auth/email-code/request", authLimiter, async (request, response, next) => {
  try {
    await authService.requestEmailCode(request.body?.email, "login");
    response.status(202).json({ message: "If the address can receive a code, it will arrive shortly." });
  } catch (error) { next(error); }
});
app.post("/api/auth/email-code/verify", authLimiter, async (request, response, next) => {
  try {
    const session = await authService.emailLogin(request.body?.email, request.body?.code);
    response.json(session
      ? { authenticated: true, ...sessionBody(session), passkeySetupRequired: session.created }
      : { authenticated: false });
  } catch (error) { next(error); }
});
app.post("/api/auth/passkeys/login/options", authLimiter, async (_request, response, next) => {
  try { response.json(await authService.loginOptions()); } catch (error) { next(error); }
});
app.post("/api/auth/passkeys/login/verify", authLimiter, async (request, response, next) => {
  try {
    const session = await authService.verifyLogin(request.body as AuthenticationResponseJSON);
    response.json(sessionBody(session));
  } catch (error) { next(error); }
});
// Dev sign-in: only with dev tools on, and only for requests straight from this computer.
const requireLocalDev = (request: Request, response: Response, next: NextFunction): void => {
  if (!isLocalDevRequest({ remoteAddress: request.socket.remoteAddress, host: request.header("Host"), headers: request.headers })) {
    response.status(404).json({ error: "Not found." });
    return;
  }
  next();
};
if (config.devTools) {
  app.get("/api/dev/accounts", requireLocalDev, async (_request, response, next) => {
    try { response.json({ accounts: await authService.devAccounts() }); } catch (error) { next(error); }
  });
  app.post("/api/dev/sign-in", requireLocalDev, async (request, response, next) => {
    try {
      const session = await authService.devLogin(request.body?.email);
      response.json({ authenticated: true, ...sessionBody(session) });
    } catch (error) { next(error); }
  });
}
app.post("/api/auth/native/refresh", authLimiter, async (request, response, next) => {
  try {
    response.json({ credentials: await authService.refreshSession(request.body?.refreshToken) });
  } catch (error) { next(error); }
});
app.use("/api", optionalUser);
app.get("/api/auth/session", (request: AppRequest, response) => {
  response.json(request.user ? {
    authenticated: true,
    user: { email: request.user.email, emailVerified: request.user.emailVerified },
    devTools: config.devTools,
    push: config.apns !== undefined
  } : { authenticated: false });
});
if (config.devTools) {
  app.post("/api/dev/reset-data", requireUser, async (request: AppRequest, response, next) => {
    try {
      response.json(await resetPlayerData(databasePool, request.user!.playerId));
    } catch (error) { next(error); }
  });
}
// Also without a push key: the device is known as soon as there is one.
app.put("/api/push/device", requireUser, async (request: AppRequest, response, next) => {
  try {
    const device = parseDeviceRegistration(request.body);
    if (!device) {
      response.status(400).json({ error: "Unknown device." });
      return;
    }
    await pushDeviceRepository.register(request.user!, device);
    response.status(204).end();
  } catch (error) { next(error); }
});
app.post("/api/auth/logout", requireUser, async (request: AppRequest, response, next) => {
  try { await authService.logout(request.sessionToken); response.status(204).end(); } catch (error) { next(error); }
});
app.post("/api/auth/logout-all", requireUser, async (request: AppRequest, response, next) => {
  try { await authService.logoutAll(request.user!.id); response.status(204).end(); } catch (error) { next(error); }
});
app.post("/api/auth/passkeys/register/options", requireUser, async (request: AppRequest, response, next) => {
  try { response.json(await authService.registrationOptions(request.user!)); } catch (error) { next(error); }
});
app.post("/api/auth/passkeys/register/verify", requireUser, async (request: AppRequest, response, next) => {
  try {
    await authService.verifyRegistration(request.user!, request.body as RegistrationResponseJSON, request.body?.name);
    response.json({ credentials: await authService.rotateSession(request.user!, request.sessionToken) });
  } catch (error) { next(error); }
});
app.get("/api/auth/passkeys", requireUser, async (request: AppRequest, response, next) => {
  try { response.json(await authService.listPasskeys(request.user!.id)); } catch (error) { next(error); }
});
app.delete("/api/auth/passkeys/:id", requireUser, async (request: AppRequest, response, next) => {
  try { await authService.deletePasskey(request.user!, String(request.params.id)); response.status(204).end(); } catch (error) { next(error); }
});
app.post("/api/auth/step-up/email/request", requireUser, authLimiter, async (request: AppRequest, response, next) => {
  try {
    await authService.requestEmailCode(request.user!.email, "step_up");
    response.status(202).json({ message: "A verification code has been sent." });
  } catch (error) { next(error); }
});
app.post("/api/auth/step-up/email/verify", requireUser, authLimiter, async (request: AppRequest, response, next) => {
  try {
    await authService.verifyStepUp(request.user!, request.sessionToken!, request.body?.code);
    response.status(204).end();
  } catch (error) { next(error); }
});
app.get("/api/account/export", requireUser, async (request: AppRequest, response, next) => {
  try {
    if (!authService.isFreshStepUp(request.user!)) throw new UserInputError("Recent step-up authentication is required.");
    response.attachment("staza-account-export.json").json(await authService.exportAccount(request.user!));
  } catch (error) { next(error); }
});
app.post("/api/account/deletion-intent", requireUser, async (request: AppRequest, response, next) => {
  try { response.status(201).json(await authService.createDeletionIntent(request.user!)); } catch (error) { next(error); }
});
app.post("/api/account/delete", requireUser, async (request: AppRequest, response, next) => {
  try {
    await authService.confirmDeletion(request.user!, request.body?.confirmationToken);
    response.status(204).end();
  } catch (error) { next(error); }
});
const stravaLimiter = rateLimit({
  windowMs: 15 * 60_000,
  limit: 30,
  standardHeaders: "draft-7",
  legacyHeaders: false,
  keyGenerator: (request) => (request as AppRequest).user?.playerId ?? "anonymous"
});
const requireStrava = (_request: Request, _response: Response, next: NextFunction): void => {
  next(stravaService ? undefined : new StravaError("strava_disabled"));
};
app.get("/api/integrations/strava", requireUser, async (request: AppRequest, response, next) => {
  try {
    if (!stravaService) {
      response.json({ enabled: false, status: "disconnected" });
      return;
    }
    response.json({ enabled: true, recentLimit: stravaService.limit, ...(await stravaService.status(request.user!.playerId)) });
  } catch (error) { next(error); }
});
app.post("/api/integrations/strava/authorize", requireUser, requireStrava, stravaLimiter, async (request: AppRequest, response, next) => {
  try {
    response.json({ authorizationUrl: await stravaService!.startAuthorization(request.user!.playerId, request.user!.sessionId) });
  } catch (error) { next(error); }
});
// Strava returns to a system browser without a session. It only hands the code back to the app,
// which completes the link with its own session (see /native/complete).
app.get("/api/integrations/strava/callback", requireStrava, async (request, response, next) => {
  try {
    response.set("Cache-Control", "no-store").redirect(303, await stravaService!.callbackRedirect(request.query));
  } catch (error) { next(error); }
});
app.post("/api/integrations/strava/native/complete", requireUser, requireStrava, stravaLimiter, async (request: AppRequest, response, next) => {
  try {
    const { state, code, scope, error } = request.body ?? {};
    response.set("Cache-Control", "no-store").json(await stravaService!.completeAuthorization(request.user!, { state, code, scope, error }));
  } catch (error) { next(error); }
});
app.delete("/api/integrations/strava", requireUser, requireStrava, async (request: AppRequest, response, next) => {
  try { response.json(await stravaService!.disconnect(request.user!.playerId)); } catch (error) { next(error); }
});
app.get("/api/integrations/strava/activities", requireUser, requireStrava, stravaLimiter, async (request: AppRequest, response, next) => {
  try {
    response.set("Cache-Control", "no-store").json(await stravaService!.listRecent(request.user!.playerId));
  } catch (error) { next(error); }
});
app.post("/api/integrations/strava/activities/:id/import", requireUser, requireStrava, stravaLimiter, async (request: AppRequest, response, next) => {
  try {
    const result = await stravaService!.importActivity(request.user!.playerId, String(request.params.id));
    response.status(result.inserted ? 201 : 200).json(result);
  } catch (error) { next(error); }
});

const sendWellKnown = (document: () => unknown) => (_request: Request, response: Response): void => {
  response.type("application/json").set("Cache-Control", "public, max-age=300").send(JSON.stringify(document()));
};
app.get("/.well-known/apple-app-site-association", sendWellKnown(() => appleAppSiteAssociation(config)));
app.get("/.well-known/assetlinks.json", sendWellKnown(() => androidAssetLinks(config)));
// Container and deployment health checks.
app.get("/", (_request, response) => {
  response.json({ name: "Staza" });
});

app.post("/api/activities/import", requireUser, uploadTrack, async (request: AppRequest, response, next) => {
  try {
    if (!request.file) throw new UserInputError("One FIT or GPX file is required.");
    const sport = parseImportSport(request.body?.sport);
    const importKey = request.header("Idempotency-Key");
    if (!importKey || !/^[a-zA-Z0-9-]{16,128}$/.test(importKey)) {
      throw new UserInputError("A valid Idempotency-Key is required for activity import.");
    }
    response.status(201).json(await importActivity(request.user!.playerId, importKey, request.file.path, sport));
  } catch (error) {
    next(error);
  } finally {
    if (request.file) await rm(request.file.path, { force: true });
  }
});

app.post("/api/activities/inspect", requireUser, uploadTrack, async (request: AppRequest, response, next) => {
  try {
    if (!request.file) throw new UserInputError("One FIT or GPX file is required.");
    const { metadata } = await parseTrackFile(request.file.path);
    const sport = declaredSport(metadata.activityType);
    response.json(sport ? { sport } : {});
  } catch (error) {
    next(error);
  } finally {
    if (request.file) await rm(request.file.path, { force: true });
  }
});

app.get("/api/activities", requireUser, async (request: AppRequest, response, next) => {
  try {
    response.json(await activityRepository.listActivities(request.user!.playerId));
  } catch (error) {
    next(error);
  }
});

app.get("/api/activities/summary", requireUser, async (request: AppRequest, response, next) => {
  try {
    response.json(summarizeActivities(await activityRepository.listActivities(request.user!.playerId)));
  } catch (error) {
    next(error);
  }
});

app.get("/api/activities/:id", requireUser, async (request: AppRequest, response, next) => {
  try {
    const activity = await activityRepository.getActivity(request.user!.playerId, String(request.params.id));
    if (!activity) {
      response.status(404).json({ error: "Activity not found." });
      return;
    }
    response.json(activity);
  } catch (error) {
    next(error);
  }
});

app.post("/api/activities/noticed", requireUser, async (request: AppRequest, response, next) => {
  try {
    const ids: unknown = request.body?.ids;
    if (!Array.isArray(ids) || ids.length < 1 || ids.length > 100 || !ids.every((id) => typeof id === "string")) {
      response.status(400).json({ error: "Between 1 and 100 activity ids are required." });
      return;
    }
    await activityRepository.markNoticed(request.user!.playerId, ids);
    response.json({ noticed: true });
  } catch (error) {
    next(error);
  }
});

app.post("/api/activities/:id/opened", requireUser, async (request: AppRequest, response, next) => {
  try {
    if (!await activityRepository.markOpened(request.user!.playerId, String(request.params.id))) {
      response.status(404).json({ error: "Activity not found." });
      return;
    }
    response.json({ opened: true });
  } catch (error) {
    next(error);
  }
});

app.post("/api/activities/:id/light-style", requireUser, async (request: AppRequest, response, next) => {
  try {
    const style: unknown = request.body?.lightStyle;
    if (!isLightStyle(style)) {
      response.status(400).json({ error: "Unknown light style." });
      return;
    }
    if (!await activityRepository.setLightStyle(request.user!.playerId, String(request.params.id), style)) {
      response.status(404).json({ error: "Activity not found." });
      return;
    }
    response.json({ lightStyle: style });
  } catch (error) {
    next(error);
  }
});

// Whole tracks, also around home: only ever the signed-in player's own, never for others or shared caches.
app.get("/api/world/lit", requireUser, async (request: AppRequest, response, next) => {
  try {
    response.set("Cache-Control", "private, no-cache");
    response.json({ activities: await activityRepository.listLitActivities(request.user!.playerId) });
  } catch (error) {
    next(error);
  }
});

// The app reads tiles, fonts and icons from this style, so the map provider stays a server setting.
app.get("/api/world/basemap", requireUser, (_request, response) => {
  response.json({ styleUrl: config.basemapStyleUrl });
});

app.get("/api/player/profile", requireUser, async (request: AppRequest, response, next) => {
  try {
    response.json(await activityRepository.getProfile(request.user!.playerId));
  } catch (error) {
    next(error);
  }
});

app.use((_request, response) => {
  response.status(404).json({ error: "Not found." });
});

app.use((error: Error, _request: Request, response: Response, _next: NextFunction) => {
  if (error instanceof AuthenticationError) {
    response.status(401).json({ error: error.message });
    return;
  }
  if (error instanceof StravaError) {
    if (error.status >= 500) console.error("Strava request failed:", error.code);
    if (error.retryAfterSeconds !== undefined) response.set("Retry-After", String(error.retryAfterSeconds));
    response.status(error.status).json({ error: error.message, code: error.code });
    return;
  }
  if (error instanceof ActivityImportRejectedError) {
    response.status(409).json({ error: error.message, code: error.code, ...error.details });
    return;
  }
  console.error("Request failed:", error);
  const isInputError = error instanceof multer.MulterError || error instanceof UserInputError;
  response.status(isInputError ? 400 : 500).json({
    error: error instanceof multer.MulterError ? `Upload rejected: ${error.message}` : error.message
  });
});

app.listen(config.port, () => {
  console.log(`Staza listening on port ${config.port}`);
});

if (config.garminPersonal) {
  const { apiKey, playerEmail, pollSeconds } = config.garminPersonal;
  const client = new GarminPersonalClient(apiKey);
  const inbox = new IncomingActivityRepository(databasePool);
  const announcer = config.apns ? new Announcer(pushDeviceRepository, new ApnsClient(config.apns)) : undefined;
  const problems = new ProblemLog();
  startGarminLoop(
    () => pollGarmin({
      client, inbox, problems, intervalMs: pollSeconds * 1_000, findPlayerId: () => authService.findPlayerId(playerEmail)
    }),
    () => processIncoming({
      inbox, processActivity, announcer, activities: activityRepository, fetchFile: ({ externalId }) => client.download(externalId)
    })
  );
}
