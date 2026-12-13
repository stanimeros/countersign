// Moving a request out of `pending`. Finishing drops the ciphertext at once
// and queues the webhook for a decision. Expiry is lazy: applied whenever a
// request is read or decided, so nobody acts on one past its expiresAt. There
// is no scheduled job; old requests are deleted by Firestore's TTL policy.

import { FieldValue, Timestamp, type DocumentData, type DocumentReference } from "firebase-admin/firestore";
import { isOverdue, NOTIFIED, type Deps, type Status } from "./store.ts";

/** The update that takes a pending request to `status`. */
export function finish(data: DocumentData, status: Status, now: Date, extra: Record<string, unknown> = {}): Record<string, unknown> {
  const update: Record<string, unknown> = {
    status,
    payload: FieldValue.delete(),
    keys: FieldValue.delete(),
    finishedAt: Timestamp.fromDate(now),
    ...extra,
  };
  if (data.callbackUrl && NOTIFIED.includes(status)) update.webhook = { state: "pending", attempts: 0 };
  return update;
}

/** Expires the request if its time has passed. Returns its current data, or null when it doesn't exist. */
export async function expireIfDue(deps: Deps, ref: DocumentReference): Promise<DocumentData | null> {
  return deps.db.runTransaction(async (tx) => {
    const snap = await tx.get(ref);
    if (!snap.exists) return null;
    const data = snap.data()!;
    const now = deps.now();
    if (!isOverdue(data, now)) return data;
    const update = finish(data, "expired", now);
    tx.update(ref, update);
    return { ...data, status: "expired" };
  });
}

