// The tool side of Countersign: build and encrypt a request, send it, and
// verify the answer against the pinned device keys. Never trusts the server's
// word for "approved": only a valid device signature over this exact request.

import {
  authHash as _authHash,
  b64url,
  HASH_RE,
  LABEL_PAYLOAD,
  newDek,
  safeEqual,
  sealData,
  sealKey,
  sha256Hex,
  fromB64url,
  verifyDecision,
  webhookSecret,
  webhookSignature,
  type DecisionValue,
} from "./crypto.ts";
import { parseConnection, type Connection, type PinnedDevice } from "./connection.ts";

export type Status = "pending" | "approved" | "denied" | "expired";

export interface SignedDecision {
  decision: DecisionValue;
  decidedAt: string;
  deviceId: string;
  signature: string;
}

/** What the server says about a request. Unverified until passed through `verify`. */
export interface RequestState {
  id: string;
  status: Status;
  contentHash: string;
  expiresAt: string;
  decision?: SignedDecision;
}

/** A verified outcome. `approved` is true only for a valid signature from a pinned device. */
export interface Verdict {
  id: string;
  status: Status;
  approved: boolean;
  decision?: { decision: DecisionValue; decidedAt: string; deviceId: string };
}

export interface RequestInput {
  /** What you're asking for, e.g. "Email Maria at Acme the March invoice". */
  title: string;
  /** Plain-text details, shown in full. */
  description?: string;
  /** Plaintext push notification text. The server sees it, so keep secrets out. Defaults to none. */
  hint?: string;
  /** When the request lapses. Default: 24 hours from now. Between 1 minute and 7 days. */
  expiresAt?: Date | string;
  /** https URL that receives the signed webhook when the request is approved or denied. */
  callbackUrl?: string;
}

/** What to keep after sending: the id and the hash you will check the approval against. */
export interface SentRequest {
  id: string;
  contentHash: string;
  expiresAt: string;
  status: Status;
}

export interface WebhookEvent {
  type: "request.decided";
  request: RequestState;
}

export class CountersignError extends Error {
  code: string;
  status?: number;
  constructor(code: string, message: string, status?: number) {
    super(message);
    this.name = "CountersignError";
    this.code = code;
    this.status = status;
  }
}

const DAY = 24 * 60 * 60 * 1000;

export interface CountersignOptions {
  fetch?: typeof fetch;
  now?: () => Date;
}

export class Countersign {
  readonly connection: Connection;
  private readonly fetchImpl: typeof fetch;
  private readonly now: () => Date;

  constructor(connectionString: string, options: CountersignOptions = {}) {
    this.connection = parseConnection(connectionString);
    this.fetchImpl = options.fetch || globalThis.fetch;
    this.now = options.now || (() => new Date());
  }

  get integrationId(): string {
    return this.connection.integrationId;
  }

  get devices(): PinnedDevice[] {
    return this.connection.devices;
  }

  /** The HMAC key the server signs webhooks with (derived from the secret). */
  get webhookSecret(): string {
    return webhookSecret(this.connection.secret);
  }

  /** The hash the server stores for this integration's secret (for tests and debugging). */
  get authHash(): string {
    return _authHash(this.connection.secret);
  }

  private async call(method: string, path: string, body?: unknown): Promise<any> {
    const headers: Record<string, string> = { authorization: `Bearer ${this.connection.integrationId}.${this.connection.secret}` };
    let payload: string | undefined;
    if (body !== undefined) {
      headers["content-type"] = "application/json";
      payload = JSON.stringify(body);
    }
    let res: Response;
    try {
      res = await this.fetchImpl(`${this.connection.apiBase}${path}`, { method, headers, body: payload });
    } catch (err) {
      throw new CountersignError("network", `Countersign unreachable: ${(err as Error).message}`);
    }
    const text = await res.text();
    let json: any = null;
    try {
      json = text ? JSON.parse(text) : null;
    } catch {
      /* not JSON */
    }
    if (!res.ok) {
      const e = json && json.error;
      throw new CountersignError((e && e.code) || "http_error", (e && e.message) || `HTTP ${res.status}`, res.status);
    }
    return json;
  }

