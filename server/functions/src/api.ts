// The HTTP API (spec/protocol.md):
//   tool: POST /v1/requests, GET /v1/requests/:id
//   app:  POST /v1/devices, PATCH /v1/devices/:id, POST /v1/integrations,
//         DELETE /v1/integrations/:id, POST /v1/requests/:id/decision

import { Timestamp } from "firebase-admin/firestore";
import { appAuth, bad, conflict, HttpError, jsonBody, notFound, Router, toolAuth, type Ctx } from "./http.ts";
import { authHash, fromB64url, HASH_RE, ID_RE, newId, newSecret, TIME_RE, validEncryptionKey, validSigningKey, verifyDecision, webhookSecret } from "./crypto.ts";
import { expireIfDue, finish } from "./lifecycle.ts";
import { pushRequest } from "./push.ts";
import { COL, LIMITS, viewOf } from "./store.ts";
import { validCallbackUrl } from "./webhook.ts";

/** One line of plain text: control characters and runs of whitespace become a single space. */
function text(value: unknown, field: string, max: number, required: boolean): string | undefined {
  if (value === undefined || value === null || value === "") {
    if (required) throw bad(`${field} is required`);
    return undefined;
  }
  if (typeof value !== "string") throw bad(`${field} must be a string`);
  const clean = value.replace(/[\s\p{Cc}]+/gu, " ").trim();
  if (!clean && required) throw bad(`${field} is required`);
  if (clean.length > max) throw bad(`${field} is longer than ${max} characters`);
  return clean || undefined;
}

const limited = (message: string) => new HttpError(429, "rate_limited", message);

const devicesOf = (ctx: Ctx, uid: string) => ctx.deps.db.collection(COL.users).doc(uid).collection(COL.devices);

