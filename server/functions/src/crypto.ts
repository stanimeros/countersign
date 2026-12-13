// The server's share of the v1 crypto (spec/protocol.md): checking decision
// signatures (to keep junk out; tools do the check that matters), deriving the
// stored values of an integration secret, and signing webhooks. Mirrors
// sdk/node/src/crypto.ts; spec/vectors.json keeps the two in step.

import { createHash, createHmac, createPublicKey, randomBytes, timingSafeEqual, verify } from "node:crypto";

export const ID_RE = /^[A-Za-z0-9_-]{16,64}$/;
export const HASH_RE = /^[0-9a-f]{64}$/;
export const TIME_RE = /^\d{4}-\d\d-\d\dT\d\d:\d\d:\d\d(\.\d{1,3})?Z$/;
const B64URL_RE = /^[A-Za-z0-9_-]*$/;

export const b64url = (bytes: Uint8Array): string => Buffer.from(bytes).toString("base64url");

/** Decoded bytes, or null when the text isn't base64url. */
export function fromB64url(text: unknown): Buffer | null {
  if (typeof text !== "string" || !B64URL_RE.test(text)) return null;
  return Buffer.from(text, "base64url");
}

export const sha256Hex = (data: Uint8Array | string): string => createHash("sha256").update(data).digest("hex");

/** A random id: prefix + 16 base64url characters (96 bits). */
export const newId = (prefix: string): string => `${prefix}_${b64url(randomBytes(12))}`;

/** A fresh integration secret: 32 random bytes, b64url (43 characters). */
export const newSecret = (): string => b64url(randomBytes(32));

export function safeEqual(a: string, b: string): boolean {
  const h = (s: string) => createHash("sha256").update(s).digest();
  return timingSafeEqual(h(a), h(b));
}

const derive = (label: string, secret: string): string =>
  sha256Hex(Buffer.concat([Buffer.from(label, "utf8"), Buffer.of(0), Buffer.from(secret, "utf8")]));

export const authHash = (secret: string): string => derive("countersign/v1/auth", secret);
export const webhookSecret = (secret: string): string => derive("countersign/v1/webhook", secret);

export function webhookSignature(secret: string, timestamp: number, rawBody: string): string {
  return createHmac("sha256", secret).update(`${timestamp}.${rawBody}`, "utf8").digest("hex");
}

/** True for a valid P-256 uncompressed point (b64url), the form devices register. */
export function validSigningKey(key: unknown): boolean {
  const point = fromB64url(key);
  if (!point || point.length !== 65 || point[0] !== 0x04) return false;
  try {
    createPublicKey({ key: { kty: "EC", crv: "P-256", x: b64url(point.subarray(1, 33)), y: b64url(point.subarray(33)) }, format: "jwk" });
    return true;
  } catch {
    return false;
  }
}

export function validEncryptionKey(key: unknown): boolean {
  const raw = fromB64url(key);
  return !!raw && raw.length === 32;
}

export interface Decision {
  requestId: string;
  contentHash: string;
  decision: "approve" | "deny";
  decidedAt: string;
  deviceId: string;
}

export function decisionStatement(d: Decision): string | null {
  if (!ID_RE.test(d.requestId) || !HASH_RE.test(d.contentHash) || !ID_RE.test(d.deviceId)) return null;
  if ((d.decision !== "approve" && d.decision !== "deny") || !TIME_RE.test(d.decidedAt)) return null;
  return [
    "countersign/v1/decision",
    `requestId=${d.requestId}`,
    `contentHash=${d.contentHash}`,
    `decision=${d.decision}`,
    `decidedAt=${d.decidedAt}`,
    `deviceId=${d.deviceId}`,
  ].join("\n");
}

export function verifyDecision(d: Decision, signature: unknown, signingKey: string): boolean {
  const statement = decisionStatement(d);
  const sig = fromB64url(signature);
  const point = fromB64url(signingKey);
  if (!statement || !sig || !sig.length || !point || point.length !== 65) return false;
  try {
    const key = createPublicKey({ key: { kty: "EC", crv: "P-256", x: b64url(point.subarray(1, 33)), y: b64url(point.subarray(33)) }, format: "jwk" });
    return verify("sha256", Buffer.from(statement, "utf8"), { key, dsaEncoding: "der" }, sig);
  } catch {
    return false;
  }
}
