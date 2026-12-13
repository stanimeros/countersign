// The connection string: everything a tool needs, including the pinned device
// keys, so it never asks the server who to trust (spec/protocol.md).
//   cs1.<b64url(apiBase)>.<integrationId>.<secret>.<b64url(JSON devices)>

import { b64url, CryptoError, fromB64url, ID_RE } from "./crypto.ts";

export interface PinnedDevice {
  /** Device id. */
  id: string;
  /** Signing key: b64url of the 65-byte uncompressed P-256 point. */
  sk: string;
  /** Encryption key: b64url of the 32-byte X25519 public key. */
  ek: string;
}

export interface Connection {
  apiBase: string;
  integrationId: string;
  secret: string;
  devices: PinnedDevice[];
}

const PREFIX = "cs1";
const SECRET_RE = /^[A-Za-z0-9_-]{43}$/;
const KEY_RE = /^[A-Za-z0-9_-]+$/;

function validApiBase(apiBase: string): boolean {
  try {
    const url = new URL(apiBase);
    const local = url.hostname === "127.0.0.1" || url.hostname === "localhost";
    return (url.protocol === "https:" || (url.protocol === "http:" && local)) && !apiBase.endsWith("/") && !url.search && !url.hash;
  } catch {
    return false;
  }
}

function validDevice(d: unknown): d is PinnedDevice {
  if (!d || typeof d !== "object") return false;
  const { id, sk, ek } = d as Record<string, unknown>;
  return (
    typeof id === "string" && ID_RE.test(id) &&
    typeof sk === "string" && KEY_RE.test(sk) && fromB64url(sk).length === 65 &&
    typeof ek === "string" && KEY_RE.test(ek) && fromB64url(ek).length === 32
  );
}

export function formatConnection(c: Connection): string {
  if (!validApiBase(c.apiBase)) throw new CryptoError("bad apiBase");
  if (!ID_RE.test(c.integrationId) || !SECRET_RE.test(c.secret)) throw new CryptoError("bad integration id or secret");
  if (!c.devices.length || !c.devices.every(validDevice)) throw new CryptoError("bad devices");
  const devices = c.devices.map(({ id, sk, ek }) => ({ id, sk, ek }));
  return [PREFIX, b64url(Buffer.from(c.apiBase)), c.integrationId, c.secret, b64url(Buffer.from(JSON.stringify(devices)))].join(".");
}

export function parseConnection(text: string): Connection {
  const parts = String(text || "").trim().split(".");
  if (parts.length !== 5 || parts[0] !== PREFIX) throw new CryptoError("not a Countersign connection string (cs1.…)");
  const [, base, integrationId, secret, devicesPart] = parts;
  let apiBase: string;
  let devices: unknown;
  try {
    apiBase = Buffer.from(fromB64url(base)).toString("utf8");
    devices = JSON.parse(Buffer.from(fromB64url(devicesPart)).toString("utf8"));
  } catch {
    throw new CryptoError("malformed connection string");
  }
  if (!validApiBase(apiBase)) throw new CryptoError("bad apiBase in connection string");
  if (!ID_RE.test(integrationId) || !SECRET_RE.test(secret)) throw new CryptoError("bad integration id or secret in connection string");
  if (!Array.isArray(devices) || !devices.length || !devices.every(validDevice)) throw new CryptoError("bad devices in connection string");
  return { apiBase, integrationId, secret, devices: devices.map(({ id, sk, ek }) => ({ id, sk, ek })) };
}