export const router = new Router()
  // ---------- app: devices ----------
  .on("POST", "/v1/devices", async (ctx) => {
    const uid = await appAuth(ctx);
    const b = jsonBody(ctx);
    const name = text(b.name, "name", LIMITS.nameChars, true);
    if (!validSigningKey(b.signingKey)) throw bad("signingKey must be a P-256 uncompressed point (65 bytes, b64url)");
    if (!validEncryptionKey(b.encryptionKey)) throw bad("encryptionKey must be an X25519 public key (32 bytes, b64url)");
    const fcmToken = text(b.fcmToken, "fcmToken", 4096, false) ?? null;
    const existing = (await devicesOf(ctx, uid).count().get()).data().count;
    if (existing >= LIMITS.devicesPerUser) throw limited(`At most ${LIMITS.devicesPerUser} devices per account`);
    const id = newId("dev");
    await devicesOf(ctx, uid).doc(id).set({ name, signingKey: b.signingKey, encryptionKey: b.encryptionKey, fcmToken, createdAt: Timestamp.fromDate(ctx.deps.now()) });
    return { id };
  })

  .on("PATCH", "/v1/devices/:id", async (ctx) => {
    const uid = await appAuth(ctx);
    const b = jsonBody(ctx);
    const ref = devicesOf(ctx, uid).doc(ctx.params.id);
    if (!ID_RE.test(ctx.params.id) || !(await ref.get()).exists) throw notFound("No such device");
    const update: Record<string, unknown> = {};
    if (b.name !== undefined) update.name = text(b.name, "name", LIMITS.nameChars, true);
    if (b.fcmToken !== undefined) update.fcmToken = text(b.fcmToken, "fcmToken", 4096, false) ?? null;
    if (Object.keys(update).length) await ref.update(update);
    return { id: ctx.params.id };
  })

  // ---------- app: integrations ----------
  .on("POST", "/v1/integrations", async (ctx) => {
    const uid = await appAuth(ctx);
    const b = jsonBody(ctx);
    const name = text(b.name, "name", LIMITS.nameChars, true);
    if (typeof b.deviceId !== "string" || !ID_RE.test(b.deviceId) || !(await devicesOf(ctx, uid).doc(b.deviceId).get()).exists) {
      throw bad("deviceId must be one of your devices");
    }
    const active = await ctx.deps.db.collection(COL.integrations).where("uid", "==", uid).where("revokedAt", "==", null).count().get();
    if (active.data().count >= LIMITS.integrationsPerUser) throw limited(`At most ${LIMITS.integrationsPerUser} integrations per account`);
    const id = newId("int");
    const secret = newSecret();
    const batch = ctx.deps.db.batch();
    batch.set(ctx.deps.db.collection(COL.integrations).doc(id), { uid, name, deviceIds: [b.deviceId], createdAt: Timestamp.fromDate(ctx.deps.now()), revokedAt: null });
    batch.set(ctx.deps.db.collection(COL.integrationSecrets).doc(id), { authHash: authHash(secret), webhookSecret: webhookSecret(secret) });
    await batch.commit();
    return { id, secret }; // shown once; the app builds the connection string with its own keys
  })

  .on("DELETE", "/v1/integrations/:id", async (ctx) => {
    const uid = await appAuth(ctx);
    const ref = ctx.deps.db.collection(COL.integrations).doc(ctx.params.id);
    const snap = ID_RE.test(ctx.params.id) ? await ref.get() : null;
    if (!snap || !snap.exists || snap.get("uid") !== uid) throw notFound("No such integration");
    if (!snap.get("revokedAt")) await ref.update({ revokedAt: Timestamp.fromDate(ctx.deps.now()) });
    return { id: ctx.params.id };
  })

  // ---------- tool: requests ----------
  .on("POST", "/v1/requests", async (ctx) => {
    const integ = await toolAuth(ctx);
    const b = jsonBody(ctx);
    const now = ctx.deps.now();

    const payload = fromB64url(b.payload);
    if (!payload || payload.length < 29 || payload[0] !== 1 || String(b.payload).length > LIMITS.payloadChars) {
      throw bad(`payload must be a v1 data box, b64url, at most ${LIMITS.payloadChars} characters`);
    }
    if (typeof b.contentHash !== "string" || !HASH_RE.test(b.contentHash)) throw bad("contentHash must be 64 lowercase hex characters");
    const keys = b.keys as Record<string, unknown>;
    if (!keys || typeof keys !== "object" || Array.isArray(keys) || !Object.keys(keys).length) throw bad("keys must map device ids to key boxes");
    for (const [deviceId, box] of Object.entries(keys)) {
      if (!integ.deviceIds.includes(deviceId)) throw bad(`device ${deviceId} isn't part of this integration`);
      const raw = fromB64url(box);
      if (!raw || raw.length !== 93 || raw[0] !== 1) throw bad(`keys.${deviceId} must be a 93-byte v1 key box`);
    }
    const expiresMs = typeof b.expiresAt === "string" && TIME_RE.test(b.expiresAt) ? Date.parse(b.expiresAt) : NaN;
    if (!(expiresMs - now.getTime() >= LIMITS.minTtlMs && expiresMs - now.getTime() <= LIMITS.maxTtlMs)) {
      throw bad("expiresAt must be an ISO UTC time between 1 minute and 7 days from now");
    }
    const hint = text(b.hint, "hint", LIMITS.hintChars, false);
    if (b.callbackUrl !== undefined && !validCallbackUrl(b.callbackUrl, ctx.deps.emulator)) throw bad("callbackUrl must be an https URL on a named host");

    const ref = ctx.deps.db.collection(COL.requests).doc(newId("req"));
    const integRef = ctx.deps.db.collection(COL.integrations).doc(integ.id);
    const expiresAt = new Date(expiresMs);
    const hour = Math.floor(now.getTime() / 3_600_000);
    await ctx.deps.db.runTransaction(async (tx) => {
      const rate = (await tx.get(integRef)).get("rate") || {};
      const count = rate.hour === hour ? Number(rate.count) || 0 : 0;
      if (count >= LIMITS.requestsPerHour) throw limited(`At most ${LIMITS.requestsPerHour} requests per hour per integration`);
      tx.update(integRef, { rate: { hour, count: count + 1 } });
      tx.set(ref, {
      uid: integ.uid,
      integrationId: integ.id,
      integrationName: integ.name,
      status: "pending",
      payload: b.payload,
      keys,
      deviceIds: Object.keys(keys),
      contentHash: b.contentHash,
      hint: hint ?? null,
      callbackUrl: b.callbackUrl ?? null,
      createdAt: Timestamp.fromDate(now),
      expiresAt: expiresAt.toISOString(),
      deleteAt: Timestamp.fromMillis(expiresAt.getTime() + LIMITS.keepMs),
      });
    });
    await pushRequest(ctx.deps, integ.uid, Object.keys(keys), ref.id, integ.name, hint || "needs your approval");
    return { id: ref.id, status: "pending", expiresAt: expiresAt.toISOString() };
  })

  .on("GET", "/v1/requests/:id", async (ctx) => {
    const integ = await toolAuth(ctx);
    const ref = ctx.deps.db.collection(COL.requests).doc(ctx.params.id);
    const data = ID_RE.test(ctx.params.id) ? await expireIfDue(ctx.deps, ref) : null;
    if (!data || data.integrationId !== integ.id) throw notFound("No such request");
    return viewOf(ref.id, data);
  })

  // ---------- app: decide ----------
  .on("POST", "/v1/requests/:id/decision", async (ctx) => {
    const uid = await appAuth(ctx);
    const b = jsonBody(ctx);
    const { deviceId, decision, decidedAt, signature } = b as Record<string, string>;
    if (typeof deviceId !== "string" || !ID_RE.test(deviceId)) throw bad("deviceId is required");
    if (decision !== "approve" && decision !== "deny") throw bad("decision must be approve or deny");
    if (typeof decidedAt !== "string" || !TIME_RE.test(decidedAt)) throw bad("decidedAt must be an ISO UTC time");
    if (typeof signature !== "string" || !signature) throw bad("signature is required");
    const now = ctx.deps.now();
    if (Math.abs(Date.parse(decidedAt) - now.getTime()) > LIMITS.clockSkewMs) throw bad("decidedAt is too far from the server clock");

    const device = await devicesOf(ctx, uid).doc(deviceId).get();
    if (!device.exists) throw new HttpError(403, "unknown_device", "Not one of your devices");

    const ref = ctx.deps.db.collection(COL.requests).doc(ctx.params.id);
    if (!ID_RE.test(ctx.params.id)) throw notFound("No such request");
    const outcome = await ctx.deps.db.runTransaction(async (tx) => {
      const snap = await tx.get(ref);
      const data = snap.data();
      if (!data || data.uid !== uid) throw notFound("No such request");
      if (!(data.deviceIds || []).includes(deviceId)) throw new HttpError(403, "not_a_recipient", "This request wasn't sent to this device");
      if (data.status !== "pending") throw conflict(`This request is already ${data.status}`, "not_pending");
      if (Date.parse(data.expiresAt) <= now.getTime()) {
        tx.update(ref, finish(data, "expired", now));
        return "expired" as const;
      }
      const d = { requestId: ref.id, contentHash: data.contentHash, decision, decidedAt, deviceId } as const;
      if (!verifyDecision(d, signature, device.get("signingKey"))) throw bad("The signature doesn't verify for this request and device", "bad_signature");
      const status = decision === "approve" ? "approved" : "denied";
      tx.update(ref, finish(data, status, now, { decision: { decision, decidedAt, deviceId, signature } }));
      return status;
    });
    if (outcome === "expired") throw conflict("This request expired", "expired");
    return { id: ref.id, status: outcome };
  });
