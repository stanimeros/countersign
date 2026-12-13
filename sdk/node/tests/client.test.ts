import { test } from "node:test";
import assert from "node:assert/strict";
import { randomBytes } from "node:crypto";
import { Countersign, CountersignError, formatConnection, parseConnection } from "../src/index.ts";
import { b64url, fromB64url, webhookSignature } from "../src/crypto.ts";
import { FakeDevice } from "./device.ts";

/** An in-memory stand-in for the server: records what the SDK sends and answers like the real API. */
function fakeServer() {
  const requests = new Map<string, any>();
  let n = 0;
  const id = (p: string) => `${p}_${String(++n).padStart(16, "0")}`;
  const fetch = async (url: string | URL | Request, init: RequestInit = {}) => {
    const path = new URL(String(url)).pathname;
    const reply = (status: number, body: unknown) => new Response(JSON.stringify(body), { status, headers: { "content-type": "application/json" } });
    if (!String((init.headers as Record<string, string>).authorization).startsWith("Bearer int_")) return reply(401, { error: { code: "unauthorized", message: "no" } });
    if (init.method === "POST" && path === "/v1/requests") {
      const body = JSON.parse(String(init.body));
      const reqId = id("req");
      requests.set(reqId, { id: reqId, status: "pending", ...body });
      return reply(200, { id: reqId, status: "pending", expiresAt: body.expiresAt });
    }
    const m = path.match(/^\/v1\/requests\/([^/]+)$/);
    if (init.method === "GET" && m) {
      const r = requests.get(m[1]);
      if (!r) return reply(404, { error: { code: "not_found", message: "nope" } });
      return reply(200, { id: r.id, status: r.status, contentHash: r.contentHash, expiresAt: r.expiresAt, decision: r.decision });
    }
    return reply(404, { error: { code: "not_found", message: path } });
  };
  return { requests, fetch: fetch as typeof globalThis.fetch };
}

function setup() {
  const device = new FakeDevice();
  device.id = "dev_aaaaaaaaaaaaaaaa";
  const conn = formatConnection({
    apiBase: "https://countersign.test",
    integrationId: "int_aaaaaaaaaaaaaaaa",
    secret: b64url(randomBytes(32)),
    devices: [device.pinned],
  });
  const server = fakeServer();
  return { device, server, cs: new Countersign(conn, { fetch: server.fetch }) };
}

test("a request is end-to-end encrypted: the server sees no content", async () => {
  const { device, server, cs } = setup();
  const sent = await cs.request({
    title: "Email Maria at Acme the March invoice",
    description: "To: maria@acme.gr\nDear Maria, please find the invoice attached.",
    hint: "Mailer wants to email a client",
  });
  const stored = server.requests.get(sent.id);
  const wire = JSON.stringify(stored);
  for (const secret of ["Acme", "maria@acme.gr", "Dear Maria"]) assert.ok(!wire.includes(secret), `server saw ${secret}`);
  assert.equal(stored.hint, "Mailer wants to email a client");

  // The phone opens it and gets exactly what was sent.
  const payload = device.open(stored.keys[device.id], stored.payload, sent.contentHash);
  assert.equal(payload.title, "Email Maria at Acme the March invoice");
  assert.equal(payload.description, "To: maria@acme.gr\nDear Maria, please find the invoice attached.");
});

