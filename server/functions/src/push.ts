// Push notifications (FCM → APNs). The text is only the integration's name and
// the tool's plaintext hint: the request itself is end-to-end encrypted and
// the app fetches it after the tap.

import { logger } from "firebase-functions/v2";
import { FieldValue } from "firebase-admin/firestore";
import { COL, type Deps } from "./store.ts";

const STALE_TOKEN = new Set(["messaging/registration-token-not-registered", "messaging/invalid-registration-token"]);

export async function pushRequest(deps: Deps, uid: string, deviceIds: string[], requestId: string, title: string, body: string): Promise<void> {
  const devices = deps.db.collection(COL.users).doc(uid).collection(COL.devices);
  const snaps = await Promise.all(deviceIds.map((id) => devices.doc(id).get()));
  const targets = snaps
    .filter((s) => s.exists && !s.get("revokedAt") && typeof s.get("fcmToken") === "string" && s.get("fcmToken"))
    .map((s) => ({ ref: s.ref, token: s.get("fcmToken") as string }));
  if (!targets.length) return;
  if (deps.emulator) {
    logger.info("push (emulator, not sent)", { requestId, devices: targets.length, title, body });
    return;
  }
  try {
    const res = await deps.messaging.sendEachForMulticast({
      tokens: targets.map((t) => t.token),
      notification: { title, body },
      data: { requestId },
      apns: {
        payload: { aps: { sound: "default", category: "COUNTERSIGN_REQUEST", "thread-id": "countersign", "interruption-level": "time-sensitive" } },
      },
      android: { priority: "high" },
    });
    await Promise.all(
      res.responses.map((r, i) => {
        if (r.success || !r.error || !STALE_TOKEN.has(r.error.code)) return null;
        return targets[i].ref.update({ fcmToken: FieldValue.delete() });
      }),
    );
    if (res.failureCount) logger.warn("push: some sends failed", { requestId, failures: res.failureCount });
  } catch (err) {
    // A failed push never fails the request: the app also lists pending requests on open.
    logger.error("push failed", { requestId, error: String(err) });
  }
}
