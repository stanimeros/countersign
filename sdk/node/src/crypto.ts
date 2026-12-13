// The Countersign v1 crypto primitives (spec/protocol.md): data boxes, key boxes,
// the decision statement and its signature, and the secrets derived from an
// integration secret. Pure functions over Uint8Array; no I/O.

import {
  createCipheriv,
  createDecipheriv,
  createHash,
  createHmac,
  createPrivateKey,
  createPublicKey,
  diffieHellman,
  generateKeyPairSync,
  hkdfSync,
  randomBytes,
  timingSafeEqual,
  verify as verifySignature,
  type KeyObject,
} from "node:crypto";

export const VERSION = 0x01;
export const LABEL_PAYLOAD = "countersign/v1/payload";
export const LABEL_DEK = "countersign/v1/dek";
const NONCE = 12;
const TAG = 16;
const X25519_LEN = 32;
const P256_POINT_LEN = 65;

export class CryptoError extends Error {}

// ---------- encoding ----------

export const b64url = (bytes: Uint8Array): string => Buffer.from(bytes).toString("base64url");

export function fromB64url(text: string): Uint8Array {
  if (typeof text !== "string" || !/^[A-Za-z0-9_-]*$/.test(text)) throw new CryptoError("not base64url");
  return new Uint8Array(Buffer.from(text, "base64url"));
}

export const hex = (bytes: Uint8Array): string => Buffer.from(bytes).toString("hex");
export const sha256 = (data: Uint8Array | string): Uint8Array => new Uint8Array(createHash("sha256").update(data).digest());
export const sha256Hex = (data: Uint8Array | string): string => hex(sha256(data));
const utf8 = (text: string): Uint8Array => new Uint8Array(Buffer.from(text, "utf8"));

const concat = (...parts: Uint8Array[]): Uint8Array => new Uint8Array(Buffer.concat(parts));

/** Constant-time equality of two strings (lengths are compared via hashes, so they don't leak). */
export function safeEqual(a: string, b: string): boolean {
  return timingSafeEqual(sha256(a), sha256(b));
}

// ---------- AES-256-GCM ----------

function seal(key: Uint8Array, plaintext: Uint8Array, aad: string): { nonce: Uint8Array; ct: Uint8Array } {
  const nonce = new Uint8Array(randomBytes(NONCE));
  const cipher = createCipheriv("aes-256-gcm", key, nonce);
  cipher.setAAD(utf8(aad));
  const ct = concat(cipher.update(plaintext), cipher.final(), cipher.getAuthTag());
  return { nonce, ct };
}

function open(key: Uint8Array, nonce: Uint8Array, ct: Uint8Array, aad: string): Uint8Array {
  if (ct.length < TAG) throw new CryptoError("ciphertext too short");
  const decipher = createDecipheriv("aes-256-gcm", key, nonce);
  decipher.setAAD(utf8(aad));
  decipher.setAuthTag(ct.subarray(ct.length - TAG));
  try {
    return concat(decipher.update(ct.subarray(0, ct.length - TAG)), decipher.final());
  } catch {
    throw new CryptoError("decryption failed");
  }
}

// ---------- data box (the payload): 0x01 ‖ nonce ‖ AES-GCM(DEK, plaintext, aad=label) ----------

export const newDek = (): Uint8Array => new Uint8Array(randomBytes(32));

export function sealData(dek: Uint8Array, plaintext: Uint8Array, label: string): Uint8Array {
  const { nonce, ct } = seal(dek, plaintext, label);
  return concat(Uint8Array.of(VERSION), nonce, ct);
}

export function openData(dek: Uint8Array, box: Uint8Array, label: string): Uint8Array {
  if (box.length < 1 + NONCE + TAG || box[0] !== VERSION) throw new CryptoError("bad data box");
  return open(dek, box.subarray(1, 1 + NONCE), box.subarray(1 + NONCE), label);
}

// ---------- X25519 ----------

const x25519Public = (raw: Uint8Array): KeyObject => {
  if (raw.length !== X25519_LEN) throw new CryptoError("bad X25519 public key");
  return createPublicKey({ key: { kty: "OKP", crv: "X25519", x: b64url(raw) }, format: "jwk" });
};

// PKCS#8 wrapper for a raw X25519 private key (RFC 8410): the fixed 16-byte prefix, then the key.
const X25519_PKCS8_PREFIX = Buffer.from("302e020100300506032b656e04220420", "hex");

const x25519Private = (raw: Uint8Array): KeyObject => {
  if (raw.length !== X25519_LEN) throw new CryptoError("bad X25519 private key");
  return createPrivateKey({ key: Buffer.concat([X25519_PKCS8_PREFIX, raw]), format: "der", type: "pkcs8" });
};

/** A fresh X25519 key pair as raw 32-byte keys (devices make theirs in the app; this is for tests and tools). */
export function generateX25519(): { privateKey: Uint8Array; publicKey: Uint8Array } {
  const { privateKey, publicKey } = generateKeyPairSync("x25519");
  return {
    privateKey: fromB64url(privateKey.export({ format: "jwk" }).d as string),
    publicKey: fromB64url(publicKey.export({ format: "jwk" }).x as string),
  };
}