test("verify accepts only a valid signature from a pinned device over this exact request", async () => {
  const { device, server, cs } = setup();
  const sent = await cs.request({ title: "Pay invoice 42" });
  const r = server.requests.get(sent.id);

  assert.deepEqual(cs.verify(await cs.get(sent.id), sent), { id: sent.id, status: "pending", approved: false });

  r.status = "approved";
  r.decision = device.decide(sent.id, sent.contentHash, "approve");
  const v = await cs.wait(sent, 1000, 10);
  assert.equal(v.approved, true);
  assert.equal(v.decision?.deviceId, device.id);

  // The server says "approved" but the device signed "deny".
  r.decision = device.decide(sent.id, sent.contentHash, "deny");
  assert.throws(() => cs.verify({ ...r }, sent), (e: CountersignError) => e.code === "bad_signature");

  // A real approval, but for other content (e.g. a request the server swapped in).
  r.decision = device.decide(sent.id, "f".repeat(64), "approve");
  assert.throws(() => cs.verify({ ...r }, sent), (e: CountersignError) => e.code === "bad_signature");

  // A real approval of a different request replayed onto this one.
  r.decision = device.decide("req_9999999999999999", sent.contentHash, "approve");
  assert.throws(() => cs.verify({ ...r }, sent), (e: CountersignError) => e.code === "bad_signature");

  // Signed by a device that isn't pinned (e.g. one the server registered itself).
  const rogue = new FakeDevice();
  rogue.id = "dev_bbbbbbbbbbbbbbbb";
  r.decision = rogue.decide(sent.id, sent.contentHash, "approve");
  assert.throws(() => cs.verify({ ...r }, sent), /isn't pinned/);
  rogue.id = device.id; // same id, wrong key
  r.decision = rogue.decide(sent.id, sent.contentHash, "approve");
  assert.throws(() => cs.verify({ ...r }, sent), /doesn't verify/);

  // The answer is about different content than what this tool sent.
  assert.throws(() => cs.verify({ ...r, contentHash: "0".repeat(64) }, sent), (e: CountersignError) => e.code === "mismatch");
});

test("a pending request past its expiresAt verifies as expired", async () => {
  const { server, cs } = setup();
  const sent = await cs.request({ title: "Old", expiresAt: new Date(Date.now() + 60_000) });
  server.requests.get(sent.id).expiresAt = new Date(Date.now() - 1000).toISOString();
  assert.deepEqual(cs.verify(await cs.get(sent.id), sent), { id: sent.id, status: "expired", approved: false });
});

test("a denial verifies as not approved", async () => {
  const { device, server, cs } = setup();
  const sent = await cs.request({ title: "Delete client" });
  Object.assign(server.requests.get(sent.id), { status: "denied", decision: device.decide(sent.id, sent.contentHash, "deny") });
  const v = cs.verify(await cs.get(sent.id), sent);
  assert.equal(v.approved, false);
  assert.equal(v.status, "denied");
});

test("webhooks: HMAC and timestamp are checked", () => {
  const { cs } = setup();
  const now = Math.floor(Date.now() / 1000);
  const body = JSON.stringify({ type: "request.decided", request: { id: "req_x", status: "approved" } });
  const good = `t=${now},v1=${webhookSignature(cs.webhookSecret, now, body)}`;
  assert.equal(cs.verifyWebhook(body, good).type, "request.decided");
  assert.throws(() => cs.verifyWebhook(body.replace("approved", "denied"), good), /doesn't match/);
  assert.throws(() => cs.verifyWebhook(body, `t=${now - 3600},v1=${webhookSignature(cs.webhookSecret, now - 3600, body)}`), /too old/);
  assert.throws(() => cs.verifyWebhook(body, undefined), /missing/);
});

test("connection strings round-trip and reject junk", () => {
  const { cs } = setup();
  const text = formatConnection(cs.connection);
  assert.deepEqual(parseConnection(text), cs.connection);
  assert.throws(() => parseConnection("cs2.x.y.z.w"), /not a Countersign/);
  assert.throws(() => parseConnection(text.replace(/\.[^.]+$/, ".W10")), /bad devices/);
  const httpBase = { ...cs.connection, apiBase: "http://evil.example" };
  assert.throws(() => formatConnection(httpBase), /apiBase/);
  assert.equal(parseConnection(formatConnection({ ...cs.connection, apiBase: "http://127.0.0.1:5001/demo/europe-west1/api" })).apiBase, "http://127.0.0.1:5001/demo/europe-west1/api");
  assert.equal(fromB64url(cs.devices[0].sk).length, 65);
});
