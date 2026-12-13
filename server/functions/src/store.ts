// Collections, limits, shared dependencies and the request "view" tools see.
//   users/{uid}/devices/{deviceId}   name, signingKey, encryptionKey, fcmToken?, createdAt
//   integrations/{id}                uid, name, deviceIds, createdAt, revokedAt, rate {hour, count}
//   integrationSecrets/{id}          authHash, webhookSecret                     (server only)
//   requests/{id}                    uid, integrationId, integrationName, status, contentHash, deviceIds,
//                                    payload + keys (only while pending), hint, callbackUrl,
//                                    createdAt, expiresAt (ISO), decision, finishedAt, webhook,
//                                    deleteAt (TTL policy: Firestore deletes the doc after this)

import type { DocumentData, Firestore } from "firebase-admin/firestore";
import type { Auth } from "firebase-admin/auth";
import type { Messaging } from "firebase-admin/messaging";

export const COL = {
  users: "users",
  devices: "devices",
  integrations: "integrations",
  integrationSecrets: "integrationSecrets",
  requests: "requests",
} as const;

export const LIMITS = {
  /** A request is a title and a description: 32 KB of ciphertext is plenty. */
  payloadChars: 32_000,
  hintChars: 120,
  requestsPerHour: 60,
  devicesPerUser: 5,
  integrationsPerUser: 20,
  nameChars: 60,
  callbackUrlChars: 2000,
  minTtlMs: 30 * 1000,
  maxTtlMs: 7 * 24 * 60 * 60 * 1000,
  /** How far a device's decidedAt may be from the server clock. */
  clockSkewMs: 10 * 60 * 1000,
  /** Requests are deleted (Firestore TTL on `deleteAt`) this long after they expire. */
  keepMs: 30 * 24 * 60 * 60 * 1000,
  /** Webhook retries stop this long after the request finished. */
  webhookRetryMs: 24 * 60 * 60 * 1000,
} as const;

export type Status = "pending" | "approved" | "denied" | "expired";
/** Statuses that send the webhook. Expiry doesn't: the tool set expiresAt and knows it. */
export const NOTIFIED: Status[] = ["approved", "denied"];

export interface Deps {
  db: Firestore;
  auth: Auth;
  messaging: Messaging;
  now: () => Date;
  /** True under the Firebase emulator: allows http://localhost callbacks, skips real push. */
  emulator: boolean;
}

export interface SignedDecision {
  decision: "approve" | "deny";
  decidedAt: string;
  deviceId: string;
  signature: string;
}

/** What tools and webhooks see of a request. */
export interface RequestView {
  id: string;
  status: Status;
  contentHash: string;
  expiresAt: string;
  decision?: SignedDecision;
}

export function viewOf(id: string, data: DocumentData): RequestView {
  const view: RequestView = { id, status: data.status, contentHash: data.contentHash, expiresAt: data.expiresAt };
  if (data.decision) view.decision = data.decision;
  return view;
}

/** A pending request whose expiry has passed. */
export const isOverdue = (data: DocumentData, now: Date): boolean =>
  data.status === "pending" && Date.parse(data.expiresAt) <= now.getTime();
