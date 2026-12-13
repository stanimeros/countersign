// Countersign server: two functions.
//   api              the HTTP API (src/api.ts)
//   requestFinished  sends the webhook when a request is approved or denied
// Expiry is lazy (lifecycle.ts) and old requests go by Firestore TTL (deleteAt).

import { initializeApp } from "firebase-admin/app";
import { getAuth } from "firebase-admin/auth";
import { getFirestore } from "firebase-admin/firestore";
import { getMessaging } from "firebase-admin/messaging";
import { setGlobalOptions } from "firebase-functions/v2";
import { onRequest } from "firebase-functions/v2/https";
import { onDocumentUpdated } from "firebase-functions/v2/firestore";
import { router } from "./api.ts";
import { NOTIFIED, type Deps } from "./store.ts";
import { deliverWebhook } from "./webhook.ts";

initializeApp();
setGlobalOptions({ region: "europe-west1", maxInstances: 5 });

let deps: Deps | undefined;
const getDeps = (): Deps =>
  (deps ??= {
    db: getFirestore(),
    auth: getAuth(),
    messaging: getMessaging(),
    now: () => new Date(),
    emulator: process.env.FUNCTIONS_EMULATOR === "true",
  });

export const api = onRequest({ memory: "256MiB", timeoutSeconds: 30 }, (req, res) => router.handle(req, res, getDeps()));

export const requestFinished = onDocumentUpdated({ document: "requests/{id}", retry: true }, async (event) => {
  const before = event.data?.before.data();
  const after = event.data?.after.data();
  if (before?.status !== "pending" || !after || !NOTIFIED.includes(after.status) || !after.callbackUrl) return;
  await deliverWebhook(getDeps(), event.params.id);
});