  /** Encrypts and sends a request. Keep the returned id and contentHash: approvals are checked against them. */
  async request(input: RequestInput): Promise<SentRequest> {
    if (!input || typeof input.title !== "string" || !input.title.trim()) throw new CountersignError("invalid", "title is required");
    const now = this.now();
    const expiresAt = input.expiresAt ? new Date(input.expiresAt) : new Date(now.getTime() + DAY);
    if (Number.isNaN(expiresAt.getTime())) throw new CountersignError("invalid", "expiresAt is not a date");

    if (input.description !== undefined && typeof input.description !== "string") throw new CountersignError("invalid", "description must be a string");

    const payload: Record<string, unknown> = { v: 1, title: input.title };
    if (input.description) payload.description = input.description;
    payload.createdAt = now.toISOString();
    payload.expiresAt = expiresAt.toISOString();

    const dek = newDek();
    const bytes = new Uint8Array(Buffer.from(JSON.stringify(payload), "utf8"));
    const contentHash = sha256Hex(bytes);
    const keys: Record<string, string> = {};
    for (const d of this.connection.devices) keys[d.id] = b64url(sealKey(dek, fromB64url(d.ek)));

    const body: Record<string, unknown> = {
      payload: b64url(sealData(dek, bytes, LABEL_PAYLOAD)),
      keys,
      contentHash,
      expiresAt: payload.expiresAt,
    };
    if (input.hint) body.hint = input.hint;
    if (input.callbackUrl) body.callbackUrl = input.callbackUrl;
    const res = await this.call("POST", "/v1/requests", body);
    return { id: res.id, contentHash, expiresAt: res.expiresAt, status: res.status };
  }

  /** The server's current view of a request (unverified: pass it through `verify`). */
  async get(id: string): Promise<RequestState> {
    return this.call("GET", `/v1/requests/${encodeURIComponent(id)}`);
  }

  /**
   * Checks the server's answer against what you sent. Throws if the server's
   * answer is for something else or carries a signature that doesn't verify:
   * either means the server, or someone in between, is lying.
   */
  verify(state: RequestState, expected: { id: string; contentHash: string }): Verdict {
    if (!state || state.id !== expected.id) throw new CountersignError("mismatch", "the answer is for a different request");
    if (!HASH_RE.test(expected.contentHash) || state.contentHash !== expected.contentHash) {
      throw new CountersignError("mismatch", "the answer is for different content");
    }
    if (state.status === "pending" || state.status === "expired") {
      // Expiry is the tool's own deadline: past expiresAt, pending counts as expired.
      const lapsed = state.status === "pending" && Date.parse(state.expiresAt) <= this.now().getTime();
      return { id: state.id, status: lapsed ? "expired" : state.status, approved: false };
    }
    if (state.status !== "approved" && state.status !== "denied") throw new CountersignError("bad_state", `unknown status ${String(state.status)}`);
    const d = state.decision;
    if (!d) throw new CountersignError("bad_signature", "a decided request without a decision");
    if ((state.status === "approved") !== (d.decision === "approve")) throw new CountersignError("bad_signature", "status and decision disagree");
    const device = this.connection.devices.find((x) => x.id === d.deviceId);
    if (!device) throw new CountersignError("bad_signature", "decided by a device that isn't pinned");
    const ok = verifyDecision({ requestId: expected.id, contentHash: expected.contentHash, decision: d.decision, decidedAt: d.decidedAt, deviceId: d.deviceId }, d.signature, device.sk);
    if (!ok) throw new CountersignError("bad_signature", "the decision signature doesn't verify");
    return {
      id: state.id,
      status: state.status,
      approved: d.decision === "approve",
      decision: { decision: d.decision, decidedAt: d.decidedAt, deviceId: d.deviceId },
    };
  }

  /** Polls until the request is no longer pending or `timeoutMs` passes, then verifies. Prefer webhooks on servers. */
  async wait(sent: { id: string; contentHash: string }, timeoutMs = 5 * 60 * 1000, intervalMs = 3000): Promise<Verdict> {
    const deadline = Date.now() + timeoutMs;
    for (;;) {
      const state = await this.get(sent.id);
      if (state.status !== "pending" || Date.now() >= deadline) return this.verify(state, sent);
      await new Promise((r) => setTimeout(r, Math.min(intervalMs, Math.max(0, deadline - Date.now()))));
    }
  }

  /**
   * Authenticates a webhook (HMAC + timestamp) and parses it. Still pass
   * `event.request` through `verify` with the id and hash you stored.
   */
  verifyWebhook(rawBody: string | Uint8Array, signatureHeader: string | null | undefined, toleranceSeconds = 300): WebhookEvent {
    const parts = Object.fromEntries(
      String(signatureHeader || "")
        .split(",")
        .map((p) => p.trim().split("=", 2) as [string, string]),
    );
    const t = Number(parts.t);
    if (!Number.isInteger(t) || typeof parts.v1 !== "string") throw new CountersignError("bad_webhook", "missing or malformed Countersign-Signature");
    if (Math.abs(this.now().getTime() / 1000 - t) > toleranceSeconds) throw new CountersignError("bad_webhook", "webhook timestamp too old or in the future");
    if (!safeEqual(webhookSignature(this.webhookSecret, t, rawBody), parts.v1)) throw new CountersignError("bad_webhook", "webhook signature doesn't match");
    const text = typeof rawBody === "string" ? rawBody : Buffer.from(rawBody).toString("utf8");
    const event = JSON.parse(text);
    if (!event || !event.request || typeof event.type !== "string") throw new CountersignError("bad_webhook", "malformed webhook body");
    return event as WebhookEvent;
  }
}
