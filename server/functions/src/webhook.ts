// Delivers the webhook when a request is approved or denied. Runs from a Firestore trigger with retries: a non-2xx answer
// throws so the platform retries, for up to LIMITS.webhookRetryMs.

import { logger } from "firebase-functions/v2";
import { FieldValue, Timestamp } from "firebase-admin/firestore";
import { webhookSignature } from "./crypto.ts";
import { COL, LIMITS, NOTIFIED, viewOf, type Deps } from "./store.ts";

/** https only; under the emulator also http://localhost / 127.0.0.1 (tests run a local receiver). */
export function validCallbackUrl(value: unknown, emulator: boolean): value is string {
  if (typeof value !== "string" || !value || value.length > LIMITS.callbackUrlChars) return false;
  let url: URL;
  try {
    url = new URL(value);
  } catch {
    return false;
  }
  if (url.username || url.password) return false;
  const local = url.hostname === "localhost" || url.hostname === "127.0.0.1";
  if (emulator && local) return url.protocol === "http:" || url.protocol === "https:";
  if (url.protocol !== "https:" || local) return false;
  // No IP literals: callbacks go to named hosts (keeps casual SSRF at the metadata server / LAN out).
  if (/^\[.*\]$/.test(url.hostname) || /^\d{1,3}(\.\d{1,3}){3}$/.test(url.hostname)) return false;
  return true;
}

export async function deliverWebhook(deps: Deps, requestId: string): Promise<void> {
  const ref = deps.db.collection(COL.requests).doc(requestId);
  const snap = await ref.get();
  const data = snap.data();
  if (!data || !data.callbackUrl || !NOTIFIED.includes(data.status)) return;
  if (!data.webhook || data.webhook.state !== "pending") return; // delivered, failed, or never queued

  const now = deps.now();
  const finishedAt: Date = data.finishedAt instanceof Timestamp ? data.finishedAt.toDate() : now;
  const giveUp = now.getTime() - finishedAt.getTime() > LIMITS.webhookRetryMs;
  const fail = (error: string) =>
    ref.update({ "webhook.state": giveUp ? "failed" : "pending", "webhook.attempts": FieldValue.increment(1), "webhook.lastError": error.slice(0, 300) });

  if (!validCallbackUrl(data.callbackUrl, deps.emulator)) {
    await ref.update({ "webhook.state": "failed", "webhook.lastError": "invalid callbackUrl" });
    return;
  }
  const secretSnap = await deps.db.collection(COL.integrationSecrets).doc(data.integrationId).get();
  const secret = secretSnap.get("webhookSecret");
  if (typeof secret !== "string") {
    await ref.update({ "webhook.state": "failed", "webhook.lastError": "integration has no webhook secret" });
    return;
  }

  const body = JSON.stringify({ type: "request.decided", request: viewOf(requestId, data) });
  const t = Math.floor(now.getTime() / 1000);
  let status = 0;
  let error = "";
  try {
    const res = await fetch(data.callbackUrl, {
      method: "POST",
      headers: {
        "content-type": "application/json",
        "user-agent": "Countersign-Webhook/1",
        "countersign-signature": `t=${t},v1=${webhookSignature(secret, t, body)}`,
      },
      body,
      redirect: "manual",
      signal: AbortSignal.timeout(10_000),
    });
    status = res.status;
    await res.body?.cancel().catch(() => undefined);
  } catch (err) {
    error = String((err as Error)?.message || err);
  }

  if (status >= 200 && status < 300) {
    await ref.update({ "webhook.state": "delivered", "webhook.attempts": FieldValue.increment(1), "webhook.deliveredAt": Timestamp.fromDate(now) });
    return;
  }
  await fail(error || `HTTP ${status}`);
  if (giveUp) {
    logger.warn("webhook: giving up", { requestId, error: error || status });
    return;
  }
  throw new Error(`webhook for ${requestId} failed: ${error || `HTTP ${status}`}`); // → platform retry
}