function boxKey(shared: Uint8Array, ephPublic: Uint8Array, recipient: Uint8Array): Uint8Array {
  return new Uint8Array(hkdfSync("sha256", shared, concat(ephPublic, recipient), utf8(LABEL_DEK), 32));
}

/** Seals the DEK to one device's X25519 key: 0x01 ‖ ephPublic ‖ nonce ‖ AES-GCM(k, DEK). 93 bytes. */
export function sealKey(dek: Uint8Array, recipientPublic: Uint8Array, eph = generateX25519()): Uint8Array {
  if (dek.length !== 32) throw new CryptoError("DEK must be 32 bytes");
  const shared = new Uint8Array(diffieHellman({ privateKey: x25519Private(eph.privateKey), publicKey: x25519Public(recipientPublic) }));
  const { nonce, ct } = seal(boxKey(shared, eph.publicKey, recipientPublic), dek, LABEL_DEK);
  return concat(Uint8Array.of(VERSION), eph.publicKey, nonce, ct);
}

/** Opens a key box with the device's X25519 private key (what the app does). */
export function openKey(box: Uint8Array, recipientPrivate: Uint8Array): Uint8Array {
  if (box.length !== 1 + X25519_LEN + NONCE + 32 + TAG || box[0] !== VERSION) throw new CryptoError("bad key box");
  const ephPublic = box.subarray(1, 1 + X25519_LEN);
  const priv = x25519Private(recipientPrivate);
  const recipient = fromB64url(createPublicKey(priv).export({ format: "jwk" }).x as string);
  const shared = new Uint8Array(diffieHellman({ privateKey: priv, publicKey: x25519Public(ephPublic) }));
  const nonce = box.subarray(1 + X25519_LEN, 1 + X25519_LEN + NONCE);
  return open(boxKey(shared, ephPublic, recipient), nonce, box.subarray(1 + X25519_LEN + NONCE), LABEL_DEK);
}

// ---------- decision statement + P-256 signature ----------

export type DecisionValue = "approve" | "deny";

export interface Decision {
  requestId: string;
  contentHash: string;
  decision: DecisionValue;
  decidedAt: string;
  deviceId: string;
}

export const ID_RE = /^[A-Za-z0-9_-]{16,64}$/;
export const HASH_RE = /^[0-9a-f]{64}$/;
export const TIME_RE = /^\d{4}-\d\d-\d\dT\d\d:\d\d:\d\d(\.\d{1,3})?Z$/;

/** The exact text a device signs. Throws on any field that could smuggle in a line. */
export function decisionStatement(d: Decision): string {
  if (!ID_RE.test(d.requestId)) throw new CryptoError("bad requestId");
  if (!HASH_RE.test(d.contentHash)) throw new CryptoError("bad contentHash");
  if (d.decision !== "approve" && d.decision !== "deny") throw new CryptoError("bad decision");
  if (!TIME_RE.test(d.decidedAt)) throw new CryptoError("bad decidedAt");
  if (!ID_RE.test(d.deviceId)) throw new CryptoError("bad deviceId");
  return [
    "countersign/v1/decision",
    `requestId=${d.requestId}`,
    `contentHash=${d.contentHash}`,
    `decision=${d.decision}`,
    `decidedAt=${d.decidedAt}`,
    `deviceId=${d.deviceId}`,
  ].join("\n");
}

/** A P-256 public key from its 65-byte uncompressed point. */
export function p256Public(point: Uint8Array): KeyObject {
  if (point.length !== P256_POINT_LEN || point[0] !== 0x04) throw new CryptoError("bad P-256 public key");
  return createPublicKey({
    key: { kty: "EC", crv: "P-256", x: b64url(point.subarray(1, 33)), y: b64url(point.subarray(33, 65)) },
    format: "jwk",
  });
}

/** True when `signature` (DER, b64url) is the device's signature over the statement for `d`. Never throws on bad input. */
export function verifyDecision(d: Decision, signature: string, signingKey: string): boolean {
  try {
    const statement = utf8(decisionStatement(d));
    return verifySignature("sha256", statement, { key: p256Public(fromB64url(signingKey)), dsaEncoding: "der" }, fromB64url(signature));
  } catch {
    return false;
  }
}

// ---------- integration secret ----------

const derive = (label: string, secret: string): string => sha256Hex(concat(utf8(label), Uint8Array.of(0), utf8(secret)));

export const authHash = (secret: string): string => derive("countersign/v1/auth", secret);
export const webhookSecret = (secret: string): string => derive("countersign/v1/webhook", secret);

export function webhookSignature(secret: string, timestamp: number, rawBody: string | Uint8Array): string {
  const body = typeof rawBody === "string" ? utf8(rawBody) : rawBody;
  return createHmac("sha256", secret).update(concat(utf8(`${timestamp}.`), body)).digest("hex");
}
